import Foundation
#if os(macOS)
import AppKit
#elseif os(watchOS)
import WatchKit
#else
import UIKit
#endif

@MainActor
enum Effects {
    static func run(_ fx: [String: Any], _ store: Store) {
        switch fx["fx"] as? String {
        case "fetch": fetch(fx, store)
        case "after":
            guard let to = target(fx, "to") else { return }
            let ms = min(max(0, fx["ms"] as? Double ?? 0), 1e12)
            Task {
                try? await Task.sleep(for: .milliseconds(Int64(ms)))
                store.send(to, "")
            }
        case "open":
            guard let url = url(fx, ["http", "https", "mailto", "tel"]) else {
                log.error("open: refused URL")
                return
            }
            open(url)
        case "copy": copy(fx["text"] as? String ?? "")
        default: log.error("unknown effect")
        }
    }

    private static func target(_ fx: [String: Any], _ key: String) -> UInt32? {
        (fx[key] as? NSNumber).flatMap { UInt32(exactly: $0.int64Value) }
    }

    private static func url(_ fx: [String: Any], _ schemes: [String]) -> URL? {
        guard let url = (fx["url"] as? String).flatMap(URL.init(string:)),
              let scheme = url.scheme?.lowercased(), schemes.contains(scheme) else { return nil }
        return url
    }

    private static func fetch(_ fx: [String: Any], _ store: Store) {
        let ok = target(fx, "ok"), err = target(fx, "err")
        let reply = { (to: UInt32?, value: String) in
            if let to { store.send(to, value) }
        }
        guard let url = url(fx, ["http", "https"]) else { return reply(err, "Bad URL") }
        var request = URLRequest(url: url)
        request.httpMethod = (fx["method"] as? String)?.uppercased() ?? "GET"
        if let body = fx["body"] as? String {
            request.httpBody = Data(body.utf8)
            request.setValue("text/plain;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        }
        Task {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if (200..<300).contains(code) {
                    reply(ok, String(decoding: data, as: UTF8.self))
                } else {
                    reply(err, "HTTP \(code)")
                }
            } catch {
                reply(err, error.localizedDescription)
            }
        }
    }

    private static func open(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #elseif os(watchOS)
        WKApplication.shared().openSystemURL(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }

    private static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif os(iOS) || os(visionOS)
        UIPasteboard.general.string = text
        #else
        log.error("copy: this platform has no clipboard")
        #endif
    }
}
