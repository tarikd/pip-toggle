// Loads the real extension into WebKit, clicks its toolbar button on test pages,
// and checks which <video> ends up in Picture in Picture.
import AppKit
import WebKit

@MainActor final class Tab: NSObject, WKWebExtensionTab {
    let view: WKWebView; weak var win: Win?
    init(_ v: WKWebView) { view = v }
    func webView(for c: WKWebExtensionContext) -> WKWebView? { view }
    func window(for c: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { win }
    func url(for c: WKWebExtensionContext) -> URL? { view.url }
    func isSelected(for c: WKWebExtensionContext) -> Bool { true }
}
@MainActor final class Win: NSObject, WKWebExtensionWindow {
    let tab: Tab
    init(_ t: Tab) { tab = t; super.init(); t.win = self }
    func tabs(for c: WKWebExtensionContext) -> [any WKWebExtensionTab] { [tab] }
    func activeTab(for c: WKWebExtensionContext) -> (any WKWebExtensionTab)? { tab }
}
@MainActor final class Host: NSObject, WKWebExtensionControllerDelegate {
    var win: Win!
    func webExtensionController(_ c: WKWebExtensionController, openWindowsFor e: WKWebExtensionContext) -> [any WKWebExtensionWindow] { [win] }
    func webExtensionController(_ c: WKWebExtensionController, focusedWindowFor e: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { win }
}

@objc protocol QuietEval { func _evaluateJavaScriptWithoutUserGesture(_ s: String, completionHandler: @escaping (Any?, Error?) -> Void) }

@MainActor func run() async throws -> Bool {
    let ext = try await WKWebExtension(resourceBaseURL: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
    let context = WKWebExtensionContext(for: ext)
    context.isInspectable = true
    for p in ext.requestedPermissions { context.setPermissionStatus(.grantedExplicitly, for: p) }
    let group = CommandLine.arguments[2]
    let allSites = group != "click-only"
    if allSites { for m in ext.requestedPermissionMatchPatterns { context.setPermissionStatus(.grantedExplicitly, for: m) } }

    let controller = WKWebExtensionController(configuration: .nonPersistent())
    let host = Host(); controller.delegate = host
    let config = WKWebViewConfiguration()
    config.webExtensionController = controller
    config.mediaTypesRequiringUserActionForPlayback = []
    config.preferences.setValue(true, forKey: "allowsPictureInPictureMediaPlayback")
    let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), configuration: config)
    let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "PiP Toggle tests"; window.contentView = view; window.center()
    let offset = Double(["prompt", "direct", "embeds", "click-only"].firstIndex(of: group)! * 70)
    window.setFrameOrigin(NSPoint(x: window.frame.minX - 100 + offset, y: window.frame.minY + 100 - offset)); window.orderFrontRegardless()
    let tab = Tab(view); host.win = Win(tab)
    try controller.load(context)
    controller.didOpenWindow(host.win); controller.didFocusWindow(host.win)
    controller.didOpenTab(tab); controller.didActivateTab(tab, previousActiveTab: nil)

    for e in ext.errors + context.errors { print("FAIL [\(group)] extension error:", e.localizedDescription) }

    // Page queries must not count as user gestures, or they would hide the bug under test.
    let quiet = unsafeBitCast(view, to: QuietEval.self)
    func js(_ s: String) async -> String {
        await withCheckedContinuation { k in quiet._evaluateJavaScriptWithoutUserGesture(s) { r, _ in k.resume(returning: (r as? String) ?? "nil") } }
    }
    func wait(_ s: String, for want: String, _ tenths: Int = 30) async -> String {
        var got = ""
        for _ in 0..<tenths { got = await js(s); if got == want { break }; try? await Task.sleep(for: .milliseconds(100)) }
        return got
    }
    func pause(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    var ok = true
    func check(_ name: String, _ got: String, _ want: String) {
        let pass = got == want; ok = ok && pass
        print(pass ? "PASS" : "FAIL", "[\(group)]", name, pass ? "" : "— got \(got), wanted \(want)")
    }
    func open(_ page: String, ready: String) async {
        view.load(URLRequest(url: URL(string: "http://127.0.0.1:8765/\(page)")!))
        let r = await wait("String(document.readyState==='complete' && location.pathname==='/\(page)' && (\(ready)))", for: "true", 80)
        if r != "true" { check("\(page) loads", await js("location.pathname+' '+document.readyState+' '+[...document.querySelectorAll('video')].map(v=>v.id+' rs'+v.readyState+' ns'+v.networkState+' paused:'+v.paused).join(', ')+' '+document.visibilityState"), "true") }
        await pause(400)
    }
    func expect(_ name: String, _ expr: String, _ want: String) async { check(name, await wait(expr, for: want), want); await pause(500) }
    func toolbar() async { context.performAction(for: tab); await pause(100) }
    func mouse(_ x: Double, _ y: Double) async {   // CSS coordinates, real input events
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 700 - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            if type == .leftMouseDown { view.mouseDown(with: e) } else { view.mouseUp(with: e) }
        }
        await pause(100)
    }
    func optionP() async {
        window.makeFirstResponder(view)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: .option, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "π", charactersIgnoringModifiers: "p", isARepeat: false, keyCode: 35)!
            if type == .keyDown { view.keyDown(with: e) } else { view.keyUp(with: e) }
        }
        await pause(100)
    }
    func badge() -> String { context.action(for: tab)?.badgeText ?? "" }

    let playing = "player.videoWidth>0 && !player.paused"
    let modes = "[...document.querySelectorAll('video')].map(v=>v.id+':'+v.webkitPresentationMode).join(' ')"
    let mode = "player.webkitPresentationMode"
    let prompt = "String(!!document.querySelector('[data-pip-toggle-prompt]'))"
    let off = "placeholder:inline trailer:inline player:inline", on = "placeholder:inline trailer:inline player:picture-in-picture"

    if group == "prompt" || group == "click-only" {
        // The bug: even with a full user gesture, PiPifier's choice of video does nothing.
        await open("prime-like.html", ready: playing)
        _ = try? await view.evaluateJavaScript("document.getElementsByTagName('video')[0].webkitSetPresentationMode('picture-in-picture');1"); await pause(1000)
        check("Prime-like: PiPifier's method (first video) does nothing", await js(modes), off)
        _ = try? await view.evaluateJavaScript("player.webkitSetPresentationMode('picture-in-picture');1")
        await expect("Prime-like: control, same call on the real player works", modes, on)
        await toolbar()
        await expect("Prime-like: toolbar leaves PiP started by something else", modes, off)

        await open("prime-like.html", ready: playing); await toolbar()
        await expect("Prime-like, page never clicked: toolbar shows the prompt", prompt, "true")
        check("Prime-like: PiP has not started yet", await js(modes), off)
        await mouse(200, 20 + 281 + 112)
        await expect("Prime-like: clicking the prompt starts PiP on the real player", modes, on)
        await expect("Prime-like: prompt goes away", prompt, "false")
        await toolbar()
        await expect("Prime-like: toolbar again leaves PiP", modes, off)
    }
    if group == "direct" {
        await open("prime-like.html", ready: playing); await mouse(700, 600); await toolbar()
        await expect("Prime-like, page clicked before: toolbar starts PiP directly", modes, on)
        await pause(500); check("Prime-like: no prompt needed", await js(prompt), "false")
        await toolbar(); await expect("Prime-like: toolbar again leaves PiP", modes, off)

        await open("prime-like.html", ready: playing); await optionP()
        await expect("Prime-like, page never clicked: Option-P starts PiP", modes, on)
        await optionP(); await expect("Prime-like: Option-P again leaves PiP", modes, off)
    }
    if group == "embeds" {
        await open("simple.html", ready: playing); await mouse(50, 225 + 30); await optionP(); await pause(1000)
        check("Option-P while typing in a field is left alone", await js("(document.activeElement.id)+' '+\(mode)"), "field inline")

        await open("shadow.html", ready: "host.shadowRoot.getElementById('player').videoWidth>0"); await optionP()
        await expect("Video inside a web component: Option-P starts PiP", "host.shadowRoot.getElementById('player').webkitPresentationMode", "picture-in-picture")
        await optionP(); await expect("Web component: Option-P again leaves PiP", "host.shadowRoot.getElementById('player').webkitPresentationMode", "inline")

        await open("iframe.html", ready: "true"); await pause(1200); await toolbar(); await pause(1000); await mouse(200, 112)
        await expect("Embedded player from another site: toolbar and prompt start PiP", "window.frameMode", "picture-in-picture")
        await toolbar(); await expect("Embedded player: toolbar again leaves PiP", "window.frameMode", "inline")

        await open("none.html", ready: "true"); context.performAction(for: tab); await pause(700)
        check("Page without a video: badge shows", badge(), "–"); await pause(2300)
        check("Page without a video: badge clears", badge(), "")
    }
    for e in context.errors { check("no extension errors", e.localizedDescription, "") }
    return ok
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    do { exit(try await run() ? 0 : 1) } catch { print("ERROR", error); exit(2) }
}
app.run()
