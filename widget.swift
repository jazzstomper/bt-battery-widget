import Cocoa
import GameController

// Bluetooth battery — floating desktop widget（Mac純正バッテリーウィジェットの見た目を忠実に再現）
// 角は連続曲線(continuous/squircle)・余白はApple寄り。右端ドラッグで幅を伸縮。
// 行＝[白黒SFシンボル] [機器名] [％] [バッテリー図]・区切り線・角丸ガラス背景。
// 右クリック：機器の表示/非表示・幅・文字サイズ・透明度（全部 config.json に保存）。

struct Device { let key: String; let name: String; let symbol: String; let pct: Int; let charging: Bool }
struct Config: Codable { var hidden: [String] = []; var width: Double = 290; var fontScale: Double = 1.0; var alpha: Double = 0.92 }

final class WidgetView: NSView {
    weak var owner: AppDelegate?
    var resizing = false
    var startMouseX: CGFloat = 0, startWidth: CGFloat = 0, startLeftX: CGFloat = 0
    let edge: CGFloat = 10      // 右端のドラッグ反応域（少し広めにして掴みやすく）

    override func hitTest(_ point: NSPoint) -> NSView? { return self }

    // カーソル変化は NSTrackingArea(.activeAlways) で。常駐アクセサリ窓は key にならず
    // addCursorRect が効かないため、ホバー位置でカーソルを直接セットする。
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self, userInfo: nil))
    }

    private func inEdge(_ event: NSEvent) -> Bool {
        convert(event.locationInWindow, from: nil).x >= bounds.width - edge
    }

    override func mouseMoved(with event: NSEvent) {
        if resizing { return }
        (inEdge(event) ? NSCursor.resizeLeftRight : NSCursor.arrow).set()
    }
    override func mouseExited(with event: NSEvent) {
        if !resizing { NSCursor.arrow.set() }
    }
    override func mouseDown(with event: NSEvent) {
        if inEdge(event) {
            resizing = true
            NSCursor.resizeLeftRight.set()
            startMouseX = NSEvent.mouseLocation.x
            startWidth = window?.frame.width ?? 0
            startLeftX = window?.frame.minX ?? 0
        } else {
            window?.performDrag(with: event)
        }
    }
    override func mouseDragged(with event: NSEvent) {
        guard resizing else { return }
        NSCursor.resizeLeftRight.set()
        owner?.setWidthByDrag(startWidth + (NSEvent.mouseLocation.x - startMouseX), leftX: startLeftX)
    }
    override func mouseUp(with event: NSEvent) {
        if resizing { resizing = false; owner?.saveConfig(); NSCursor.arrow.set() }
    }
    override func rightMouseDown(with event: NSEvent) { owner?.showMenu(event, in: self) }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var root: WidgetView!
    var rows: NSView!
    var timer: Timer?
    var cfg = Config()
    var detected: [Device] = []

    var W: CGFloat { CGFloat(cfg.width) }
    var s: CGFloat { CGFloat(cfg.fontScale) }
    var rowH: CGFloat { max(30, (38 * s).rounded()) }   // 行ピッチ＝純正並みに離す
    let divH: CGFloat = 1
    // 上下インセットは純正の作法に倣い、文字サイズに比例させる（左右16とバランス）。
    var padY: CGFloat { (16 * s).rounded() }
    let padX: CGFloat = 16
    let corner: CGFloat = 22    // 純正大ウィジェットに近い半径

    let cfgURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("BTBatteryWidget", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("config.json")
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        loadConfig()
        root = WidgetView(frame: NSRect(x: 0, y: 0, width: W, height: rowH + padY * 2))
        root.owner = self
        root.wantsLayer = true
        root.layer?.cornerRadius = corner
        root.layer?.cornerCurve = .continuous     // ← Appleと同じ連続曲線（squircle）の角
        root.layer?.masksToBounds = true

        let blur = NSVisualEffectView(frame: root.bounds)
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.autoresizingMask = [.width, .height]
        root.addSubview(blur)

        rows = NSView(frame: root.bounds)
        rows.autoresizingMask = [.width, .height]
        root.addSubview(rows)

        window = NSWindow(contentRect: root.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.alphaValue = CGFloat(cfg.alpha)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        window.contentView = root
        if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            window.setFrameOrigin(NSPoint(x: vf.maxX - W - 24, y: vf.maxY - root.frame.height - 24))
        }
        window.makeKeyAndOrderFront(nil)

        GCController.startWirelessControllerDiscovery(completionHandler: {})
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .GCControllerDidConnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .GCControllerDidDisconnect, object: nil)

        update()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.update() }
    }

    // ── 取得 ─────────────────────────────────────────────
    func update() {
        var devs: [Device] = []
        for c in GCController.controllers() {
            if let b = c.battery {
                let pct = Int((b.batteryLevel * 100).rounded())
                let charging = (b.batteryState == .charging || b.batteryState == .full)
                devs.append(Device(key: "dualsense", name: "DualSense", symbol: "gamecontroller.fill", pct: pct, charging: charging))
            }
        }
        for (raw, pct) in readIORegBatteries() {
            let (name, sym, key) = classify(raw)
            if devs.contains(where: { $0.key == key }) { continue }
            devs.append(Device(key: key, name: name, symbol: sym, pct: pct, charging: false))
        }
        detected = devs
        resizeForContent()
    }

    func readIORegBatteries() -> [(String, Int)] {
        let task = Process()
        task.launchPath = "/usr/sbin/ioreg"
        task.arguments = ["-r", "-l", "-k", "BatteryPercent"]
        let pipe = Pipe(); task.standardOutput = pipe; task.standardError = Pipe()
        do { try task.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile(); task.waitUntilExit()
        guard let out = String(data: data, encoding: .utf8) else { return [] }
        var result: [(String, Int)] = []
        var header: String? = nil, product: String? = nil, pct: Int? = nil
        func flush() {
            if let p = pct { result.append(((product ?? header ?? "Bluetooth").trimmingCharacters(in: .whitespaces), p)) }
            header = nil; product = nil; pct = nil
        }
        for line in out.components(separatedBy: "\n") {
            if let r = line.range(of: "+-o ") {
                flush()
                var nm = String(line[r.upperBound...])
                if let at = nm.firstIndex(of: "@") { nm = String(nm[..<at]) }
                else if let lt = nm.firstIndex(of: "<") { nm = String(nm[..<lt]) }
                header = nm.trimmingCharacters(in: .whitespaces)
            }
            let l = line.lowercased()
            if l.contains("\"product\"") && !l.contains("productid") {
                if let q = line.range(of: "= ") { product = line[q.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " \"\t")) }
            }
            if l.contains("\"batterypercent\"") {
                if let q = line.range(of: "= ") { pct = Int(line[q.upperBound...].trimmingCharacters(in: .whitespaces)) }
            }
        }
        flush()
        return result
    }

    func classify(_ raw: String) -> (String, String, String) {
        let l = raw.lowercased()
        if l.contains("dualsense") || l.contains("dualshock") || l.contains("wireless controller") { return ("DualSense", "gamecontroller.fill", "dualsense") }
        if l.contains("trackpad") { return (raw, "rectangle.and.hand.point.up.left.fill", l) }
        if l.contains("trackball") || l.contains("tb800") || l.contains("mouse") || l.contains("deft") { return (raw, "computermouse.fill", l) }
        if l.contains("keyboard") { return (raw, "keyboard.fill", l) }
        if l.contains("airpod") { return (raw, "airpodspro", l) }
        if l.contains("headphone") || l.contains("wh-") || l.contains("buds") { return (raw, "headphones", l) }
        return (raw, "dot.radiowaves.left.and.right", l)
    }

    func batterySymbol(_ pct: Int, _ charging: Bool) -> String {
        if charging { return "battery.100.bolt" }
        switch pct {
        case 0..<13: return "battery.0"; case 13..<38: return "battery.25"
        case 38..<63: return "battery.50"; case 63..<88: return "battery.75"; default: return "battery.100"
        }
    }

    // ── レイアウト：高さ調整（機器数/サイズ変更）と 行描画 を分離 ──
    func resizeForContent() {
        let shown = detected.filter { !cfg.hidden.contains($0.key) }
        let n = max(shown.count, 1)
        let h = padY * 2 + CGFloat(n) * rowH + CGFloat(max(n - 1, 0)) * divH
        let topRight = NSPoint(x: window.frame.maxX, y: window.frame.maxY)   // 右上角を固定
        window.setContentSize(NSSize(width: W, height: h))
        var f = window.frame
        f.origin.x = topRight.x - f.width
        f.origin.y = topRight.y - f.height
        window.setFrame(f, display: true)
        layoutRows()
        window.invalidateCursorRects(for: root)
    }

    func layoutRows() {
        let shown = detected.filter { !cfg.hidden.contains($0.key) }
        rows.subviews.forEach { $0.removeFromSuperview() }
        if shown.isEmpty {
            addRow(at: 0, icon: "gamecontroller", name: "未接続", pct: nil, charging: false, dim: true)
        } else {
            for (i, d) in shown.enumerated() {
                addRow(at: i, icon: d.symbol, name: d.name, pct: d.pct, charging: d.charging, dim: false)
            }
        }
    }

    func addRow(at i: Int, icon: String, name: String, pct: Int?, charging: Bool, dim: Bool) {
        let h = rows.frame.height
        let fs = 12.5 * s, iconPt = 15 * s, battPt = 13 * s
        let topY = h - padY - CGFloat(i) * (rowH + divH)
        let y = topY - rowH

        let iconW = iconPt + 8
        let nameX = padX + iconW + 9
        let battW = battPt + 13
        let battX = W - padX - battW
        let pctW = fs * 3.6
        let pctX = battX - pctW - 5
        let nameW = max(40, pctX - nameX - 6)

        if i > 0 {
            let div = NSBox(frame: NSRect(x: nameX, y: topY + divH / 2 - 0.5, width: W - nameX - padX, height: 1))
            div.boxType = .separator
            rows.addSubview(div)
        }
        if let iv = symbolView(icon, size: iconPt, color: dim ? .tertiaryLabelColor : .labelColor) {
            let ih = iconPt + 4
            iv.frame = NSRect(x: padX, y: y + (rowH - ih) / 2, width: iconW, height: ih)
            rows.addSubview(iv)
        }
        let nameL = NSTextField(labelWithString: name)
        nameL.font = .systemFont(ofSize: fs)
        nameL.textColor = dim ? .secondaryLabelColor : .labelColor
        nameL.lineBreakMode = .byTruncatingTail
        (nameL.cell as? NSTextFieldCell)?.usesSingleLineMode = true
        nameL.frame = NSRect(x: nameX, y: y + (rowH - fs - 6) / 2, width: nameW, height: fs + 6)
        rows.addSubview(nameL)
        if let p = pct {
            let pctL = NSTextField(labelWithString: "\(p)%")
            pctL.font = .systemFont(ofSize: fs)
            pctL.textColor = .secondaryLabelColor
            pctL.alignment = .right
            pctL.frame = NSRect(x: pctX, y: y + (rowH - fs - 6) / 2, width: pctW, height: fs + 6)
            rows.addSubview(pctL)
            if let bv = symbolView(batterySymbol(p, charging), size: battPt, color: .labelColor) {
                let bh = battPt + 2
                bv.frame = NSRect(x: battX, y: y + (rowH - bh) / 2, width: battW, height: bh)
                rows.addSubview(bv)
            }
        }
    }

    func symbolView(_ name: String, size: CGFloat, color: NSColor) -> NSImageView? {
        let scfg = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil),
              let img = base.withSymbolConfiguration(scfg) else { return nil }
        img.isTemplate = true
        let iv = NSImageView(image: img)
        iv.contentTintColor = color
        iv.imageScaling = .scaleProportionallyDown
        return iv
    }

    // ── 右端ドラッグで幅変更（左端固定で右へ伸びる）──
    func setWidthByDrag(_ w: CGFloat, leftX: CGFloat) {
        let nw = min(max(w, 180), 520)
        cfg.width = Double(nw)
        var f = window.frame
        f.origin.x = leftX
        f.size.width = nw
        window.setFrame(f, display: true)
        layoutRows()
        window.invalidateCursorRects(for: root)
    }

    // ── メニュー ──────────────────────────────────────────
    func showMenu(_ event: NSEvent, in view: NSView) {
        let menu = NSMenu()
        if detected.isEmpty {
            let i = NSMenuItem(title: "（機器が見つかりません）", action: nil, keyEquivalent: ""); i.isEnabled = false; menu.addItem(i)
        } else {
            let hdr = NSMenuItem(title: "表示する機器", action: nil, keyEquivalent: ""); hdr.isEnabled = false; menu.addItem(hdr)
            for d in detected {
                let it = NSMenuItem(title: "\(d.name)  \(d.pct)%", action: #selector(toggleDevice(_:)), keyEquivalent: "")
                it.target = self; it.representedObject = d.key
                it.state = cfg.hidden.contains(d.key) ? .off : .on
                menu.addItem(it)
            }
        }
        menu.addItem(.separator())
        let wHint = NSMenuItem(title: "幅：右端をドラッグでも調整可", action: nil, keyEquivalent: ""); wHint.isEnabled = false; menu.addItem(wHint)
        menu.addItem(sub("幅", [("狭い", 232.0), ("標準", 290.0), ("広い", 340.0), ("最大", 400.0)], current: cfg.width, action: #selector(setWidth(_:))))
        menu.addItem(sub("文字サイズ", [("小", 0.85), ("中", 1.0), ("大", 1.15), ("特大", 1.3)], current: cfg.fontScale, action: #selector(setScale(_:))))
        menu.addItem(sub("透明度", [("くっきり", 1.0), ("標準", 0.9), ("透ける", 0.78), ("かなり透ける", 0.62)], current: cfg.alpha, action: #selector(setAlpha(_:))))
        menu.addItem(.separator())
        let r = NSMenuItem(title: "今すぐ更新", action: #selector(refresh), keyEquivalent: ""); r.target = self; menu.addItem(r)
        menu.addItem(NSMenuItem(title: "終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    func sub(_ title: String, _ items: [(String, Double)], current: Double, action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let m = NSMenu()
        for (label, val) in items {
            let it = NSMenuItem(title: label, action: action, keyEquivalent: "")
            it.target = self; it.representedObject = val
            it.state = abs(val - current) < 0.001 ? .on : .off
            m.addItem(it)
        }
        parent.submenu = m
        return parent
    }

    @objc func toggleDevice(_ s: NSMenuItem) {
        guard let key = s.representedObject as? String else { return }
        if cfg.hidden.contains(key) { cfg.hidden.removeAll { $0 == key } } else { cfg.hidden.append(key) }
        applyAndSave()
    }
    @objc func setWidth(_ s: NSMenuItem) { if let v = s.representedObject as? Double { cfg.width = v; applyAndSave() } }
    @objc func setScale(_ s: NSMenuItem) { if let v = s.representedObject as? Double { cfg.fontScale = v; applyAndSave() } }
    @objc func setAlpha(_ s: NSMenuItem) { if let v = s.representedObject as? Double { cfg.alpha = v; applyAndSave() } }
    @objc func refresh() { update() }

    func applyAndSave() { window.alphaValue = CGFloat(cfg.alpha); resizeForContent(); saveConfig() }

    func loadConfig() { if let data = try? Data(contentsOf: cfgURL), let c = try? JSONDecoder().decode(Config.self, from: data) { cfg = c } }
    func saveConfig() { if let data = try? JSONEncoder().encode(cfg) { try? data.write(to: cfgURL) } }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
