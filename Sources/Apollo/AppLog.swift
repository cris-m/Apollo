import Foundation
import os

enum AppLog {
    private static let osLog = Logger(subsystem: "com.local.apollo.narrator", category: "apollo")

    private static let fileURL: URL? = {
        let fm = FileManager.default
        let base = fm.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("Apollo", isDirectory: true)
        guard let base else { return nil }
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("Apollo.log")
    }()

    private static let queue = DispatchQueue(label: "apollo.log", qos: .utility)
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func info(_ message: @autoclosure () -> String, file: String = #file, line: Int = #line) {
        let m = message()
        osLog.info("\(m, privacy: .public)")
        write(level: "INFO", message: m, file: file, line: line)
    }

    static func error(_ message: @autoclosure () -> String, file: String = #file, line: Int = #line) {
        let m = message()
        osLog.error("\(m, privacy: .public)")
        write(level: "ERROR", message: m, file: file, line: line)
    }

    static func debug(_ message: @autoclosure () -> String, file: String = #file, line: Int = #line) {
        let m = message()
        osLog.debug("\(m, privacy: .public)")
        #if DEBUG
        write(level: "DEBUG", message: m, file: file, line: line)
        #endif
    }

    private static func write(level: String, message: String, file: String, line: Int) {
        guard let fileURL else { return }
        let timestamp = dateFormatter.string(from: Date())
        let basename = (file as NSString).lastPathComponent
        let line = "\(timestamp) \(level.padding(toLength: 5, withPad: " ", startingAt: 0)) [\(basename):\(line)] \(message)\n"
        queue.async {
            guard let data = line.data(using: .utf8) else { return }
            if FileManager.default.fileExists(atPath: fileURL.path) {
                if let handle = try? FileHandle(forWritingTo: fileURL) {
                    defer { try? handle.close() }
                    try? handle.seekToEnd()
                    try? handle.write(contentsOf: data)
                }
            } else {
                try? data.write(to: fileURL)
            }
        }
    }
}
