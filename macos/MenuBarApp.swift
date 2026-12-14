import Cocoa
import WebKit

// `projectDir` is defined in the generated Config.swift (see macos/build.sh).

let serverBase = URL(string: "http://127.0.0.1:8765")!
let ollamaBase = URL(string: "http://localhost:11434")!

enum TutorState { case down, starting, up }

final class AppDelegate: NSObject, NSApplicationDelegate, WKUIDelegate {
    private var statusItem: NSStatusItem!
    private var tutorWindow: NSWindow?
    private var serverProcess: Process?
    private var state: TutorState = .down
    private var chatModel = "gemma4:e4b"
    private var pollTimer: Timer?
    private var warmingUp = false
    private var autoStartDone = false
    private var lastOllamaAttempt = Date.distantPast

    private var statusLine: NSMenuItem!
    private var modelsLine: NSMenuItem!
    private var startStopItem: NSMenuItem!
    private var warmItem: NSMenuItem!
    private var keepAliveItem: NSMenuItem!
    private var keepAliveTimer: Timer?
    private var keepAliveSession = true

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let menu = NSMenu()
        statusLine = NSMenuItem(title: "Comprobando…", action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        modelsLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        modelsLine.isEnabled = false
        menu.addItem(modelsLine)
        menu.addItem(.separator())

        let openItem = NSMenuItem(title: "Abrir tutor", action: #selector(openTutor), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)

        startStopItem = NSMenuItem(title: "Detener servidor", action: #selector(toggleServer), keyEquivalent: "")
        startStopItem.target = self
        menu.addItem(startStopItem)

        warmItem = NSMenuItem(title: "Recalentar modelos", action: #selector(warmUpModels), keyEquivalent: "")
        warmItem.target = self
        menu.addItem(warmItem)

        keepAliveItem = NSMenuItem(title: "Mantener modelos calientes", action: #selector(toggleKeepAlive), keyEquivalent: "")
        keepAliveItem.target = self
        keepAliveItem.state = .on
        menu.addItem(keepAliveItem)

        let logsItem = NSMenuItem(title: "Ver log", action: #selector(openLog), keyEquivalent: "")
        logsItem.target = self
        menu.addItem(logsItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Salir", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        refreshIcon()
        refreshMenu()

        pollTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(pollTimer!, forMode: .common)
        poll()
        updateKeepAliveTimer()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Only kill the server if *we* started it; leave external ones alone.
        if let p = serverProcess {
            serverProcess = nil
            p.terminationHandler = nil
            p.terminate()
        }
    }

    // MARK: - Polling

    private func poll() {
        var req = URLRequest(url: serverBase.appendingPathComponent("api/health"))
        req.timeoutInterval = 2
        URLSession.shared.dataTask(with: req) { [weak self] _, resp, _ in
            let ok = (resp as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async {
                guard let self = self else { return }
                if ok {
                    if self.state != .up {
                        self.state = .up
                        self.refreshIcon()
                        self.refreshMenu()
                        self.fetchConfig()
                    }
                } else {
                    if self.state != .down {
                        self.state = .down
                        self.refreshIcon()
                        self.refreshMenu()
                    }
                    self.autoStartServerIfNeeded()
                    self.ensureOllama()
                }
            }
        }.resume()
        pollModels()
    }

    private func pollModels() {
        URLSession.shared.dataTask(with: ollamaBase.appendingPathComponent("api/ps")) { [weak self] data, _, _ in
            var line = "Ollama: sin conexión"
            if let data = data,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let models = obj["models"] as? [[String: Any]] {
                if models.isEmpty {
                    line = "Modelos en disco (fríos)"
                } else {
                    let names = models.compactMap { $0["name"] as? String }
                    line = "En RAM: " + names.joined(separator: ", ")
                }
            }
            DispatchQueue.main.async { self?.modelsLine.title = line }
        }.resume()
    }

    private func fetchConfig() {
        URLSession.shared.dataTask(with: serverBase.appendingPathComponent("api/config")) { [weak self] data, _, _ in
            guard let self = self, let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let cm = obj["chat_model"] as? String else { return }
            DispatchQueue.main.async { self.chatModel = cm }
        }.resume()
    }

    private func autoStartServerIfNeeded() {
        guard !autoStartDone, serverProcess == nil else { return }
        autoStartDone = true
        startServer()
    }

    private func ensureOllama() {
        // Try to launch the Ollama app at most once per minute.
        guard Date().timeIntervalSince(lastOllamaAttempt) > 60 else { return }
        lastOllamaAttempt = Date()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", "Ollama"]
        try? p.run()
    }

    // MARK: - Server management

    @objc private func toggleServer() {
        if serverProcess != nil || state == .up {
            stopServer()
        } else {
            startServer()
        }
    }

    private func startServer() {
        state = .starting
        refreshIcon()
        refreshMenu()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = ["-c", "cd '\(projectDir)' && exec python3 server.py >> /tmp/speakeasy.log 2>&1"]
        do {
            try p.run()
            serverProcess = p
            p.terminationHandler = { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if self.serverProcess === p { self.serverProcess = nil }
                    if self.state != .up {
                        self.state = .down
                        self.refreshIcon()
                        self.refreshMenu()
                    }
                }
            }
        } catch {
            state = .down
            refreshIcon()
            refreshMenu()
        }
    }

    private func stopServer() {
        if let p = serverProcess {
            serverProcess = nil
            p.terminationHandler = nil
            p.terminate()
            state = .down
        } else {
            // Server was started outside the app: ask the OS to stop it.
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            p.arguments = ["-f", "python3 server.py"]
            try? p.run()
            state = .down
        }
        refreshIcon()
        refreshMenu()
    }

    // MARK: - Menu actions

    @objc private func openTutor() {
        if tutorWindow == nil {
            let wv = WKWebView(frame: .zero)
            wv.uiDelegate = self
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 680),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false)
            win.title = "SpeakEasy"
            win.contentView = wv
            win.center()
            win.isReleasedWhenClosed = false
            tutorWindow = win
        }
        let win = tutorWindow!
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let wv = win.contentView as? WKWebView, wv.url == nil {
            wv.load(serverBase)
        }
    }

    @objc private func warmUpModels() {
        guard !warmingUp else { return }
        warmingUp = true
        refreshMenu()
        // 1) Load the chat/STT model with a minimal completion.
        let body: [String: Any] = [
            "model": chatModel,
            "messages": [["role": "user", "content": "hi"]],
            "think": false,
            "max_tokens": 1,
            "stream": false,
        ]
        var req = URLRequest(url: ollamaBase.appendingPathComponent("v1/chat/completions"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { [weak self] _, _, _ in
            // 2) Load the TTS model with a tiny synthesis through the proxy.
            var req2 = URLRequest(url: serverBase.appendingPathComponent("api/speak"))
            req2.httpMethod = "POST"
            req2.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req2.httpBody = try? JSONSerialization.data(withJSONObject: ["text": "ok"])
            URLSession.shared.dataTask(with: req2) { _, _, _ in
                DispatchQueue.main.async {
                    self?.warmingUp = false
                    self?.refreshMenu()
                }
            }.resume()
        }.resume()
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/tmp/speakeasy.log"))
    }

    // MARK: - Session keep-alive

    /// While a session is active, ping Ollama with a 1-token completion every
    /// 4 minutes so the models stay loaded in RAM between your pauses.
    @objc private func toggleKeepAlive() {
        keepAliveSession.toggle()
        keepAliveItem.state = keepAliveSession ? .on : .off
        updateKeepAliveTimer()
    }

    private func updateKeepAliveTimer() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        guard keepAliveSession else { return }
        let t = Timer.scheduledTimer(withTimeInterval: 240, repeats: true) { [weak self] _ in
            self?.pingKeepAlive()
        }
        RunLoop.main.add(t, forMode: .common)
        keepAliveTimer = t
    }

    private func pingKeepAlive() {
        guard state == .up else { return }
        let body: [String: Any] = [
            "model": chatModel,
            "messages": [["role": "user", "content": "."]],
            "think": false,
            "max_tokens": 1,
            "stream": false,
        ]
        var req = URLRequest(url: ollamaBase.appendingPathComponent("v1/chat/completions"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req).resume()   // fire and forget
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Microphone permission for the WKWebView window

    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }

    // MARK: - UI refresh

    private func refreshIcon() {
        let color: NSColor
        switch state {
        case .up:       color = NSColor(srgbRed: 0.30, green: 0.85, blue: 0.55, alpha: 1) // green: session active
        case .starting: color = .white                                                        // white: getting ready
        case .down:     color = NSColor(srgbRed: 0.72, green: 0.74, blue: 0.80, alpha: 1) // light gray: off
        }
        statusItem.button?.image = StatusIcon.image()
        statusItem.button?.contentTintColor = color
    }

    private func refreshMenu() {
        switch state {
        case .up:       statusLine.title = "Tutor: listo"
        case .starting: statusLine.title = "Arrancando servidor…"
        case .down:     statusLine.title = "Servidor caído"
        }
        let running = serverProcess != nil || state == .up
        startStopItem.title = running ? "Detener servidor" : "Iniciar servidor"
        warmItem.title = warmingUp ? "Recalentando…" : "Recalentar modelos"
        warmItem.isEnabled = !warmingUp && state == .up
    }
}

/// Menu bar icon: a *solid* speech bubble with the microphone knocked out.
/// Solid shapes read far better than outlines at 18 px. Template image, so
/// macOS tints it with `contentTintColor` (status color) in any appearance.
enum StatusIcon {
    static func image() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            // solid bubble + tail
            let bubble = NSBezierPath(roundedRect: NSRect(x: 1, y: 3.8, width: 16, height: 12),
                                      xRadius: 3.9, yRadius: 3.9)
            bubble.fill()
            let tail = NSBezierPath()
            tail.move(to: NSPoint(x: 5.0, y: 4.3))
            tail.line(to: NSPoint(x: 3.4, y: 0.7))
            tail.line(to: NSPoint(x: 8.6, y: 3.9))
            tail.close()
            tail.fill()
            // knock the microphone out of the bubble
            if let ctx = NSGraphicsContext.current { ctx.compositingOperation = .destinationOut }
            let cap = NSBezierPath(roundedRect: NSRect(x: 7.4, y: 9.3, width: 3.2, height: 4.8),
                                   xRadius: 1.6, yRadius: 1.6)
            cap.fill()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: 9, y: 11.7), radius: 4.4,
                          startAngle: 180, endAngle: 360, clockwise: false)
            arc.lineWidth = 0.85
            arc.lineCapStyle = .round
            NSColor.black.setStroke()
            arc.stroke()
            NSBezierPath(rect: NSRect(x: 8.68, y: 6.7, width: 0.64, height: 3.0)).fill()
            NSBezierPath(roundedRect: NSRect(x: 6.3, y: 5.7, width: 5.4, height: 1.0),
                         xRadius: 0.5, yRadius: 0.5).fill()
            if let ctx = NSGraphicsContext.current { ctx.compositingOperation = .sourceOver }
            return true
        }
        img.isTemplate = true
        return img
    }
}