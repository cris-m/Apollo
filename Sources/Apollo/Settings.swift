import Foundation
import Observation
import ServiceManagement

enum ApolloState {
    case idle
    case loading
    case preparing
    case speaking
}

extension ApolloState {
    var isBusy: Bool {
        switch self {
        case .preparing, .speaking: return true
        case .idle, .loading: return false
        }
    }
}

private enum DefaultsKey {
    static let language = "apollo.language"
    static let qwenSpeaker = "apollo.qwenSpeaker"
    static let temperature = "apollo.temperature"
    static let topP = "apollo.topP"
    static let repetitionPenalty = "apollo.repetitionPenalty"
}

@Observable
@MainActor
final class ApolloSettings {
    static let shared = ApolloSettings()

    var state: ApolloState = .idle

    var language: String {
        didSet { UserDefaults.standard.set(language, forKey: DefaultsKey.language) }
    }
    var qwenSpeaker: String {
        didSet { UserDefaults.standard.set(qwenSpeaker, forKey: DefaultsKey.qwenSpeaker) }
    }
    var temperature: Double {
        didSet { UserDefaults.standard.set(temperature, forKey: DefaultsKey.temperature) }
    }
    var topP: Double {
        didSet { UserDefaults.standard.set(topP, forKey: DefaultsKey.topP) }
    }
    var repetitionPenalty: Double {
        didSet { UserDefaults.standard.set(repetitionPenalty, forKey: DefaultsKey.repetitionPenalty) }
    }

    private init() {
        let d = UserDefaults.standard
        let validLanguages = Set(Self.supportedLanguages.map { $0.id })
        let validSpeakers = Set(Self.qwenSpeakers.map { $0.id })

        let storedLang = d.string(forKey: DefaultsKey.language) ?? "en"
        self.language = validLanguages.contains(storedLang) ? storedLang : "en"

        let storedSpeaker = d.string(forKey: DefaultsKey.qwenSpeaker) ?? "Ryan"
        self.qwenSpeaker = validSpeakers.contains(storedSpeaker) ? storedSpeaker : "Ryan"

        self.temperature        = Self.clampedDouble(d, DefaultsKey.temperature,        default: 0.7,  range: 0.1...1.5)
        self.topP               = Self.clampedDouble(d, DefaultsKey.topP,               default: 0.9,  range: 0.5...1.0)
        self.repetitionPenalty  = Self.clampedDouble(d, DefaultsKey.repetitionPenalty,  default: 1.05, range: 1.0...2.0)
    }

    private static func clampedDouble(_ d: UserDefaults, _ key: String, default def: Double, range: ClosedRange<Double>) -> Double {
        let raw = d.object(forKey: key) as? Double
        guard let v = raw else { return def }
        return min(max(v, range.lowerBound), range.upperBound)
    }

    var launchAtLogin: Bool {
        get {
            SMAppService.mainApp.status == .enabled
        }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                AppLog.error("Login item toggle failed: \(error)")
            }
        }
    }
}

struct Language: Identifiable, Hashable {
    let id: String
    let englishName: String
    let nativeName: String
    let flag: String
}

extension ApolloSettings {
    static let supportedLanguages: [Language] = [
        Language(id: "en", englishName: "English",    nativeName: "English",    flag: "🇬🇧"),
        Language(id: "zh", englishName: "Chinese",    nativeName: "中文",        flag: "🇨🇳"),
        Language(id: "ja", englishName: "Japanese",   nativeName: "日本語",      flag: "🇯🇵"),
        Language(id: "ko", englishName: "Korean",     nativeName: "한국어",      flag: "🇰🇷"),
        Language(id: "fr", englishName: "French",     nativeName: "Français",   flag: "🇫🇷"),
        Language(id: "de", englishName: "German",     nativeName: "Deutsch",    flag: "🇩🇪"),
        Language(id: "es", englishName: "Spanish",    nativeName: "Español",    flag: "🇪🇸"),
        Language(id: "it", englishName: "Italian",    nativeName: "Italiano",   flag: "🇮🇹"),
        Language(id: "pt", englishName: "Portuguese", nativeName: "Português",  flag: "🇵🇹"),
        Language(id: "ru", englishName: "Russian",    nativeName: "Русский",    flag: "🇷🇺"),
    ]

    static func language(for id: String) -> Language {
        supportedLanguages.first(where: { $0.id == id }) ?? supportedLanguages[0]
    }
}

struct QwenSpeaker: Identifiable, Hashable {
    let id: String
    let displayName: String
    let description: String
    let nativeLanguageId: String
}

extension ApolloSettings {
    static let qwenSpeakers: [QwenSpeaker] = [
        QwenSpeaker(id: "Vivian",   displayName: "Vivian",
                    description: "Bright, slightly edgy young female", nativeLanguageId: "zh"),
        QwenSpeaker(id: "Serena",   displayName: "Serena",
                    description: "Warm, gentle young female",          nativeLanguageId: "zh"),
        QwenSpeaker(id: "Uncle_Fu", displayName: "Uncle Fu",
                    description: "Seasoned male, low & mellow",        nativeLanguageId: "zh"),
        QwenSpeaker(id: "Dylan",    displayName: "Dylan",
                    description: "Youthful male, Beijing dialect",     nativeLanguageId: "zh"),
        QwenSpeaker(id: "Eric",     displayName: "Eric",
                    description: "Lively male, Sichuan dialect",       nativeLanguageId: "zh"),
        QwenSpeaker(id: "Ryan",     displayName: "Ryan",
                    description: "Dynamic male, rhythmic drive",       nativeLanguageId: "en"),
        QwenSpeaker(id: "Aiden",    displayName: "Aiden",
                    description: "Sunny American male, clear midrange", nativeLanguageId: "en"),
        QwenSpeaker(id: "Ono_Anna", displayName: "Ono Anna",
                    description: "Playful female, light & nimble",     nativeLanguageId: "ja"),
        QwenSpeaker(id: "Sohee",    displayName: "Sohee",
                    description: "Warm female, rich emotion",          nativeLanguageId: "ko"),
    ]

    static func defaultQwenSpeaker(for languageId: String) -> String {
        if let native = qwenSpeakers.first(where: { $0.nativeLanguageId == languageId }) {
            return native.id
        }
        return "Ryan"
    }
}
