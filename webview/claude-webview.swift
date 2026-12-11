// claude-cockpit: Live-DOM HTML & SVG artifact viewer (macOS Cocoa + WKWebView).
//
// Modes:
//   claude-webview --ping <sock>
//   claude-webview --send <sock> <command-line>
//   claude-webview --listen <sock> [--theme <claude-theme.sh>] [--hooks <dir>]
//                  [--origin <%N>] [--repo <dir>] [--no-activate] [--hidden]
//                  [--allow-eval] [--idle-exit <seconds>] [file...]
//
// The window floats over the terminal's window like a tmux popup, in one of three
// places: centred, or docked over its left or right half so the editor pane stays in
// view (decision 32). Alt , and Alt . (or Alt Left and Alt Right) step between them,
// and PLACE over the socket sets one. --idle-exit quits after that many seconds with
// no socket command; the test rig's hidden viewers use it, so a run killed outright
// cannot leave one behind.
//
// Pages run offline: a content rule list blocks every load that is not file:, about:,
// data: or blob: (decision 31). EVAL over the socket is refused unless the viewer was
// started with --allow-eval, which only tests/artifacts-test.sh passes.
//
// Built on demand into ~/.claude/status/bin/claude-webview by
// claude/hooks/artifacts/claude-webview-build.sh using /usr/bin/swiftc.
// Zero third-party dependencies; palette is parsed from claude-theme.sh at runtime.

import Cocoa
import WebKit

// MARK: - Socket Constants & Helpers

private let maxSunPathBytes = 103 // macOS sockaddr_un.sun_path is 104 bytes incl. NUL

private func makeUnixAddr(_ path: String) -> sockaddr_un? {
    let utf8 = Array(path.utf8)
    guard !utf8.isEmpty && utf8.count <= maxSunPathBytes else { return nil }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
        ptr.withMemoryRebound(to: UInt8.self, capacity: utf8.count + 1) { buf in
            for (i, b) in utf8.enumerated() { buf[i] = b }
            buf[utf8.count] = 0
        }
    }
    return addr
}

private func writeAll(_ fd: Int32, _ text: String) {
    let bytes = Array(text.utf8)
    bytes.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress else { return }
        var sent = 0
        while sent < buf.count {
            let n = Darwin.write(fd, base.advanced(by: sent), buf.count - sent)
            if n <= 0 { break }
            sent += n
        }
    }
}

private func readLineFD(_ fd: Int32, maxBytes: Int = 262_144) -> String? {
    var out: [UInt8] = []
    var byte: UInt8 = 0
    while out.count < maxBytes {
        let n = Darwin.read(fd, &byte, 1)
        if n <= 0 { break }
        if byte == 0x0A { break }
        if byte != 0x0D { out.append(byte) }
    }
    if out.isEmpty { return nil }
    return String(bytes: out, encoding: .utf8)
}

private func sendRPC(sockPath: String, message: String, timeoutSec: Int = 5) -> (Int32, String) {
    guard var addr = makeUnixAddr(sockPath) else {
        fputs("claude-webview: socket path exceeds \(maxSunPathBytes) bytes: \(sockPath)\n", stderr)
        return (2, "")
    }
    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return (2, "") }
    defer { Darwin.close(fd) }

    var tv = timeval(tv_sec: timeoutSec, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

    let rc = withUnsafePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
            Darwin.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard rc == 0 else { return (2, "") }

    writeAll(fd, message + "\n")
    Darwin.shutdown(fd, SHUT_WR)

    var data: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 4096)
    while true {
        let n = Darwin.read(fd, &buf, buf.count)
        if n <= 0 { break }
        data.append(contentsOf: buf[0..<n])
    }
    let reply = String(bytes: data, encoding: .utf8)?.trimmingCharacters(in: .newlines) ?? ""
    return (0, reply)
}

// MARK: - Palette (parsed from claude-theme.sh; integer fallbacks avoid literal hex drift)

private struct Palette {
    var bg       = NSColor(srgbRed: 33/255,  green: 31/255,  blue: 48/255,  alpha: 1)
    var bgDark   = NSColor(srgbRed: 26/255,  green: 25/255,  blue: 38/255,  alpha: 1)
    var bgHL     = NSColor(srgbRed: 44/255,  green: 41/255,  blue: 64/255,  alpha: 1)
    var fg       = NSColor(srgbRed: 236/255, green: 223/255, blue: 200/255, alpha: 1)
    var dim      = NSColor(srgbRed: 148/255, green: 140/255, blue: 174/255, alpha: 1)
    var border   = NSColor(srgbRed: 74/255,  green: 69/255,  blue: 102/255, alpha: 1)
    var blue     = NSColor(srgbRed: 111/255, green: 158/255, blue: 242/255, alpha: 1)
    var cyan     = NSColor(srgbRed: 118/255, green: 195/255, blue: 219/255, alpha: 1)
    var green    = NSColor(srgbRed: 166/255, green: 192/255, blue: 106/255, alpha: 1)
    var orange   = NSColor(srgbRed: 245/255, green: 153/255, blue: 63/255,  alpha: 1)

    var bgCSS    = "rgb(33, 31, 48)"
    var fgCSS    = "rgb(236, 223, 200)"
    var linkCSS  = "rgb(118, 195, 219)"

    static func load(from path: String?) -> Palette {
        var p = Palette()
        guard let path = path, let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return p
        }
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("CT_"), let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eq])
            let rest = trimmed[trimmed.index(after: eq)...]
            guard let q1 = rest.firstIndex(of: "'"),
                  let q2 = rest[rest.index(after: q1)...].firstIndex(of: "'") else { continue }
            let val = String(rest[rest.index(after: q1)..<q2])
            guard val.count == 7, val.first == "#",
                  let rgb = UInt32(val.dropFirst(), radix: 16) else { continue }
            let r = CGFloat((rgb >> 16) & 0xFF)
            let g = CGFloat((rgb >> 8) & 0xFF)
            let b = CGFloat(rgb & 0xFF)
            let c = NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: 1.0)
            let css = "rgb(\(Int(r)), \(Int(g)), \(Int(b)))"
            switch key {
            case "CT_BG":      p.bg = c; p.bgCSS = css
            case "CT_BG_DARK": p.bgDark = c
            case "CT_BG_HL":   p.bgHL = c
            case "CT_FG":      p.fg = c; p.fgCSS = css
            case "CT_DIM":     p.dim = c
            case "CT_BORDER":  p.border = c
            case "CT_BLUE":    p.blue = c
            case "CT_CYAN":    p.cyan = c; p.linkCSS = css
            case "CT_GREEN":   p.green = c
            case "CT_ORANGE":  p.orange = c
            default: break
            }
        }
        return p
    }
}

// MARK: - CLI Config

struct Config {
    var listenSock: String = ""
    var themePath: String?
    var hooksDir: String?
    var originPane: String = ""
    var repoPath: String = ""
    var noActivate: Bool = false
    var hidden: Bool = false
    var allowEval: Bool = false
    var idleExit: Int = 0
    var files: [String] = []
}

// MARK: - Placement (decision 32)

/// Where the float sits over the terminal window. Stepping left goes right → centre →
/// left; stepping right goes the other way.
enum Placement: String {
    case left, centre, right

    func stepped(_ direction: Int) -> Placement {
        let order: [Placement] = [.left, .centre, .right]
        let i = order.firstIndex(of: self)! + direction
        return order[max(0, min(order.count - 1, i))]
    }
}

/// A borderless window refuses key status by default, which would leave the key
/// monitor deaf. The float needs keys, so it says yes.
private final class FloatWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// The frame a placement gives inside the terminal window's frame (Cocoa coordinates).
/// Centred is 80% of the terminal in each direction; docked is its left or right half
/// at full height, which uncovers the other half's pane.
func placedFrame(_ place: Placement, in anchor: NSRect) -> NSRect {
    switch place {
    case .centre:
        let w = floor(anchor.width * 0.8), h = floor(anchor.height * 0.8)
        return NSRect(x: anchor.minX + floor((anchor.width - w) / 2),
                      y: anchor.minY + floor((anchor.height - h) / 2), width: w, height: h)
    case .left:
        return NSRect(x: anchor.minX, y: anchor.minY,
                      width: floor(anchor.width / 2), height: anchor.height)
    case .right:
        let w = floor(anchor.width / 2)
        return NSRect(x: anchor.maxX - w, y: anchor.minY, width: w, height: anchor.height)
    }
}

// MARK: - Main Viewer Controller

@MainActor
private final class ViewerApp: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate {
    let config: Config
    let palette: Palette

    var window: NSWindow!
    var webView: WKWebView!
    var titleField: NSTextField!
    var countField: NSTextField!
    var liveDot: NSTextField!
    var prevBtn: NSButton!
    var nextBtn: NSButton!

    var files: [String] = []
    var currentIndex: Int = 0
    var originPane: String = ""
    var repoPath: String = ""
    var isPageReady: Bool = false
    var pendingReadyCallbacks: [() -> Void] = []
    var pendingReloadScroll: (Double, Double)?
    var offlineReady: Bool = false
    var loadWhenOffline: Bool = false
    var place: Placement = .centre
    // Hidden because another app came to the front, so the terminal's return shows it.
    var hiddenWithTerminal: Bool = false
    var lastCommand = Date()

    var serverFD: Int32 = -1
    var dirWatchFD: Int32 = -1
    var dirWatchSource: DispatchSourceFileSystemObject?
    var reloadDebounce: DispatchWorkItem?
    var watchedFilePath: String = ""
    var lastStatSig: String = ""

    let terminalBundles = [
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "com.github.wez.wezterm",
        "io.alacritty",
        "com.apple.Terminal"
    ]

    init(config: Config) {
        self.config = config
        self.palette = Palette.load(from: config.themePath)
        self.files = config.files
        self.originPane = config.originPane
        self.repoPath = config.repoPath
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildWindow()
        installOfflineRules()
        installKeyMonitor()
        installFollowTerminal()
        installIdleExit()
        startSocketServer()

        if !files.isEmpty {
            loadArtifact(at: 0, preserveScroll: false)
        }
        if !config.hidden {
            showFloat()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return !config.hidden
    }

    func applicationWillTerminate(_ notification: Notification) {
        cleanupSocketAndWatch()
    }

    func windowWillClose(_ notification: Notification) {
        cleanupSocketAndWatch()
        if !config.hidden {
            activateTerminal()
            NSApp.terminate(nil)
        }
    }

    private func cleanupSocketAndWatch() {
        stopWatching()
        if serverFD >= 0 {
            Darwin.close(serverFD)
            serverFD = -1
        }
        if !config.listenSock.isEmpty {
            Darwin.unlink(config.listenSock)
        }
    }

    // MARK: UI Construction

    private func buildWindow() {
        var rect = placedFrame(place, in: terminalFrame())
        if config.hidden { rect.origin = NSPoint(x: -10_000, y: -10_000) }
        let w = rect.width, h = rect.height

        // Borderless and above normal windows: a float over the terminal, not a window
        // beside it. yabai is told not to tile it (mac-desktop-dotfiles' yabairc).
        window = FloatWindow(contentRect: rect, styleMask: [.borderless, .resizable],
                             backing: .buffered, defer: false)
        window.delegate = self
        window.title = "Claude Artifact"
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = config.hidden ? .normal : .floating
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let root = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        root.wantsLayer = true
        root.layer?.backgroundColor = palette.bg.cgColor
        root.layer?.cornerRadius = 10
        root.layer?.masksToBounds = true
        root.layer?.borderWidth = 1
        root.layer?.borderColor = palette.border.cgColor
        root.autoresizingMask = [.width, .height]

        let barHeight: CGFloat = 34
        let header = NSView(frame: NSRect(x: 0, y: h - barHeight, width: w, height: barHeight))
        header.wantsLayer = true
        header.layer?.backgroundColor = palette.bgDark.cgColor
        header.autoresizingMask = [.width, .minYMargin]

        let rule = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 1))
        rule.wantsLayer = true
        rule.layer?.backgroundColor = palette.border.cgColor
        rule.autoresizingMask = [.width, .maxYMargin]
        header.addSubview(rule)

        liveDot = makeLabel("●", color: palette.green, size: 11, bold: true)
        liveDot.toolTip = "Live-DOM auto-reload active"

        titleField = makeLabel("Claude Artifact", color: palette.fg, size: 12, bold: true)
        titleField.lineBreakMode = .byTruncatingMiddle
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        countField = makeLabel("", color: palette.dim, size: 11, bold: false)

        prevBtn = makeBarButton("◀", tip: "Previous artifact (⌥[)", action: #selector(onPrev))
        nextBtn = makeBarButton("▶", tip: "Next artifact (⌥])", action: #selector(onNext))
        let reloadBtn = makeBarButton("↻", tip: "Reload DOM (⌘R)", action: #selector(onReload))
        let editBtn = makeBarButton("Edit ⌥E", tip: "Open in window's Neovim (⌥E)", action: #selector(onEdit))
        let pickBtn = makeBarButton("Pick ⌥⇧V", tip: "Pick another artifact (⌥⇧V)", action: #selector(onPick))
        let openBtn = makeBarButton("Browser ⌘O", tip: "Open in default browser (⌘O)", action: #selector(onBrowser))
        let dockLeftBtn = makeBarButton("⇠", tip: "Move the float left (⌥, or ⌥←)", action: #selector(onPlaceLeft))
        let dockRightBtn = makeBarButton("⇢", tip: "Move the float right (⌥. or ⌥→)", action: #selector(onPlaceRight))
        let closeBtn = makeBarButton("✕", tip: "Close the viewer (⌘W)", action: #selector(onClose))

        let stack = NSStackView(views: [liveDot, titleField, countField, prevBtn, nextBtn, reloadBtn, editBtn, pickBtn, openBtn, dockLeftBtn, dockRightBtn, closeBtn])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: header.centerYAnchor)
        ])

        let wkConfig = WKWebViewConfiguration()
        wkConfig.preferences.setValue(true, forKey: "developerExtrasEnabled")
        // Safe only with the offline rules: a page may read the repo (relative CSS and
        // images), but nothing it reads can leave the machine (decision 31).
        wkConfig.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")

        let fallbackJS = """
        (function() {
          try {
            var root = document.documentElement;
            var body = document.body;
            var transp = function(el) {
              if (!el) return true;
              var bg = window.getComputedStyle(el).backgroundColor;
              return !bg || bg === 'transparent' || bg === 'rgba(0, 0, 0, 0)';
            };
            if (root && root.tagName && root.tagName.toLowerCase() === 'svg') {
              root.style.backgroundColor = '\(palette.bgCSS)';
            } else if (transp(root) && transp(body)) {
              var st = document.createElement('style');
              st.id = '__claude_cockpit_fallback';
              st.textContent = ':root { color-scheme: dark; background: \(palette.bgCSS); color: \(palette.fgCSS); font-family: -apple-system, BlinkMacSystemFont, system-ui, sans-serif; } a { color: \(palette.linkCSS); } body { margin: 20px; }';
              (document.head || root).insertBefore(st, (document.head || root).firstChild);
            }
          } catch (e) {}
        })();
        """
        let script = WKUserScript(source: fallbackJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        wkConfig.userContentController.addUserScript(script)

        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: w, height: h - barHeight), configuration: wkConfig)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")

        root.addSubview(webView)
        root.addSubview(header)
        window.contentView = root
        updateHeader()
    }

    private func makeLabel(_ text: String, color: NSColor, size: CGFloat, bold: Bool) -> NSTextField {
        let tf = NSTextField(labelWithString: text)
        tf.textColor = color
        tf.font = bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
        tf.backgroundColor = .clear
        tf.isBezeled = false
        tf.isEditable = false
        return tf
    }

    private func makeBarButton(_ title: String, tip: String, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .recessed
        b.isBordered = true
        b.controlSize = .small
        b.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        b.contentTintColor = palette.fg
        b.toolTip = tip
        b.setContentHuggingPriority(.required, for: .horizontal)
        return b
    }

    // MARK: Offline Rules (decision 31)

    // Block every load, then let file:, about:, data: and blob: back in. An allowlist
    // rather than "block http(s)", so ws:, ftp: and whatever comes next are covered too.
    // One rule per scheme: the url-filter regex has no `|`, and a list using it does not
    // compile (measured: the viewer then showed only its failure page).
    private static let offlineRules = """
    [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^file:"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^about:"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^blob:"},"action":{"type":"ignore-previous-rules"}}]
    """

    // Compiling is asynchronous, so loadArtifact waits on offlineReady. If the list does
    // not compile, no artifact is ever shown: the viewer fails closed.
    private func installOfflineRules() {
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "claude-webview-offline",
            encodedContentRuleList: Self.offlineRules
        ) { [weak self] list, error in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                guard let list = list else {
                    let why = error?.localizedDescription ?? "unknown error"
                    fputs("claude-webview: offline rules did not compile: \(why)\n", stderr)
                    self.webView.loadHTMLString(
                        "<p>claude-webview: the offline rules did not compile, so no artifact is shown.</p>",
                        baseURL: nil)
                    return
                }
                self.webView.configuration.userContentController.add(list)
                self.offlineReady = true
                if self.loadWhenOffline {
                    self.loadWhenOffline = false
                    self.loadArtifact(at: self.currentIndex, preserveScroll: false)
                }
            }
        }
    }

    // MARK: Artifact Loading & File Watching

    private var currentFile: String? {
        guard !files.isEmpty, currentIndex >= 0, currentIndex < files.count else { return nil }
        return files[currentIndex]
    }

    private func loadArtifact(at index: Int, preserveScroll: Bool) {
        guard !files.isEmpty else { return }
        let clamped = ((index % files.count) + files.count) % files.count
        currentIndex = clamped
        // Nothing loads before the offline rules are in place (installOfflineRules).
        guard offlineReady else {
            loadWhenOffline = true
            return
        }
        guard let path = currentFile else { return }

        let proceedLoad = { [weak self] (scroll: (Double, Double)?) in
            guard let self = self else { return }
            self.pendingReloadScroll = scroll
            self.isPageReady = false
            let fileURL = URL(fileURLWithPath: path)
            let accessRoot: URL
            if !self.repoPath.isEmpty && path.hasPrefix(self.repoPath + "/") {
                accessRoot = URL(fileURLWithPath: self.repoPath, isDirectory: true)
            } else {
                accessRoot = fileURL.deletingLastPathComponent()
            }
            self.webView.loadFileURL(fileURL, allowingReadAccessTo: accessRoot)
            self.watchFile(path)
            self.updateHeader()
        }

        if preserveScroll && isPageReady {
            webView.evaluateJavaScript("[window.scrollX || 0, window.scrollY || 0]") { res, _ in
                var sc: (Double, Double)?
                if let arr = res as? [NSNumber], arr.count == 2 {
                    sc = (arr[0].doubleValue, arr[1].doubleValue)
                }
                Task { @MainActor in proceedLoad(sc) }
            }
        } else {
            proceedLoad(nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let (sx, sy) = pendingReloadScroll {
            pendingReloadScroll = nil
            webView.evaluateJavaScript("window.scrollTo(\(sx), \(sy));", completionHandler: nil)
        }
        isPageReady = true
        updateHeader()
        pulseLiveDot()
        let cbs = pendingReadyCallbacks
        pendingReadyCallbacks.removeAll()
        for cb in cbs { cb() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isPageReady = true
        let cbs = pendingReadyCallbacks
        pendingReadyCallbacks.removeAll()
        for cb in cbs { cb() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isPageReady = true
        let cbs = pendingReadyCallbacks
        pendingReadyCallbacks.removeAll()
        for cb in cbs { cb() }
    }

    private func pulseLiveDot() {
        liveDot.textColor = palette.cyan
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self else { return }
            self.liveDot.textColor = self.palette.green
        }
    }

    private func updateHeader() {
        guard let path = currentFile else {
            titleField.stringValue = "No artifact loaded"
            countField.stringValue = ""
            prevBtn.isHidden = true
            nextBtn.isHidden = true
            return
        }
        let repoLabel = repoPath.isEmpty ? "" : (URL(fileURLWithPath: repoPath).lastPathComponent + ": ")
        let fileLabel: String
        if !repoPath.isEmpty && path.hasPrefix(repoPath + "/") {
            fileLabel = String(path.dropFirst(repoPath.count + 1))
        } else {
            fileLabel = URL(fileURLWithPath: path).lastPathComponent
        }
        let pageTitle = webView.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !pageTitle.isEmpty && pageTitle != fileLabel {
            titleField.stringValue = "\(repoLabel)\(fileLabel) — \(pageTitle)"
        } else {
            titleField.stringValue = "\(repoLabel)\(fileLabel)"
        }
        window.title = titleField.stringValue

        if files.count > 1 {
            countField.stringValue = "[\(currentIndex + 1)/\(files.count)]"
            prevBtn.isHidden = false
            nextBtn.isHidden = false
        } else {
            countField.stringValue = ""
            prevBtn.isHidden = true
            nextBtn.isHidden = true
        }
    }

    // Watch the parent directory so atomic save-by-rename (nvim, Write tool) never drops the kqueue fd.
    private func statSignature(_ path: String) -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return "" }
        let ino = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        let sz  = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        let mt  = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(ino):\(sz):\(mt)"
    }

    private func stopWatching() {
        reloadDebounce?.cancel()
        reloadDebounce = nil
        if let src = dirWatchSource {
            src.cancel()
            dirWatchSource = nil
        } else if dirWatchFD >= 0 {
            Darwin.close(dirWatchFD)
            dirWatchFD = -1
        }
    }

    private func watchFile(_ path: String) {
        stopWatching()
        watchedFilePath = path
        lastStatSig = statSignature(path)

        let dirPath = URL(fileURLWithPath: path).deletingLastPathComponent().path
        let fd = Darwin.open(dirPath, O_EVTONLY)
        guard fd >= 0 else { return }
        dirWatchFD = fd

        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .attrib, .extend],
            queue: .main
        )
        src.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.reloadDebounce?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self = self, !self.watchedFilePath.isEmpty else { return }
                let sig = self.statSignature(self.watchedFilePath)
                if !sig.isEmpty && sig != self.lastStatSig {
                    self.lastStatSig = sig
                    self.loadArtifact(at: self.currentIndex, preserveScroll: true)
                }
            }
            self.reloadDebounce = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
        }
        src.setCancelHandler { [weak self] in
            Darwin.close(fd)
            if self?.dirWatchFD == fd { self?.dirWatchFD = -1 }
        }
        dirWatchSource = src
        src.resume()
    }

    // MARK: Cockpit Actions & Keybindings

    private func runningTerminal() -> NSRunningApplication? {
        for bid in terminalBundles {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first {
                return app
            }
        }
        return nil
    }

    private func activateTerminal() {
        runningTerminal()?.activate(options: [])
    }

    // MARK: The float (decision 32)

    /// The terminal's frontmost on-screen window, in Cocoa coordinates. Window bounds
    /// need no Screen Recording grant (only titles do). Without a terminal window the
    /// anchor is the screen.
    private func terminalFrame() -> NSRect {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        guard let term = runningTerminal(),
              let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]] else {
            return screen
        }
        // Front to back, so the first match is the terminal window in front.
        for info in infos {
            guard (info[kCGWindowOwnerPID as String] as? Int32) == term.processIdentifier,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"],
                  w > 200, h > 200 else { continue }
            // CG counts y down from the top of the primary screen; Cocoa counts up.
            let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.maxY
            return NSRect(x: x, y: primaryHeight - y - h, width: w, height: h)
        }
        return screen
    }

    private func applyPlacement() {
        guard !config.hidden else { return }
        window.setFrame(placedFrame(place, in: terminalFrame()), display: true)
    }

    private func showFloat() {
        guard !config.hidden else { return }
        hiddenWithTerminal = false
        applyPlacement()
        window.makeKeyAndOrderFront(nil)
        if !config.noActivate {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Alt v from inside the float: close it like a popup and hand the keys back.
    private func hideFloat() {
        hiddenWithTerminal = false
        window.orderOut(nil)
        activateTerminal()
    }

    private func step(_ direction: Int) {
        place = place.stepped(direction)
        applyPlacement()
    }

    /// A floating-level window would sit over every app. It belongs to the terminal, so
    /// it leaves when another app comes to the front and returns with the terminal.
    private func installFollowTerminal() {
        guard !config.hidden else { return }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bid = app?.bundleIdentifier ?? ""
            let pid = app?.processIdentifier ?? 0
            MainActor.assumeIsolated {
                guard let self = self else { return }
                if pid == ProcessInfo.processInfo.processIdentifier { return }
                if self.terminalBundles.contains(bid) {
                    if self.hiddenWithTerminal {
                        self.hiddenWithTerminal = false
                        self.applyPlacement()
                        self.window.orderFront(nil)
                    }
                } else if self.window.isVisible {
                    self.hiddenWithTerminal = true
                    self.window.orderOut(nil)
                }
            }
        }
    }

    private func installIdleExit() {
        guard config.idleExit > 0 else { return }
        let limit = TimeInterval(config.idleExit)
        Timer.scheduledTimer(withTimeInterval: min(1, limit / 2), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                if Date().timeIntervalSince(self.lastCommand) > limit {
                    self.cleanupSocketAndWatch()
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func runHook(_ relScript: String, _ args: [String]) {
        guard let hooks = config.hooksDir, !hooks.isEmpty else { return }
        let scriptPath = hooks + "/" + relScript
        guard FileManager.default.isExecutableFile(atPath: scriptPath) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/bash")
        p.arguments = [scriptPath] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    @objc private func onPrev() { loadArtifact(at: currentIndex - 1, preserveScroll: false) }
    @objc private func onNext() { loadArtifact(at: currentIndex + 1, preserveScroll: false) }
    @objc private func onReload() { loadArtifact(at: currentIndex, preserveScroll: true) }

    @objc private func onEdit() {
        guard let path = currentFile else { return }
        var args: [String] = []
        if !originPane.isEmpty { args += ["--origin", originPane] }
        let repo = repoPath.isEmpty ? URL(fileURLWithPath: path).deletingLastPathComponent().path : repoPath
        args += [repo, path]
        runHook("editor/claude-editor-open.sh", args)
        // The editor opens in the right-hand pane, so a centred float steps left off it.
        if place == .centre { place = .left; applyPlacement() }
        activateTerminal()
    }

    @objc private func onPlaceLeft() { step(-1) }
    @objc private func onPlaceRight() { step(1) }
    @objc private func onClose() { window.close() }

    // Both open a tmux popup, which the terminal draws under the float: get out of its way.
    @objc private func onPick() {
        hideFloat()
        let args = originPane.isEmpty ? [] : [originPane]
        runHook("artifacts/claude-artifact-popup.sh", args)
    }

    @objc private func onDiff() {
        hideFloat()
        let args = originPane.isEmpty ? [] : [originPane]
        runHook("review/claude-diff-popup.sh", args)
    }

    @objc private func onBrowser() {
        guard let path = currentFile else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    private func installKeyMonitor() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            if self.handleKey(event) { return nil }
            return event
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let raw = event.charactersIgnoringModifiers ?? ""

        // Option (Alt) chords mirror tmux root-table bindings so muscle memory works inside Live-DOM.
        // Arrows carry .function and .numericPad, so they are matched by key code.
        if flags.intersection([.command, .option, .control, .shift]) == .option {
            if event.keyCode == 123 { step(-1); return true } // Left
            if event.keyCode == 124 { step(1); return true }  // Right
        }

        if flags == .option {
            switch raw {
            case "v":
                hideFloat()
                return true
            case "h":
                // Back to the terminal with the float left where it is, to read beside it.
                activateTerminal()
                return true
            case ",":
                step(-1)
                return true
            case ".":
                step(1)
                return true
            case "e":
                onEdit()
                return true
            case "d":
                onDiff()
                return true
            case "[":
                onPrev()
                return true
            case "]":
                onNext()
                return true
            case "x":
                window.close() // borderless: performClose would only beep
                return true
            default:
                break
            }
        }

        if flags == [.option, .shift] && raw.lowercased() == "v" {
            onPick()
            return true
        }

        if flags == .command {
            switch raw {
            case "r":
                onReload()
                return true
            case "o":
                onBrowser()
                return true
            case "w":
                window.close()
                return true
            case "=", "+":
                webView.pageZoom = min(3.0, webView.pageZoom + 0.1)
                return true
            case "-":
                webView.pageZoom = max(0.3, webView.pageZoom - 0.1)
                return true
            case "0":
                webView.pageZoom = 1.0
                return true
            default:
                break
            }
        }
        return false
    }

    // MARK: Unix Domain Socket RPC Server

    private func startSocketServer() {
        guard !config.listenSock.isEmpty else { return }
        guard var addr = makeUnixAddr(config.listenSock) else {
            fputs("claude-webview: socket path exceeds \(maxSunPathBytes) bytes\n", stderr)
            NSApp.terminate(nil)
            return
        }

        // Refuse to clobber a live server on the same socket.
        if FileManager.default.fileExists(atPath: config.listenSock) {
            let (rc, reply) = sendRPC(sockPath: config.listenSock, message: "PING", timeoutSec: 1)
            if rc == 0 && reply == "OK" {
                fputs("claude-webview: live server already listening on \(config.listenSock)\n", stderr)
                NSApp.terminate(nil)
                return
            }
            Darwin.unlink(config.listenSock)
        }

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            NSApp.terminate(nil)
            return
        }
        let bindRC = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindRC == 0, Darwin.listen(fd, 16) == 0 else {
            Darwin.close(fd)
            NSApp.terminate(nil)
            return
        }
        serverFD = fd
        let listenFD = fd

        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            while true {
                let cfd = Darwin.accept(listenFD, nil, nil)
                if cfd < 0 {
                    if errno == EINTR { continue }
                    break
                }
                guard let line = readLineFD(cfd) else {
                    Darwin.close(cfd)
                    continue
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else {
                        Darwin.close(cfd)
                        return
                    }
                    self.dispatchRPC(line: line, clientFD: cfd)
                }
            }
        }
    }

    private func rectArray(_ r: NSRect) -> [Double] {
        return [Double(r.minX), Double(r.minY), Double(r.width), Double(r.height)]
    }

    private func finishRPC(_ fd: Int32, _ reply: String) {
        writeAll(fd, reply + "\n")
        Darwin.close(fd)
    }

    private func whenReady(_ block: @escaping () -> Void) {
        if isPageReady {
            block()
        } else {
            pendingReadyCallbacks.append(block)
        }
    }

    private func dispatchRPC(line: String, clientFD: Int32) {
        let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        let cmd = parts.first ?? ""
        lastCommand = Date()

        switch cmd {
        case "PING":
            finishRPC(clientFD, "OK")

        case "STATE":
            let dict: [String: Any] = [
                "file": currentFile ?? "",
                "files": files,
                "index": currentIndex,
                "count": files.count,
                "origin": originPane,
                "repo": repoPath,
                "title": webView.title ?? "",
                "ready": isPageReady,
                "place": place.rawValue,
                "anchor": rectArray(terminalFrame()),
                "target": rectArray(placedFrame(place, in: terminalFrame()))
            ]
            if let data = try? JSONSerialization.data(withJSONObject: dict),
               let json = String(data: data, encoding: .utf8) {
                finishRPC(clientFD, json)
            } else {
                finishRPC(clientFD, "{}")
            }

        case "FOCUS":
            showFloat()
            finishRPC(clientFD, "OK")

        case "PLACE":
            // PLACE \t <left|centre|right>
            guard parts.count >= 2, let p = Placement(rawValue: parts[1]) else {
                finishRPC(clientFD, "ERR\tPLACE takes left, centre or right")
                return
            }
            place = p
            applyPlacement()
            finishRPC(clientFD, "OK")

        case "RELOAD":
            onReload()
            finishRPC(clientFD, "OK")

        case "NEXT":
            onNext()
            finishRPC(clientFD, "OK")

        case "PREV":
            onPrev()
            finishRPC(clientFD, "OK")

        case "OPEN":
            // OPEN \t <focus:0|1> \t <origin> \t <repo> \t <file1> [\t <file2>...]
            guard parts.count >= 5 else {
                finishRPC(clientFD, "ERR\tmissing arguments")
                return
            }
            let focus = parts[1] == "1"
            if !parts[2].isEmpty { originPane = parts[2] }
            if !parts[3].isEmpty { repoPath = parts[3] }
            let incoming = Array(parts[4...]).filter { !$0.isEmpty }
            guard !incoming.isEmpty else {
                finishRPC(clientFD, "ERR\tno files")
                return
            }
            files = incoming
            loadArtifact(at: 0, preserveScroll: false)
            if focus {
                showFloat()
            }
            finishRPC(clientFD, "OK")

        case "EVAL":
            // Runs any script it is sent, so only a viewer started with --allow-eval
            // (the test rig) accepts it (decision 31).
            guard config.allowEval else {
                finishRPC(clientFD, "ERR\tEVAL is disabled; start the viewer with --allow-eval")
                return
            }
            let js = parts.dropFirst().joined(separator: "\t")
            whenReady { [weak self] in
                guard let self = self else {
                    Darwin.close(clientFD)
                    return
                }
                self.webView.evaluateJavaScript(js) { result, error in
                    if let error = error {
                        self.finishRPC(clientFD, "ERR\t\(error.localizedDescription)")
                        return
                    }
                    if let result = result {
                        self.finishRPC(clientFD, "OK\t\(result)")
                    } else {
                        self.finishRPC(clientFD, "OK\t")
                    }
                }
            }

        case "CLOSE":
            finishRPC(clientFD, "OK")
            cleanupSocketAndWatch()
            NSApp.terminate(nil)

        default:
            finishRPC(clientFD, "ERR\tunknown command")
        }
    }
}

// MARK: - Entry Point

let argv = Array(CommandLine.arguments.dropFirst())
if argv.count >= 2 && argv[0] == "--ping" {
    let (rc, reply) = sendRPC(sockPath: argv[1], message: "PING", timeoutSec: 2)
    exit(rc == 0 && reply == "OK" ? 0 : 2)
}

if argv.count >= 3 && argv[0] == "--send" {
    let payload = argv.dropFirst(2).joined(separator: "\t")
    let (rc, reply) = sendRPC(sockPath: argv[1], message: payload, timeoutSec: 5)
    if rc == 0 {
        if !reply.isEmpty { print(reply) }
        exit(0)
    }
    exit(2)
}

var cfg = Config()
var i = 0
while i < argv.count {
    switch argv[i] {
    case "--listen":
        i += 1; if i < argv.count { cfg.listenSock = argv[i] }
    case "--theme":
        i += 1; if i < argv.count { cfg.themePath = argv[i] }
    case "--hooks":
        i += 1; if i < argv.count { cfg.hooksDir = argv[i] }
    case "--origin":
        i += 1; if i < argv.count { cfg.originPane = argv[i] }
    case "--repo":
        i += 1; if i < argv.count { cfg.repoPath = argv[i] }
    case "--no-activate":
        cfg.noActivate = true
    case "--hidden":
        cfg.hidden = true
        cfg.noActivate = true
    case "--allow-eval":
        cfg.allowEval = true
    case "--idle-exit":
        i += 1; if i < argv.count { cfg.idleExit = Int(argv[i]) ?? 0 }
    case "--":
        i += 1
        while i < argv.count { cfg.files.append(argv[i]); i += 1 }
    default:
        cfg.files.append(argv[i])
    }
    i += 1
}

guard !cfg.listenSock.isEmpty else {
    fputs("usage: claude-webview --listen <sock> [options] [file...] | --ping <sock> | --send <sock> <cmd>\n", stderr)
    exit(2)
}
guard makeUnixAddr(cfg.listenSock) != nil else {
    fputs("claude-webview: socket path exceeds \(maxSunPathBytes) bytes: \(cfg.listenSock)\n", stderr)
    exit(2)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(cfg.hidden ? .accessory : .regular)
    let delegate = ViewerApp(config: cfg)
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
