import AppKit
import CoreGraphics

// The windowed app: status + live log, a settings window, a Dock badge while recording.

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var text: NSTextView!
    private var status: NSTextField!
    private var settings: SettingsController?
    private var timer: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        buildWindow()

        guiLog = { [weak self] line in
            DispatchQueue.main.async {
                guard let tv = self?.text else { return }
                tv.textStorage?.append(NSAttributedString(string: line + "\n", attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: NSColor.labelColor,
                ]))
                tv.scrollToEndOfDocument(nil)
            }
        }

        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            status.stringValue = L("Screen Recording permission needed", "需要螢幕錄製權限")
            log(L("LoLClip needs the Screen & System Audio Recording permission.",
                  "LoLClip 需要「螢幕與系統錄音」權限。"))
            log(L("System Settings → Privacy & Security → Screen & System Audio Recording → turn on LoLClip, then quit and reopen LoLClip.",
                  "系統設定 → 隱私權與安全性 → 螢幕與系統錄音 → 打開 LoLClip，然後結束並重新開啟 LoLClip。"))
            return
        }

        guard acquireSingleInstanceLock() else {
            status.stringValue = L("Another LoLClip is already running", "已經有另一個 LoLClip 在執行")
            log(L("Another LoLClip (or the lolclip command) is already running. Quit it, then reopen this app.",
                  "已經有另一個 LoLClip（或 lolclip 指令）在執行。請先結束它，再重新開啟這個 App。"))
            return
        }

        let engine = Engine.shared
        Hotkey.shared.onPress = { engine.manualMark() }
        if !engine.config.hotkey.isEmpty, !Hotkey.shared.register(engine.config.hotkey) {
            log("could not register hotkey \"\(engine.config.hotkey)\"")
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.status.stringValue = engine.status
            NSApp.dockTile.badgeLabel = engine.isRecording ? "REC" : nil
        }
        Task { await engine.run() }
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L("Settings…", "設定…"), action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("Quit LoLClip", "結束 LoLClip"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        // Standard Edit menu so copy/paste work in the settings fields and the log.
        let editItem = NSMenuItem()
        let edit = NSMenu(title: L("Edit", "編輯"))
        edit.addItem(withTitle: L("Cut", "剪下"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("Copy", "拷貝"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("Paste", "貼上"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("Select All", "全選"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    private func buildWindow() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 360),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.title = "LoLClip"
        w.isReleasedWhenClosed = false
        w.center()

        status = NSTextField(labelWithString: L("Starting…", "啟動中…"))
        status.font = .systemFont(ofSize: 15, weight: .semibold)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 540, height: 240))
        tv.isEditable = false
        tv.autoresizingMask = [.width]
        tv.textContainerInset = NSSize(width: 8, height: 8)
        scroll.documentView = tv
        text = tv

        let open = NSButton(title: L("Open Clips Folder", "打開片段資料夾"), target: self, action: #selector(openClips))
        let prefs = NSButton(title: L("Settings…", "設定…"), target: self, action: #selector(openSettings))
        let quit = NSButton(title: L("Quit", "結束"), target: NSApp, action: #selector(NSApplication.terminate(_:)))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [open, prefs, spacer, quit])

        let stack = NSStackView(views: [status, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
        ])
        w.contentView = content
        w.setContentSize(NSSize(width: 580, height: 360))
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openClips() {
        let url = Engine.shared.config.outURL
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    @objc private func openSettings() {
        if settings == nil { settings = SettingsController() }
        settings?.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard Engine.shared.isRecording else { return .terminateNow }
        Task {
            await Engine.shared.shutdown()
            DispatchQueue.main.async { NSApp.reply(toApplicationShouldTerminate: true) }
        }
        return .terminateLater
    }
}

// MARK: - Settings window

final class SettingsController: NSObject {
    private let window: NSWindow
    private let quality = NSPopUpButton()
    private let fps = NSPopUpButton()
    private let capture = NSPopUpButton()
    private let pre = NSTextField()
    private let post = NSTextField()
    private let hotkey = NSTextField()
    private let manualPre = NSTextField()
    private let keepFull = NSButton(checkboxWithTitle: L("Also keep the full match recording", "同時保留整場錄影"), target: nil, action: nil)
    private let folder = NSTextField(labelWithString: "")
    private let note = NSTextField(labelWithString: "")
    private var eventBoxes: [(kind: String, box: NSButton)] = []
    private var outDir = ""

    private let heights = [720, 1080, 1440, 0]
    private let rates = [30, 60]

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 420),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = L("LoLClip Settings", "LoLClip 設定")
        window.isReleasedWhenClosed = false

        quality.addItems(withTitles: ["720p", "1080p", "1440p", L("Native resolution", "原生解析度")])
        fps.addItems(withTitles: rates.map { "\($0) fps" })
        capture.addItems(withTitles: [
            L("League only (video and audio)", "只錄 League（畫面與聲音）"),
            L("Whole screen and all system audio", "整個螢幕與所有系統聲音"),
        ])
        for f in [pre, post, manualPre] { f.widthAnchor.constraint(equalToConstant: 56).isActive = true; f.alignment = .right }
        hotkey.widthAnchor.constraint(equalToConstant: 130).isActive = true
        hotkey.placeholderString = "ctrl+opt+c"

        let titles: [String: String] = [
            "kill": L("Kills", "擊殺"), "death": L("Deaths", "死亡"), "assist": L("Assists", "助攻"),
            "multikill": L("Multikills", "連殺"),
            "objective": L("Dragon / Baron / Herald", "小龍／巴龍／預示者"),
            "structure": L("Turrets / Inhibitors", "防禦塔／水晶兵營"),
        ]
        eventBoxes = allEventKinds.map { ($0, NSButton(checkboxWithTitle: titles[$0] ?? $0, target: nil, action: nil)) }
        let eventRows = stride(from: 0, to: eventBoxes.count, by: 3).map { i in
            NSStackView(views: eventBoxes[i..<min(i + 3, eventBoxes.count)].map { $0.box })
        }
        let events = NSStackView(views: eventRows)
        events.orientation = .vertical
        events.alignment = .leading
        events.spacing = 6

        func label(_ s: String) -> NSTextField {
            let l = NSTextField(labelWithString: s)
            l.alignment = .right
            return l
        }
        func row(_ views: NSView...) -> NSStackView { NSStackView(views: views) }

        folder.lineBreakMode = .byTruncatingMiddle
        folder.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
        let choose = NSButton(title: L("Choose…", "選擇…"), target: self, action: #selector(chooseFolder))
        let save = NSButton(title: L("Save", "儲存"), target: self, action: #selector(saveSettings))
        save.keyEquivalent = "\r"
        note.textColor = .secondaryLabelColor

        let grid = NSGridView(views: [
            [label(L("Quality", "畫質")), row(quality, fps)],
            [label(L("Capture", "錄製範圍")), capture],
            [label(L("Clip length", "片段長度")),
             row(pre, NSTextField(labelWithString: L("s before,", "秒前，")), post, NSTextField(labelWithString: L("s after an event", "秒後")))],
            [label(L("Events", "事件")), events],
            [label(L("Manual clip", "手動存片段")),
             row(hotkey, NSTextField(labelWithString: L("saves the last", "存下最後")), manualPre, NSTextField(labelWithString: L("s", "秒")))],
            [label(L("Clips folder", "片段資料夾")), row(folder, choose)],
            [NSView(), keepFull],
            [NSView(), row(save, note)],
        ])
        grid.rowSpacing = 14
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.row(at: 3).rowAlignment = .none
        grid.row(at: 3).yPlacement = .top
        grid.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
    }

    func show() {
        load(Engine.shared.config)
        note.stringValue = ""
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func num(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }

    private func load(_ c: Config) {
        quality.selectItem(at: heights.firstIndex(of: c.height) ?? 1)
        fps.selectItem(at: rates.firstIndex(of: c.fps) ?? 1)
        capture.selectItem(at: c.wholeScreen ? 1 : 0)
        pre.stringValue = num(c.pre)
        post.stringValue = num(c.post)
        hotkey.stringValue = c.hotkey
        manualPre.stringValue = num(c.manualPre)
        keepFull.state = c.keepFull ? .on : .off
        for (kind, box) in eventBoxes { box.state = c.events.contains(kind) ? .on : .off }
        outDir = c.outDir
        folder.stringValue = tilde(c.outURL.path)
    }

    @objc private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.directoryURL = URL(fileURLWithPath: (outDir as NSString).expandingTildeInPath)
        guard p.runModal() == .OK, let url = p.url else { return }
        outDir = tilde(url.path)
        folder.stringValue = outDir
    }

    @objc private func saveSettings() {
        var c = Engine.shared.config
        let spec = hotkey.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        if !spec.isEmpty, parseHotkey(spec) == nil {
            note.stringValue = L("Hotkey not understood — try ctrl+opt+c or f9", "看不懂這個快捷鍵，請用 ctrl+opt+c 或 f9 這種寫法")
            return
        }
        c.height = heights[max(0, quality.indexOfSelectedItem)]
        c.fps = rates[max(0, fps.indexOfSelectedItem)]
        c.wholeScreen = capture.indexOfSelectedItem == 1
        c.pre = min(120, max(1, Double(pre.stringValue) ?? c.pre))
        c.post = min(120, max(1, Double(post.stringValue) ?? c.post))
        c.manualPre = min(300, max(5, Double(manualPre.stringValue) ?? c.manualPre))
        c.hotkey = spec
        c.keepFull = keepFull.state == .on
        c.events = eventBoxes.filter { $0.box.state == .on }.map { $0.kind }
        c.outDir = outDir
        Engine.shared.config = c
        c.save()
        load(c)
        if spec.isEmpty {
            Hotkey.shared.register("")
            note.stringValue = L("Saved — applies from the next game", "已儲存，下一場開始生效")
        } else if Hotkey.shared.register(spec) {
            note.stringValue = L("Saved — applies from the next game", "已儲存，下一場開始生效")
        } else {
            note.stringValue = L("Saved, but that hotkey is taken by another app", "已儲存，但這個快捷鍵被其他程式佔用")
        }
    }
}
