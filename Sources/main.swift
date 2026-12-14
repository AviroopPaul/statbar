import AppKit
import ServiceManagement

if CommandLine.arguments.contains("--dump") { runDump(); exit(0) }

// MARK: - Snapshot mode (hidden): render every tab to PNG without showing a window

final class SnapshotBG: NSView {
    override var isOpaque: Bool { true }
    override func draw(_ r: NSRect) { NSColor.windowBackgroundColor.setFill(); bounds.fill() }
}

func runSnapshot(_ dir: String) {
    _ = NSApplication.shared
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let hub = Hub()
    hub.prime()
    func render(_ content: PopoverContent, _ name: String) {
        let bg = SnapshotBG()
        let win = NSWindow(contentRect: NSRect(origin: .zero, size: content.frame.size), styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = bg
        bg.addSubview(content)
        content.frame = bg.bounds
        for (suffix, ap) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            win.appearance = NSAppearance(named: ap)
            bg.layoutSubtreeIfNeeded()
            guard let rep = bg.bitmapImageRepForCachingDisplay(in: bg.bounds) else { continue }
            bg.cacheDisplay(in: bg.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name)-\(suffix).png"))
        }
        content.removeFromSuperview()
    }
    for t in Tab.allCases {
        let c = PopoverContent(tab: t, hub: hub)
        hub.prepare(t)
        for _ in 0..<6 { Thread.sleep(forTimeInterval: 0.6); hub.tick(t) }
        c.update()
        render(c, t.key)
    }
    let c = PopoverContent(tab: .memory, hub: hub)
    c.settings.load(metric: .ram, interval: 2)
    c.setSettings(true)
    render(c, "settings")
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--snapshot") {
    runSnapshot(i + 1 < CommandLine.arguments.count ? CommandLine.arguments[i + 1] : ".")
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let defaults = UserDefaults.standard
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let hub = Hub()
    let popover = NSPopover()
    var content: PopoverContent?
    var timer: Timer?
    var open = false
    var metric: Metric = .ram
    var interval: Double = 2

    // Cached dots: green, yellow, red
    let dots: [NSImage] = [NSColor.systemGreen, .systemYellow, .systemRed].map { c in
        let img = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { r in
            c.setFill(); NSBezierPath(ovalIn: r).fill(); return true
        }
        img.isTemplate = false
        return img
    }
    var lastTitle = "", lastLevel = -1
    let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)

    func applicationDidFinishLaunching(_ n: Notification) {
        if let m = defaults.string(forKey: "metric").flatMap(Metric.init) { metric = m }
        let i = defaults.double(forKey: "interval")
        if [1.0, 2.0, 5.0].contains(i) { interval = i }
        item.button?.imagePosition = .imageLeft
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseUp])
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        hub.prime()
        tick()
        schedule()
    }

    func schedule() {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func tick() {
        hub.tick(open && content?.inSettings == false ? content?.tab : nil)
        if open { content?.update() }
        updateIcon()
    }

    func updateIcon() {
        var vals: [Double] = []
        if metric == .ram || metric == .both { vals.append(hub.mem.pct) }
        if metric == .cpu || metric == .both { vals.append(hub.cpu.total) }
        if metric == .disk, let d = Stats.disk(maxAge: 30) { vals.append(Double(d.used) / Double(max(1, d.total)) * 100) }
        let title = vals.map(pct).joined(separator: " \u{00B7} ")
        let lv = level(vals.max() ?? 0)
        guard let b = item.button else { return }
        if title != lastTitle {
            lastTitle = title
            b.title = title
            b.font = font
        }
        if lv != lastLevel { lastLevel = lv; b.image = dots[lv] }
    }

    // MARK: Popover

    func makeContent() -> PopoverContent {
        if let c = content { return c }
        let t = defaults.string(forKey: "tab").flatMap { k in Tab.allCases.first { $0.key == k } } ?? .memory
        let c = PopoverContent(tab: t, hub: hub)
        c.onResize = { [weak self] h in self?.popover.contentSize = NSSize(width: 340, height: h) }
        c.settings.onMetric = { [weak self] m in
            guard let s = self else { return }
            s.metric = m
            s.defaults.set(m.rawValue, forKey: "metric")
            s.lastTitle = ""; s.lastLevel = -1
            s.updateIcon()
        }
        c.settings.onInterval = { [weak self] v in
            guard let s = self else { return }
            s.interval = v
            s.defaults.set(v, forKey: "interval")
            s.schedule()
        }
        c.settings.onLogin = { on in
            let svc = SMAppService.mainApp
            do { if on { try svc.register() } else { try svc.unregister() } } catch {}
        }
        let vc = NSViewController()
        vc.view = c
        popover.contentViewController = vc
        content = c
        return c
    }

    @objc func toggle() {
        if popover.isShown { popover.performClose(nil); return }
        guard let b = item.button else { return }
        let c = makeContent()
        if c.inSettings { c.setSettings(false, refresh: false) }
        c.settings.load(metric: metric, interval: interval)
        hub.prepare(c.tab)
        c.update()
        popover.contentSize = c.frame.size
        open = true
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
    }

    func popoverDidClose(_ n: Notification) { open = false }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
