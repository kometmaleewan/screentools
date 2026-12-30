import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// หน้าต่างวาดไดอะแกรม: Excalidraw ที่แถมมาในแอป (Resources/diagram) ไม่ใช้อินเทอร์เน็ต
// แต่ละไดอะแกรมเป็นไฟล์ diagrams/<id>.json ในโฟลเดอร์ข้อมูลของแอป
enum DiagramFiles {
    static var folder: URL { VocabFile.folder.appendingPathComponent("diagrams") }

    // ชื่อไฟล์มาจากหน้าเว็บ จึงรับเฉพาะตัวอักษรและตัวเลข
    static func url(_ id: String) -> URL? {
        guard !id.isEmpty, id.count <= 64, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
        return folder.appendingPathComponent(id + ".json")
    }

    static func list() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [:] }
        var found: [String: String] = [:]
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "json" {
            found[file.deletingPathExtension().lastPathComponent] = try String(contentsOf: file, encoding: .utf8)
        }
        return found
    }

    static func save(_ id: String, _ json: String) throws {
        guard let file = url(id) else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: file, options: .atomic)
    }

    // ลบแล้วไปอยู่ในถังขยะ เผื่อกดผิด
    static func delete(_ id: String) throws {
        guard let file = url(id) else { throw CocoaError(.fileNoSuchFile) }
        if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.trashItem(at: file, resultingItemURL: nil)
        }
    }
}

@MainActor
final class DiagramWindow: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply, WKURLSchemeHandler {
    static let scheme = "screentools-diagram"
    private(set) var window: NSWindow!
    private(set) var web: WKWebView!

    // สร้างตอนกดครั้งแรก เพื่อไม่ให้แอปหนักถ้าไม่ได้ใช้
    func build() {
        guard window == nil else { return }
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(self, forURLScheme: Self.scheme)
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "store")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.setValue(false, forKey: "drawsBackground")  // ให้เห็นกระจกของหน้าต่าง

        let screen = NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 800)
        let size = NSSize(width: min(1100, screen.width - 40), height: min(740, screen.height - 90))
        window = NSWindow(contentRect: NSRect(x: screen.maxX - size.width - 8, y: screen.minY + 70, width: size.width, height: size.height),
                          styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "ไดอะแกรม"
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 800, height: 560)
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenPrimary]
        window.delegate = self
        let glass = NSHostingView(rootView: Color.clear.glassWindow())
        glass.sizingOptions = []
        web.frame = glass.bounds
        web.autoresizingMask = [.width, .height]
        glass.addSubview(web)
        window.contentView = glass
        window.setFrameAutosaveName("diagramWindow")
        web.load(URLRequest(url: URL(string: Self.scheme + "://app/index.html")!))
    }

    // กดซ้ำตอนอยู่หน้าสุด = ปิด ถ้าโดนหน้าต่างอื่นบังอยู่ = เอาขึ้นมา
    func toggle() {
        if let window, window.isVisible, window.isKeyWindow { return window.close() }
        History.log("เปิดเครื่องมือ", "ไดอะแกรม")
        build()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(web)
        NSApp.activate(ignoringOtherApps: true)
    }

    // บันทึกที่ค้างทันที ไม่รอเวลาหน่วง
    func windowWillClose(_ notification: Notification) {
        web.evaluateJavaScript("dispatchEvent(new Event('pagehide'))", completionHandler: nil)
    }

    // MARK: ไฟล์ของหน้าเว็บ

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let types = ["html": "text/html", "js": "text/javascript", "css": "text/css", "woff2": "font/woff2"]
        guard let url = task.request.url, !url.path.contains(".."),
              let root = Bundle.main.resourceURL?.appendingPathComponent("diagram"),
              let type = types[url.pathExtension],
              let data = try? Data(contentsOf: root.appendingPathComponent(url.path)),
              let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
                "Content-Type": type.hasPrefix("text") ? type + "; charset=utf-8" : type, "Content-Length": String(data.count)])
        else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
        task.didReceive(answer)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    // ลิงก์ในหน้าช่วยเหลือเปิดข้างนอก หน้าต่างนี้แสดงแต่ไฟล์ของแอป
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, url.scheme != Self.scheme else { return decisionHandler(.allow) }
        if action.navigationType == .linkActivated, url.scheme == "https" { NSWorkspace.shared.open(url) }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.navigationType == .linkActivated, let url = action.request.url, url.scheme == "https" { NSWorkspace.shared.open(url) }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    // MARK: คำสั่งจากหน้าเว็บ

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.protocol == Self.scheme,
              let body = message.body as? [String: Any], let op = body["op"] as? String else { return replyHandler(["error": "bad"], nil) }
        let id = body["id"] as? String ?? ""
        do {
            switch op {
            case "list": replyHandler(["docs": try DiagramFiles.list()], nil)
            case "set":
                try DiagramFiles.save(id, body["json"] as? String ?? "")
                replyHandler(["ok": true], nil)
            case "delete":
                try DiagramFiles.delete(id)
                replyHandler(["ok": true], nil)
            case "image":
                guard let data = Data(base64Encoded: body["data"] as? String ?? "") else { return replyHandler(["error": "bad"], nil) }
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.png]
                panel.nameFieldStringValue = body["name"] as? String ?? "diagram.png"
                panel.beginSheetModal(for: window) { answer in
                    guard answer == .OK, let url = panel.url else { return replyHandler(["error": "declined"], nil) }
                    do {
                        try data.write(to: url, options: .atomic)
                        replyHandler(["status": "saved"], nil)
                    } catch { replyHandler(["error": "unavailable"], nil) }
                }
            default: replyHandler(["error": "bad"], nil)
            }
        } catch {
            NSLog("diagram %@: %@", op, error.localizedDescription)
            replyHandler(["error": "unavailable"], nil)
        }
    }
}
