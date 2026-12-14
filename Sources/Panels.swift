import AppKit
import ServiceManagement

// MARK: - Shared bits

func setAttr(_ l: NSTextField, _ s: NSAttributedString) {
    if l.attributedStringValue.string != s.string { l.attributedStringValue = s }
}

func tilesRow(_ tiles: [NSView]) -> NSStackView {
    let s = stack(.horizontal, tiles, spacing: 6, align: .height)
    s.distribution = .fillEqually
    return s
}

final class HeroView: NSView {
    let ring = RingView()
    let title = label("", 12, .regular, .secondaryLabelColor)
    let big = label("", 22, .semibold)
    let pill = PillView()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let meta = stack(.vertical, [title, big, pill], spacing: 2, align: .leading)
        meta.setCustomSpacing(6, after: big)
        meta.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        pin(stack(.horizontal, [ring, meta], spacing: 14, insets: NSEdgeInsets(top: 0, left: 4, bottom: 2, right: 4)), to: self)
    }
    required init?(coder: NSCoder) { fatalError() }
}

class Panel: NSStackView {
    init() {
        super.init(frame: .zero)
        orientation = .vertical; spacing = 8; alignment = .width
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }
    func update(_ h: Hub) {}
    /// NSStackView's .width alignment lets narrow rows shrink; pin full width explicitly.
    override func addArrangedSubview(_ v: NSView) {
        super.addArrangedSubview(v)
        v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }
}

// MARK: - Memory

final class MemoryPanel: Panel {
    let hero = HeroView()
    let legend = LegendView([("App memory", Pal.c1), ("Wired", Pal.c2), ("Compressed", Pal.c3), ("Cached files", Pal.c4)])
    let graph = AreaGraphView()
    let top = ProcListView()
    lazy var pressureCard = CardView("Pressure, last 2 min", [graph])

    override init() {
        super.init()
        hero.title.set("Memory used")
        graph.maxValue = 100
        graph.threshold = 80
        for v in [hero, CardView("Breakdown", [legend]), pressureCard, CardView("Top memory", [top])] { addArrangedSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ h: Hub) {
        let m = h.mem, total = Double(max(1, m.total))
        hero.ring.segments = [(Double(m.app) / total, Pal.c1), (Double(m.wired) / total, Pal.c2),
                              (Double(m.compressed) / total, Pal.c3), (Double(m.cached) / total, Pal.c4)]
        hero.ring.title = pct(m.pct); hero.ring.caption = "USED"
        setAttr(hero.big, valueText(gb(m.used), " of \(String(format: "%.0f", Double(m.total) / 1_073_741_824)) GB"))
        let p: (String, NSColor) = m.pressure >= 4 ? ("Critical", .systemRed) : (m.pressure == 2 ? ("Warning", .systemYellow) : ("Normal", .systemGreen))
        hero.pill.set("\u{25CF} Pressure: \(p.0)", tint: p.1)
        legend.set([gb(m.app), gb(m.wired), gb(m.compressed), gb(m.cached)].map { $0 + " GB" })
        pressureCard.right.set("Swap \(gb(m.swapUsed)) GB")
        graph.series = [Series(values: h.memH.values, color: Pal.c1, style: .areaLine(0.22))]
        top.set(h.memTop, color: Pal.c1) { gb(UInt64($0)) + " GB" }
    }
}

// MARK: - CPU

final class CPUPanel: Panel {
    let hero = HeroView()
    let graph = AreaGraphView()
    let coreBars = CoreBarsView()
    let top = ProcListView()
    lazy var histCard = CardView("History, last 2 min", [graph])
    lazy var coresCard = CardView("Cores", [coreBars])

    override init() {
        super.init()
        graph.stacked = true
        graph.minScale = 20
        graph.headroom = 1.25
        let l = NSMutableAttributedString()
        func add(_ s: String, _ c: NSColor) { l.append(NSAttributedString(string: s, attributes: [.font: mono(11), .foregroundColor: c])) }
        add("\u{25A0}", Pal.c1); add(" user  ", .secondaryLabelColor); add("\u{25A0}", Pal.c2); add(" system", .secondaryLabelColor)
        histCard.right.attributedStringValue = l
        for v in [hero, histCard, coresCard, CardView("Top CPU", [top])] { addArrangedSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ h: Hub) {
        let c = h.cpu
        hero.ring.segments = [(c.user / 100, Pal.c1), (c.sys / 100, Pal.c2)]
        hero.ring.title = pct(c.total); hero.ring.caption = "LOAD"
        hero.title.set("\(Stats.chipName), \(h.cores.nCPU) cores")
        let s = NSMutableAttributedString(attributedString: valueText(pct(c.user), " user  "))
        s.append(valueText(pct(c.sys), " system"))
        setAttr(hero.big, s)
        hero.pill.set(String(format: "Load %.1f \u{00B7} %.1f \u{00B7} %.1f", h.load.0, h.load.1, h.load.2), tint: nil)
        graph.series = [Series(values: h.sysH.values, color: Pal.c2, style: .area(0.55)),
                        Series(values: h.userH.values, color: Pal.c1, style: .area(0.5))]
        let cs = h.cores
        coresCard.right.set(cs.hasSplit ? "\(cs.nP) performance, \(cs.nE) efficiency" : "\(cs.nCPU) cores")
        let loads = h.coreLoads.isEmpty ? [Double](repeating: 0, count: cs.nCPU) : h.coreLoads
        coreBars.bars = loads.enumerated().map { ($1, cs.label($0), $0 >= cs.nP && cs.hasSplit ? Pal.c5 : Pal.c1) }
        top.set(h.cpuTop, color: Pal.c2) { String(format: "%.1f%%", $0) }
    }
}

// MARK: - Disk

final class VolumeRowView: NSView {
    private let name = label("", 12), size = label("", 12, .regular, .secondaryLabelColor, align: .right)
    private let bar = BarView(height: 5)

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        name.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        let top = stack(.horizontal, [name, size], spacing: 6)
        let col = stack(.vertical, [top, bar], spacing: 4)
        pin(stack(.horizontal, [iconView("internaldrive", 13, box: 16), col], spacing: 9, insets: ins(3, 0)), to: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ v: VolInfo) {
        name.set(v.name)
        size.set(v.total >= 1_000_000_000 ? "\(gbDec(v.used)) / \(gbDec(v.total)) GB"
                 : String(format: "%.0f / %.0f MB", Double(v.used) / 1e6, Double(v.total) / 1e6))
        let f = Double(v.used) / Double(max(1, v.total))
        bar.value = f
        bar.color = Pal.status(f * 100)
    }
}

final class DiskPanel: Panel {
    let hero = HeroView()
    let legend = LegendView([("Used", Pal.c1), ("Purgeable", Pal.c4), ("Free", NSColor.quaternaryLabelColor)])
    let readSpark = SparklineView(), writeSpark = SparklineView()
    let readTile: TileView, writeTile: TileView
    let volBox = stack(.vertical, [], spacing: 4)
    private var vols: [VolumeRowView] = []

    override init() {
        readTile = TileView("READ", extras: [readSpark])
        writeTile = TileView("WRITE", extras: [writeSpark])
        super.init()
        readSpark.minScale = 100_000; writeSpark.minScale = 100_000
        for v in [hero, CardView("Space", [legend]), tilesRow([readTile, writeTile]), CardView("Volumes", [volBox])] { addArrangedSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func io(_ tile: TileView, _ v: Double?) {
        let p = rateParts(v)
        setAttr(tile.value, valueText(p.0, p.1.isEmpty ? "" : " " + p.1, big: 14, small: 11))
    }

    override func update(_ h: Hub) {
        if let d = h.disk {
            let t = Double(max(1, d.total))
            hero.ring.segments = [(Double(d.used) / t, Pal.c1), (Double(d.purgeable) / t, Pal.c4)]
            hero.ring.title = pct(Double(d.used) / t * 100); hero.ring.caption = "FULL"
            hero.title.set(d.name)
            setAttr(hero.big, valueText("\(gbDec(d.free)) GB", " free of \(gbDec(d.total)) GB"))
            hero.pill.set(d.format.isEmpty ? "Local volume" : d.format, tint: nil)
            legend.set(["\(gbDec(d.used)) GB", "\(gbDec(d.purgeable)) GB", "\(gbDec(d.free)) GB"])
        }
        io(readTile, h.diskIO?.0); io(writeTile, h.diskIO?.1)
        readSpark.set(h.readH.values, color: Pal.c1); writeSpark.set(h.writeH.values, color: Pal.c2)
        while vols.count < h.volumes.count {
            let r = VolumeRowView()
            vols.append(r); volBox.addArrangedSubview(r)
        }
        for (i, r) in vols.enumerated() {
            if i < h.volumes.count { r.set(h.volumes[i]); r.isHidden = false } else { r.isHidden = true }
        }
    }
}

// MARK: - System

final class SystemPanel: Panel {
    let gpuSpark = SparklineView(), batBar = BarView(height: 5)
    let gpuTile: TileView, batTile: TileView
    let thermalTile = TileView("THERMAL", icon: "thermometer.medium")
    let uptimeTile = TileView("UPTIME", icon: "clock")
    let procTile = TileView("PROCESSES", icon: "square.stack.3d.up")
    let netGraph = AreaGraphView()
    lazy var netCard = CardView("Network", icon: "arrow.up.arrow.down", [netGraph])

    override init() {
        gpuTile = TileView("GPU", icon: "square.stack.3d.up", extras: [gpuSpark])
        batTile = TileView("BATTERY", icon: "battery.75", withSub: true, extras: [batBar])
        super.init()
        gpuSpark.minScale = 20; gpuSpark.headroom = 1.2
        netGraph.minScale = 100_000; netGraph.headroom = 1.15
        for v in [tilesRow([gpuTile, batTile]), netCard, tilesRow([thermalTile, uptimeTile, procTile])] { addArrangedSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func batteryIcon(_ b: Stats.Battery) -> String {
        if b.charging { return "battery.100.bolt" }
        return b.pct >= 88 ? "battery.100" : b.pct >= 63 ? "battery.75" : b.pct >= 38 ? "battery.50" : b.pct >= 13 ? "battery.25" : "battery.0"
    }

    override func update(_ h: Hub) {
        gpuTile.value.set(h.gpu.map { "\($0)%" } ?? "n/a")
        gpuSpark.set(h.gpuH.values, color: Pal.c3)
        if let b = h.battery {
            batTile.value.set("\(b.pct)%")
            var s = b.charging ? "Charging" : (b.onAC ? "On AC" : "On battery")
            if let m = b.minutes { s += b.charging ? ", \(hm(m)) to full" : ", \(hm(m)) left" }
            batTile.sub.set(s)
            batBar.isHidden = false
            batBar.value = Double(b.pct) / 100
            batBar.color = !b.charging && b.pct <= 20 ? .systemRed : (!b.charging && b.pct <= 40 ? .systemYellow : .systemGreen)
            batTile.setIcon(batteryIcon(b))
        } else {
            batTile.value.set("No battery")
            batTile.sub.set("Running on AC power")
            batBar.isHidden = true
        }
        let n = h.netNow
        netCard.right.set(n.map { "\u{2193} \(rate($0.0))  \u{2191} \(rate($0.1))" } ?? "...")
        netGraph.series = [Series(values: h.downH.values, color: Pal.c5, style: .areaLine(0.3)),
                           Series(values: h.upH.values, color: Pal.c3, style: .line)]
        thermalTile.value.set(["Nominal", "Fair", "Serious", "Critical"][min(3, h.thermal)])
        let up = uptimeShort(h.uptime).split(separator: " ", maxSplits: 1).map(String.init)
        setAttr(uptimeTile.value, valueText(up.first ?? "", up.count > 1 ? " " + up[1] : "", big: 14, small: 11))
        procTile.value.set("\(h.procCount)")
    }
}

// MARK: - Settings

final class SettingsView: NSStackView {
    let back = FlatButton(symbol: "chevron.left", title: "Back", tint: .controlAccentColor)
    let metricSeg = NSSegmentedControl(labels: Metric.allCases.map { $0.label }, trackingMode: .selectOne, target: nil, action: nil)
    let intervalSeg = NSSegmentedControl(labels: ["1s", "2s", "5s"], trackingMode: .selectOne, target: nil, action: nil)
    let loginSwitch = NSSwitch()
    var onMetric: ((Metric) -> Void)?, onInterval: ((Double) -> Void)?, onLogin: ((Bool) -> Void)?

    init() {
        super.init(frame: .zero)
        orientation = .vertical; spacing = 8; alignment = .width
        translatesAutoresizingMaskIntoConstraints = false
        metricSeg.target = self; metricSeg.action = #selector(metricChanged)
        intervalSeg.target = self; intervalSeg.action = #selector(intervalChanged)
        loginSwitch.target = self; loginSwitch.action = #selector(loginChanged)
        for c in [metricSeg, intervalSeg] { c.controlSize = .small; c.font = .systemFont(ofSize: 10.5) }
        loginSwitch.controlSize = .small
        let note = label("green under 60%, yellow under 80%, red above", 11, .regular, .secondaryLabelColor, align: .right)
        note.lineBreakMode = .byWordWrapping
        note.maximumNumberOfLines = 2
        note.preferredMaxLayoutWidth = 190
        func row(_ t: String, _ c: NSView) -> NSView {
            let l = label(t, 12.5)
            l.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
            l.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(760), for: .horizontal)
            return stack(.horizontal, [l, c], spacing: 10, insets: ins(8, 4))
        }
        let card = CardView(plain: [row("Menu bar shows", metricSeg), SepView(), row("Refresh every", intervalSeg), SepView(),
                             row("Launch at login", loginSwitch), SepView(), row("Color dot", note)], inset: ins(0, 6))
        card.body.spacing = 0
        addArrangedSubview(stack(.horizontal, [back, spacer()], spacing: 0))
        addArrangedSubview(card)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func addArrangedSubview(_ v: NSView) {
        super.addArrangedSubview(v)
        v.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }

    func load(metric: Metric, interval: Double) {
        metricSeg.selectedSegment = Metric.allCases.firstIndex(of: metric) ?? 0
        intervalSeg.selectedSegment = [1.0, 2.0, 5.0].firstIndex(of: interval) ?? 1
        loginSwitch.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func metricChanged() { onMetric?(Metric.allCases[max(0, metricSeg.selectedSegment)]) }
    @objc private func intervalChanged() { onInterval?([1.0, 2.0, 5.0][max(0, intervalSeg.selectedSegment)]) }
    @objc private func loginChanged() { onLogin?(loginSwitch.state == .on) }
}

// MARK: - Footer

final class FooterView: NSStackView {
    let gear = FlatButton(symbol: "gearshape", tip: "Settings")
    let monitor = FlatButton(symbol: "chart.xyaxis.line", title: "Activity Monitor")
    let power = FlatButton(symbol: "power", tip: "Quit Statbar")
    let upd = label("updated just now", 10.5, .regular, .tertiaryLabelColor)

    init() {
        super.init(frame: .zero)
        orientation = .vertical; spacing = 8; alignment = .width
        translatesAutoresizingMaskIntoConstraints = false
        upd.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(300), for: .horizontal)
        addArrangedSubview(SepView())
        addArrangedSubview(stack(.horizontal, [gear, monitor, spacer(), upd, power], spacing: 4))
        monitor.onClick = {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
        power.onClick = { NSApp.terminate(nil) }
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Popover content

final class PopoverContent: NSView {
    let tabBar = TabBarView(), host = NSView(), footer = FooterView(), settings = SettingsView()
    private let root: NSStackView
    private let hub: Hub
    private var panels: [Tab: Panel] = [:]
    private(set) var tab: Tab
    private(set) var inSettings = false
    private var lastHeight: CGFloat = 0
    var onResize: ((CGFloat) -> Void)?

    init(tab: Tab, hub: Hub) {
        self.tab = tab
        self.hub = hub
        root = stack(.vertical, [tabBar, host, footer], spacing: 10, insets: ins(10, 10))
        super.init(frame: NSRect(x: 0, y: 0, width: 340, height: 400))
        host.translatesAutoresizingMaskIntoConstraints = false
        host.widthAnchor.constraint(equalToConstant: 320).isActive = true
        pin(root, to: self)
        root.widthAnchor.constraint(equalToConstant: 340).isActive = true
        tabBar.select(tab, animated: false)
        tabBar.onSelect = { [weak self] in self?.choose($0) }
        footer.gear.onClick = { [weak self] in self?.setSettings(!(self?.inSettings ?? false)) }
        settings.back.onClick = { [weak self] in self?.setSettings(false) }
        mount(panel(tab))
    }
    required init?(coder: NSCoder) { fatalError() }

    private func panel(_ t: Tab) -> Panel {
        if let p = panels[t] { return p }
        let p: Panel = [MemoryPanel(), CPUPanel(), DiskPanel(), SystemPanel()][t.rawValue]
        panels[t] = p
        return p
    }

    private func mount(_ v: NSView) {
        host.subviews.forEach { $0.removeFromSuperview() }
        pin(v, to: host)
    }

    func choose(_ t: Tab) {
        if inSettings { setSettings(false, refresh: false) }
        else if t == tab { return }
        tab = t
        UserDefaults.standard.set(t.key, forKey: "tab")
        tabBar.select(t, animated: true)
        mount(panel(t))
        hub.prepare(t)
        update()
    }

    func setSettings(_ on: Bool, refresh: Bool = true) {
        inSettings = on
        tabBar.isHidden = on
        footer.gear.isOn = on
        mount(on ? settings : panel(tab))
        if refresh { update() }
    }

    /// Re-read hub state into the visible views and report a height change.
    func update() {
        let c = tabBar.cells
        c[0].set(value: pct(hub.mem.pct), dot: Pal.status(hub.mem.pct))
        c[1].set(value: pct(hub.cpu.total), dot: Pal.status(hub.cpu.total))
        c[2].set(value: hub.diskPct.map(pct) ?? "...", dot: hub.diskPct.map(Pal.status))
        c[3].set(value: "GPU " + (hub.gpu.map { "\($0)%" } ?? "n/a"), dot: nil)
        footer.upd.set("updated just now")
        if !inSettings { panel(tab).update(hub) }
        fit()
    }

    func fit() {
        let h = ceil(root.fittingSize.height)
        guard abs(h - lastHeight) > 0.5 else { return }
        lastHeight = h
        setFrameSize(NSSize(width: 340, height: h))
        onResize?(h)
    }
}
