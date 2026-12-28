import Foundation
import MetricKit
import SwiftUI
import UIKit

/// A log kept on this phone only; it leaves the device when the user shares it.
/// Never write amounts, notes, account names or passwords here.
final class AppLog: NSObject, MXMetricManagerSubscriber {
    static let shared = AppLog()

    let url: URL
    private let queue = DispatchQueue(label: "strawmb.log")
    private let limit = 512 * 1024
    private let formatter: DateFormatter
    private static let cleanKey = "log.inForeground"

    // Watchdog state, used on `queue` only.
    private var timer: DispatchSourceTimer?
    private var pingSent: Date?
    private var stalled = false
    private var screen = "-"

    private override init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("StrawMB-log.txt")
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm:ss.SSS"
        super.init()
    }

    func start() {
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
        write("啟動 \(version) iOS \(UIDevice.current.systemVersion)")
        if UserDefaults.standard.bool(forKey: Self.cleanKey) { write("上次在使用中異常結束（當機或被強制關閉）") }
        NSSetUncaughtExceptionHandler { error in
            AppLog.shared.write("未捕捉例外 \(error.name.rawValue): \(error.reason ?? "")\n"
                + error.callStackSymbols.joined(separator: "\n"), wait: true)
        }
        MXMetricManager.shared.add(self)
    }

    func erase() {
        queue.async { try? FileManager.default.removeItem(at: self.url) }
    }

    func setActive(_ active: Bool) {
        UserDefaults.standard.set(active, forKey: Self.cleanKey)
        write(active ? "回到前景" : "離開前景")
        queue.async {
            self.timer?.cancel()
            self.timer = nil
            self.pingSent = nil
            self.stalled = false
            guard active else { return }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + 1, repeating: 0.5)
            timer.setEventHandler { [weak self] in self?.ping() }
            timer.resume()
            self.timer = timer
        }
    }

    /// Notes when the main thread takes more than two seconds to answer.
    private func ping() {
        if let sent = pingSent {
            if !stalled, Date().timeIntervalSince(sent) > 2 {
                stalled = true
                append("主畫面停住超過 2 秒，畫面：\(screen)")
            }
            return
        }
        let sent = Date()
        pingSent = sent
        DispatchQueue.main.async {
            self.queue.async {
                guard self.pingSent == sent else { return }
                if self.stalled { self.append(String(format: "主畫面恢復，停了 %.1f 秒", Date().timeIntervalSince(sent))) }
                self.stalled = false
                self.pingSent = nil
            }
        }
    }

    func appeared(_ name: String) {
        queue.async {
            self.screen = name
            self.append("進入 \(name)")
        }
    }

    func write(_ message: String, wait: Bool = false) {
        if wait { queue.sync { append(message) } } else { queue.async { self.append(message) } }
    }

    private func append(_ message: String) {
        let line = Data("\(formatter.string(from: Date())) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            try? handle.write(contentsOf: line)
            // Keep the newer half when the file grows past the limit.
            if size > limit, let data = try? Data(contentsOf: url) {
                try? Data(data.suffix(limit / 2)).write(to: url, options: .atomic)
            }
        } else {
            try? line.write(to: url, options: .atomic)
        }
    }

    func text() -> String {
        queue.sync { (try? Data(contentsOf: url)).map { String(decoding: $0.suffix(60_000), as: UTF8.self) } ?? "" }
    }

    func clear() {
        queue.sync { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: Crash and hang reports from the system (delivered on a later launch)

    func didReceive(_ payloads: [MXMetricPayload]) {}

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            write("系統診斷 " + String(decoding: payload.jsonRepresentation().prefix(40_000), as: UTF8.self))
        }
    }
}

extension View {
    /// Records that this screen was shown and left.
    func logged(_ name: String) -> some View {
        onAppear { AppLog.shared.appeared(name) }
            .onDisappear { AppLog.shared.write("離開 \(name)") }
    }
}
