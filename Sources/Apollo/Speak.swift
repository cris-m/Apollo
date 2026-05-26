import Foundation
import AVFoundation
import MLXAudioTTS
import MLXAudioCore
import MLX
import MLXLMCommon

let qwen3TTSRepo = "mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit"
let chunkMaxTokens = 4096
let chunkCharLimit = 800
let maxSpeakChars = 20_000

@MainActor
final class SpeechEngine {
    static let shared = SpeechEngine()

    private var model: Qwen3TTSModel?
    private var audioEngine = AVAudioEngine()
    private var playerNode = AVAudioPlayerNode()
    private var outputFormat: AVAudioFormat?
    private var audioStarted = false

    private var pendingBuffers = 0
    private var isGenerating = false
    private var liveBuffers: [AVAudioPCMBuffer] = []

    private var currentTask: Task<Void, Never>?
    private var generation: Int = 0

    private init() {
        audioEngine.attach(playerNode)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioConfigChange),
            name: .AVAudioEngineConfigurationChange,
            object: audioEngine
        )
    }

    @objc nonisolated private func handleAudioConfigChange(_ note: Notification) {
        Task { @MainActor in
            await SpeechEngine.shared.rebuildAudioEngine()
        }
    }

    private func rebuildAudioEngine() async {
        AppLog.info("Audio configuration changed — rebuilding engine")
        let surviving = liveBuffers
        playerNode.stop()
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.disconnectNodeOutput(playerNode)
        outputFormat = nil
        audioStarted = false

        guard let firstBuffer = surviving.first else {
            pendingBuffers = 0
            liveBuffers.removeAll()
            recomputeState()
            return
        }

        do {
            try ensureAudioEngine(sampleRate: firstBuffer.format.sampleRate)
            pendingBuffers = 0
            liveBuffers.removeAll()
            let myGen = generation
            for buf in surviving { scheduleAudio(buf, generation: myGen) }
            playerNode.play()
            recomputeState()
        } catch {
            AppLog.error("rebuildAudioEngine failed: \(error)")
            pendingBuffers = 0
            liveBuffers.removeAll()
            recomputeState()
        }
    }

    private func recomputeState() {
        if ApolloSettings.shared.state == .loading { return }
        let hasAudio = pendingBuffers > 0
        let newState: ApolloState
        switch (isGenerating, hasAudio) {
        case (true, true):   newState = .speaking
        case (true, false):  newState = .preparing
        case (false, true):  newState = .speaking
        case (false, false): newState = .idle
        }
        if ApolloSettings.shared.state != newState {
            ApolloSettings.shared.state = newState
        }
    }

    func preheat() async {
        guard model == nil else { return }
        let settings = ApolloSettings.shared
        do {
            settings.state = .loading
            AppLog.info("Preheating Qwen3-TTS…")
            model = try await Qwen3TTSModel.fromPretrained(qwen3TTSRepo)
            _ = try await model!.generate(
                text: "Hi.",
                voice: "Ryan",
                refAudio: nil,
                refText: nil,
                language: "English",
                generationParameters: warmupParams
            )
            AppLog.info("Preheat complete")
            settings.state = .idle
        } catch {
            AppLog.error("Preheat failed: \(error)")
            settings.state = .idle
        }
    }

    private var warmupParams: GenerateParameters {
        GenerateParameters(maxTokens: 64, temperature: 0.7, topP: 0.9,
                           repetitionPenalty: 1.05, repetitionContextSize: 20)
    }

    func speak(_ text: String) {
        let sanitized = sanitize(text)
        guard !sanitized.isEmpty else {
            AppLog.info("speak called with empty text — skipping")
            return
        }

        currentTask?.cancel()
        generation &+= 1
        let myGen = generation

        currentTask = Task { [weak self] in
            guard let self = self else { return }
            await self.runSpeak(sanitized, generation: myGen)
        }
    }

    private func sanitize(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "\0", with: "")
        if s.count > maxSpeakChars {
            AppLog.info("Input too long (\(s.count) chars); truncating to \(maxSpeakChars)")
            s = String(s.prefix(maxSpeakChars))
        }
        return s
    }

    private func runSpeak(_ text: String, generation myGen: Int) async {
        let settings = ApolloSettings.shared

        isGenerating = true
        defer {
            if myGen == generation {
                isGenerating = false
                recomputeState()
            }
        }

        do {
            if model == nil {
                settings.state = .loading
                AppLog.info("Loading Qwen3-TTS model")
                model = try await Qwen3TTSModel.fromPretrained(qwen3TTSRepo)
                settings.state = .idle
            }

            guard myGen == generation else {
                AppLog.debug("Generation \(myGen) superseded; aborting")
                return
            }

            try ensureAudioEngine(sampleRate: Double(model!.sampleRate))
            guard let fmt = outputFormat else {
                AppLog.error("outputFormat nil after ensureAudioEngine")
                return
            }
            recomputeState()

            let langName = qwen3LanguageName(for: settings.language)
            let speaker = settings.qwenSpeaker
            let chunks = chunkText(text, maxChars: chunkCharLimit)

            let params = GenerateParameters(
                maxTokens: chunkMaxTokens,
                temperature: Float(settings.temperature),
                topP: Float(settings.topP),
                repetitionPenalty: Float(settings.repetitionPenalty),
                repetitionContextSize: 20
            )

            for (i, chunk) in chunks.enumerated() {
                guard myGen == generation else {
                    AppLog.debug("Generation \(myGen) cancelled at chunk \(i)")
                    return
                }
                if Task.isCancelled { return }

                let audio: MLXArray
                do {
                    audio = try await model!.generate(
                        text: chunk,
                        voice: speaker,
                        refAudio: nil,
                        refText: nil,
                        language: langName,
                        generationParameters: params
                    )
                } catch {
                    AppLog.error("Chunk \(i + 1)/\(chunks.count) failed: \(error)")
                    continue
                }

                guard myGen == generation else { return }
                guard let buffer = pcmBuffer(from: audio, format: fmt) else { continue }
                scheduleAudio(buffer, generation: myGen)
                if i == 0 { playerNode.play() }
                recomputeState()
            }
        } catch {
            AppLog.error("Speak failed: \(error)")
        }
    }

    private func ensureAudioEngine(sampleRate: Double) throws {
        if !audioStarted || outputFormat?.sampleRate != sampleRate {
            if audioStarted {
                audioEngine.disconnectNodeOutput(playerNode)
            }
            outputFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
            audioEngine.connect(playerNode, to: audioEngine.mainMixerNode, format: outputFormat)
            if !audioStarted {
                try audioEngine.start()
                audioStarted = true
            }
        }
    }

    private func scheduleAudio(_ buffer: AVAudioPCMBuffer, generation myGen: Int) {
        pendingBuffers += 1
        liveBuffers.append(buffer)
        playerNode.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                guard myGen == self.generation else { return }
                self.pendingBuffers = max(0, self.pendingBuffers - 1)
                if !self.liveBuffers.isEmpty {
                    self.liveBuffers.removeFirst()
                }
                self.recomputeState()
            }
        }
    }

    func stop() {
        AppLog.info("Stop requested")
        currentTask?.cancel()
        currentTask = nil
        generation &+= 1
        playerNode.stop()
        pendingBuffers = 0
        isGenerating = false
        liveBuffers.removeAll()
        ApolloSettings.shared.state = .idle
    }
}

private func qwen3LanguageName(for iso: String) -> String {
    switch iso {
    case "en": return "English"
    case "zh": return "Chinese"
    case "ja": return "Japanese"
    case "ko": return "Korean"
    case "de": return "German"
    case "fr": return "French"
    case "ru": return "Russian"
    case "pt": return "Portuguese"
    case "es": return "Spanish"
    case "it": return "Italian"
    default:   return "English"
    }
}

@MainActor
func speak(_ text: String) {
    SpeechEngine.shared.speak(text)
}

func chunkText(_ text: String, maxChars: Int) -> [String] {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.count <= maxChars { return [trimmed] }

    let pattern = "(?<=[.!?。!?])\\s*"
    let sentences: [String]
    if let regex = try? NSRegularExpression(pattern: pattern) {
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        let matches = regex.matches(in: trimmed, range: range)
        var result: [String] = []
        var cursor = trimmed.startIndex
        for match in matches {
            if let r = Range(match.range, in: trimmed) {
                let s = String(trimmed[cursor..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty { result.append(s) }
                cursor = r.upperBound
            }
        }
        let tail = String(trimmed[cursor...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { result.append(tail) }
        sentences = result
    } else {
        return [trimmed]
    }

    var chunks: [String] = []
    var current = ""
    for s in sentences {
        let candidate = current.isEmpty ? s : current + " " + s
        if candidate.count > maxChars && !current.isEmpty {
            chunks.append(current); current = s
        } else {
            current = candidate
        }
    }
    if !current.isEmpty { chunks.append(current) }
    return chunks.isEmpty ? [trimmed] : chunks
}

func pcmBuffer(from audio: MLXArray, format: AVAudioFormat) -> AVAudioPCMBuffer? {
    let samples = audio.asArray(Float.self)
    let frameCount = AVAudioFrameCount(samples.count)
    guard frameCount > 0,
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return nil }
    buffer.frameLength = frameCount
    samples.withUnsafeBufferPointer { src in
        guard let base = src.baseAddress, let dst = buffer.floatChannelData?[0] else { return }
        dst.update(from: base, count: src.count)
    }
    return buffer
}
