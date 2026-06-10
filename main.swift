import Cocoa
import GameController

// PS5 (DualSense) battery menu-bar widget for macOS.
// Lightweight, native, no dependencies. Shows battery % in the menu bar.
// Battery is read via two routes (whichever responds):
//   1. GameController framework (GCController.battery)
//   2. IORegistry "BatteryPercent" (parsed from `ioreg`)

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "今すぐ更新", action: #selector(refresh), keyEquivalent: "r"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "終了", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu

        // Let GameController discover wireless controllers.
        GCController.startWirelessControllerDiscovery(completionHandler: {})
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: .GCControllerDidConnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: .GCControllerDidDisconnect, object: nil)

        update()
        // Poll every 60s (battery moves slowly; keeps CPU near zero).
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.update()
        }
    }

    @objc func refresh() { update() }

    func update() {
        if let (pct, state) = readFromGameController() {
            render(pct: pct, state: state, source: "GC")
        } else if let pct = readFromIORegistry() {
            render(pct: pct, state: nil, source: "IO")
        } else {
            statusItem.button?.title = "🎮 —"
            statusItem.button?.toolTip = "DualSense 未接続"
        }
    }

    func readFromGameController() -> (Int, GCDeviceBattery.State)? {
        for controller in GCController.controllers() {
            if let battery = controller.battery {
                let pct = Int((battery.batteryLevel * 100).rounded())
                return (pct, battery.batteryState)
            }
        }
        return nil
    }

    func readFromIORegistry() -> Int? {
        let task = Process()
        task.launchPath = "/usr/sbin/ioreg"
        task.arguments = ["-r", "-l", "-k", "BatteryPercent"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = Pipe()
        do { try task.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard let out = String(data: data, encoding: .utf8) else { return nil }

        // Find a DualSense/Wireless Controller block and grab its BatteryPercent.
        let lines = out.components(separatedBy: "\n")
        var lastPct: Int? = nil
        var inController = false
        for line in lines {
            let l = line.lowercased()
            if l.contains("\"product\"") {
                inController = l.contains("dualsense") || l.contains("wireless controller")
                    || l.contains("dualshock")
            }
            if l.contains("\"batterypercent\"") {
                if let eq = line.range(of: "= ") {
                    let val = line[eq.upperBound...].trimmingCharacters(in: .whitespaces)
                    if let n = Int(val), inController { lastPct = n }
                }
            }
        }
        return lastPct
    }

    func render(pct: Int, state: GCDeviceBattery.State?, source: String) {
        let icon: String
        switch pct {
        case 0..<15:  icon = "🪫"
        case 15..<40: icon = "🔋"
        default:      icon = "🔋"
        }
        var charging = ""
        if let s = state, s == .charging || s == .full { charging = "⚡️" }
        statusItem.button?.title = "🎮\(charging)\(pct)%"
        statusItem.button?.toolTip = "DualSense: \(pct)%\(charging.isEmpty ? "" : " 充電中") [\(source)]"
        _ = icon
    }

    @objc func quit() { NSApplication.shared.terminate(nil) }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // menu-bar only, no Dock icon
let delegate = AppDelegate()
app.delegate = delegate
app.run()
