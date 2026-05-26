import AppKit

@MainActor
final class ServiceProvider: NSObject {
    @objc func speakSelection(
        _ pasteboard: NSPasteboard,
        userData: String,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let raw = pasteboard.string(forType: .string) else {
            error.pointee = "No text selected." as NSString
            return
        }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            error.pointee = "No text selected." as NSString
            return
        }
        AppLog.info("Service invoked with \(text.count) chars")
        speak(text)
    }
}
