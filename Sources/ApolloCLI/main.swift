import Foundation
import AVFoundation
import MLXAudioTTS
import MLXAudioCore
import MLX
import MLXLMCommon

let qwen3TTSRepo = "mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit"

struct CLIArgs {
    var text: String?
    var speaker: String = "Ryan"
    var language: String = "English"
    var output: String?
    var play: Bool = false
    var listSpeakers: Bool = false
    var listLanguages: Bool = false
}

func parseArgs() -> CLIArgs {
    var args = CLIArgs()
    let argv = CommandLine.arguments
    var i = 1
    while i < argv.count {
        let a = argv[i]
        switch a {
        case "--text", "-t":
            i += 1
            if i < argv.count { args.text = argv[i] }
        case "--speaker", "-s":
            i += 1
            if i < argv.count { args.speaker = argv[i] }
        case "--language", "-l":
            i += 1
            if i < argv.count { args.language = argv[i] }
        case "--output", "-o":
            i += 1
            if i < argv.count { args.output = argv[i] }
        case "--play", "-p":
            args.play = true
        case "--speakers":
            args.listSpeakers = true
        case "--languages":
            args.listLanguages = true
        case "--help", "-h":
            printUsage()
            exit(0)
        default:
            if args.text == nil && !a.hasPrefix("-") {
                args.text = a
            }
        }
        i += 1
    }
    return args
}

func printUsage() {
    let usage = """
    apollo — multilingual text-to-speech (Qwen3-TTS)

    USAGE
      apollo [options] "text to speak"
      echo "text" | apollo [options]

    OPTIONS
      -t, --text TEXT       Text to synthesize (or read from stdin if omitted)
      -s, --speaker NAME    Speaker name (default: Ryan)
      -l, --language LANG   Language: English, Japanese, French, Chinese,
                            Korean, German, Spanish, Italian, Portuguese, Russian
                            (default: English)
      -o, --output PATH     Save audio to WAV file at PATH
      -p, --play            Play audio through default output (default if no --output)
          --speakers        List the 9 supported speakers
          --languages       List the 10 supported languages
      -h, --help            Show this help

    EXAMPLES
      apollo "Hello, world."
      apollo --speaker Ono_Anna --language Japanese "こんにちは"
      apollo --output out.wav "Save me to a file."
      echo "Pipe me in" | apollo --speaker Aiden
    """
    print(usage)
}

let speakers: [(id: String, native: String, desc: String)] = [
    ("Vivian",   "Chinese",  "Bright, slightly edgy young female"),
    ("Serena",   "Chinese",  "Warm, gentle young female"),
    ("Uncle_Fu", "Chinese",  "Seasoned male, low & mellow"),
    ("Dylan",    "Chinese",  "Youthful male, Beijing dialect"),
    ("Eric",     "Chinese",  "Lively male, Sichuan dialect"),
    ("Ryan",     "English",  "Dynamic male, rhythmic drive"),
    ("Aiden",    "English",  "Sunny American male, clear midrange"),
    ("Ono_Anna", "Japanese", "Playful female, light & nimble"),
    ("Sohee",    "Korean",   "Warm female, rich emotion"),
]

let languages = [
    "English", "Chinese", "Japanese", "Korean", "French",
    "German", "Spanish", "Italian", "Portuguese", "Russian"
]

func resolveText(_ args: CLIArgs) -> String? {
    if let t = args.text, !t.isEmpty { return t }
    if isatty(fileno(stdin)) != 0 { return nil }
    let stdin = FileHandle.standardInput
    let data = stdin.readDataToEndOfFile()
    return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
}

func writeWAV(_ audio: MLXArray, sampleRate: Double, to url: URL) throws {
    let samples = audio.asArray(Float.self)
    guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
        throw NSError(domain: "apollo", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad format"])
    }
    let audioFile = try AVAudioFile(forWriting: url, settings: format.settings)
    let frameCount = AVAudioFrameCount(samples.count)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
        throw NSError(domain: "apollo", code: 2, userInfo: [NSLocalizedDescriptionKey: "Bad buffer"])
    }
    buffer.frameLength = frameCount
    samples.withUnsafeBufferPointer { src in
        buffer.floatChannelData![0].update(from: src.baseAddress!, count: src.count)
    }
    try audioFile.write(from: buffer)
}

@MainActor
func playAudio(_ audio: MLXArray, sampleRate: Double) async {
    guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
    let samples = audio.asArray(Float.self)
    let frameCount = AVAudioFrameCount(samples.count)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return }
    buffer.frameLength = frameCount
    samples.withUnsafeBufferPointer { src in
        buffer.floatChannelData![0].update(from: src.baseAddress!, count: src.count)
    }

    let engine = AVAudioEngine()
    let node = AVAudioPlayerNode()
    engine.attach(node)
    engine.connect(node, to: engine.mainMixerNode, format: format)
    do {
        try engine.start()
    } catch {
        FileHandle.standardError.write("Audio engine failed: \(error)\n".data(using: .utf8)!)
        return
    }

    let done = AsyncStream<Void> { continuation in
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in
            continuation.yield()
            continuation.finish()
        }
        node.play()
    }
    for await _ in done { break }
    engine.stop()
}

@MainActor
func run() async {
    let args = parseArgs()

    if args.listSpeakers {
        print("Speakers:")
        for s in speakers {
            print("  \(s.id.padding(toLength: 12, withPad: " ", startingAt: 0)) \(s.native.padding(toLength: 9, withPad: " ", startingAt: 0)) \(s.desc)")
        }
        return
    }
    if args.listLanguages {
        print("Languages:")
        for l in languages { print("  \(l)") }
        return
    }

    guard let text = resolveText(args) else {
        FileHandle.standardError.write("No text provided. Use --text or pipe via stdin.\n".data(using: .utf8)!)
        FileHandle.standardError.write("Try: apollo --help\n".data(using: .utf8)!)
        exit(2)
    }

    let validSpeakers = Set(speakers.map { $0.id })
    guard validSpeakers.contains(args.speaker) else {
        FileHandle.standardError.write("Unknown speaker: \(args.speaker). Try apollo --speakers.\n".data(using: .utf8)!)
        exit(2)
    }
    let validLangs = Set(languages)
    guard validLangs.contains(args.language) else {
        FileHandle.standardError.write("Unknown language: \(args.language). Try apollo --languages.\n".data(using: .utf8)!)
        exit(2)
    }

    FileHandle.standardError.write("Loading Qwen3-TTS…\n".data(using: .utf8)!)
    let model: Qwen3TTSModel
    do {
        model = try await Qwen3TTSModel.fromPretrained(qwen3TTSRepo)
    } catch {
        FileHandle.standardError.write("Model load failed: \(error)\n".data(using: .utf8)!)
        exit(1)
    }

    let params = GenerateParameters(
        maxTokens: 4096,
        temperature: 0.7,
        topP: 0.9,
        repetitionPenalty: 1.05,
        repetitionContextSize: 20
    )

    FileHandle.standardError.write("Generating…\n".data(using: .utf8)!)
    let audio: MLXArray
    do {
        audio = try await model.generate(
            text: text,
            voice: args.speaker,
            refAudio: nil,
            refText: nil,
            language: args.language,
            generationParameters: params
        )
    } catch {
        FileHandle.standardError.write("Generation failed: \(error)\n".data(using: .utf8)!)
        exit(1)
    }

    let sr = Double(model.sampleRate)

    if let out = args.output {
        let url = URL(fileURLWithPath: out)
        do {
            try writeWAV(audio, sampleRate: sr, to: url)
            FileHandle.standardError.write("Saved: \(url.path)\n".data(using: .utf8)!)
        } catch {
            FileHandle.standardError.write("Write failed: \(error)\n".data(using: .utf8)!)
            exit(1)
        }
    }

    let shouldPlay = args.play || args.output == nil
    if shouldPlay {
        await playAudio(audio, sampleRate: sr)
    }
}

await run()
