import AppKit

// MARK: - Palette and helpers

enum Pal {
    static func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    static let c1 = hex(0x5b8def), c2 = hex(0xe5884b), c3 = hex(0xb07fd6), c4 = hex(0x9aa3ad), c5 = hex(0x3fb7a0)
    static func status(_ pct: Double) -> NSColor { [NSColor.systemGreen, .systemYellow, .systemRed][level(pct)] }
    /// Darker text variant of a tint in light mode so it stays readable on its own 16% wash.
    static func text(_ c: NSColor) -> NSColor {
        NSColor(name: nil) { ap in
            ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c : (c.blended(withFraction: 0.35, of: .black) ?? c)
        }
    }
}

extension NSView {
    var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

extension NSTextField {
    func set(_ s: String) { if stringValue != s { stringValue = s } }
}

func ins(_ v: CGFloat, _ h: CGFloat) -> NSEdgeInsets { NSEdgeInsets(top: v, left: h, bottom: v, right: h) }

func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: weight) }

func symbol(_ name: String, _ size: CGFloat = 13, _ weight: NSFont.Weight = .regular) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: weight))
}

func iconView(_ name: String, _ size: CGFloat = 13, tint: NSColor = .secondaryLabelColor, box: CGFloat? = nil) -> NSImageView {
    let v = NSImageView(image: symbol(name, size) ?? NSImage())
    v.contentTintColor = tint
    v.imageScaling = .scaleNone
    let b = box ?? size + 3
    v.widthAnchor.constraint(equalToConstant: b).isActive = true
    v.heightAnchor.constraint(equalToConstant: b).isActive = true
    return v
}

func label(_ s: String = "", _ size: CGFloat = 12, _ weight: NSFont.Weight = .regular,
           _ color: NSColor = .labelColor, align: NSTextAlignment = .left) -> NSTextField {
    let l = NSTextField(labelWithString: s)
    l.font = mono(size, weight)
    l.textColor = color
    l.alignment = align
    l.lineBreakMode = .byTruncatingTail
    return l
}

func headerText(_ s: String) -> NSAttributedString {
    NSAttributedString(string: s.uppercased(), attributes: [
        .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold), .foregroundColor: NSColor.tertiaryLabelColor, .kern: 0.55])
}

/// Big number followed by a smaller secondary suffix.
func valueText(_ main: String, _ rest: String = "", big: CGFloat = 22, small: CGFloat = 13) -> NSAttributedString {
    let s = NSMutableAttributedString(string: main, attributes: [
        .font: mono(big, .semibold), .foregroundColor: NSColor.labelColor, .kern: -0.3])
    if !rest.isEmpty {
        s.append(NSAttributedString(string: rest, attributes: [.font: mono(small, .medium), .foregroundColor: NSColor.secondaryLabelColor]))
    }
    return s
}

/// Vertical stack whose children always span the full width (NSStackView's .width alignment alone lets narrow rows shrink).
class VStack: NSStackView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        orientation = .vertical; alignment = .width
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }
    private func span(_ v: NSView) {
        v.widthAnchor.constraint(equalTo: widthAnchor, constant: -(edgeInsets.left + edgeInsets.right)).isActive = true
    }
    override func addArrangedSubview(_ v: NSView) { super.addArrangedSubview(v); span(v) }
    override func insertArrangedSubview(_ v: NSView, at i: Int) { super.insertArrangedSubview(v, at: i); span(v) }
}

func stack(_ axis: NSUserInterfaceLayoutOrientation, _ views: [NSView], spacing: CGFloat = 8,
           align: NSLayoutConstraint.Attribute? = nil, insets: NSEdgeInsets = NSEdgeInsets()) -> NSStackView {
    let s: NSStackView = axis == .vertical && (align ?? .width) == .width ? VStack() : NSStackView()
    s.edgeInsets = insets
    s.orientation = axis
    s.spacing = spacing
    s.alignment = align ?? (axis == .vertical ? .width : .centerY)
    s.translatesAutoresizingMaskIntoConstraints = false
    views.forEach { s.addArrangedSubview($0) }
    return s
}

func pin(_ child: NSView, to parent: NSView) {
    child.translatesAutoresizingMaskIntoConstraints = false
    parent.addSubview(child)
    NSLayoutConstraint.activate([
        child.leadingAnchor.constraint(equalTo: parent.leadingAnchor), child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
        child.topAnchor.constraint(equalTo: parent.topAnchor), child.bottomAnchor.constraint(equalTo: parent.bottomAnchor)])
}

func spacer() -> NSView {
    let v = NSView()
    v.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
    v.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
    return v
}

// MARK: - Surfaces

class Surface: NSView {
    var radius: CGFloat = 10
    override func draw(_ r: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: radius, yRadius: radius)
        (isDark ? NSColor(white: 1, alpha: 0.05) : NSColor(white: 1, alpha: 0.55)).setFill()
        p.fill()
        (isDark ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 0, alpha: 0.05)).setStroke()
        p.lineWidth = 0.5
        p.stroke()
    }
}

final class CardView: Surface {
    let body: NSStackView
    let right = label("", 11, .regular, .secondaryLabelColor, align: .right)

    init(_ title: String? = nil, icon: String? = nil, _ views: [NSView], inset: NSEdgeInsets = ins(9, 10)) {
        body = stack(.vertical, views, spacing: 7, insets: inset)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        if let t = title {
            let tl = NSTextField(labelWithString: "")
            tl.attributedStringValue = headerText(t)
            tl.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
            var hv: [NSView] = []
            if let i = icon { hv.append(iconView(i, 11, tint: .tertiaryLabelColor, box: 14)) }
            hv += [tl, right]
            body.insertArrangedSubview(stack(.horizontal, hv, spacing: 5), at: 0)
        }
        pin(body, to: self)
    }
    convenience init(plain views: [NSView], inset: NSEdgeInsets) { self.init(nil, icon: nil, views, inset: inset) }
    required init?(coder: NSCoder) { fatalError() }
}

final class TileView: Surface {
    let value = label("", 14, .semibold)
    let sub = label("", 10.5, .regular, .secondaryLabelColor)
    private let cap: NSTextField
    private let icon: NSImageView?

    init(_ title: String, icon name: String? = nil, withSub: Bool = false, extras: [NSView] = []) {
        cap = label(title, 10.5, .semibold, .tertiaryLabelColor)
        icon = name.map { iconView($0, 11, tint: .tertiaryLabelColor, box: 14) }
        super.init(frame: .zero)
        radius = 9
        translatesAutoresizingMaskIntoConstraints = false
        var views: [NSView] = [stack(.horizontal, (icon.map { [$0] } ?? []) + [cap], spacing: 5), value]
        if withSub { views.append(sub) }
        views += extras
        let body = stack(.vertical, views, spacing: 2, insets: ins(7, 9))
        if let last = extras.first, let i = views.firstIndex(of: last) { body.setCustomSpacing(5, after: views[i - 1]) }
        pin(body, to: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setIcon(_ name: String) {
        guard let i = icon, let img = symbol(name, 11) else { return }
        i.image = img
    }
}

final class PillView: NSView {
    private let text = label("", 11, .semibold)
    private var tint: NSColor?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let s = stack(.horizontal, [text], spacing: 0, insets: NSEdgeInsets(top: 2, left: 8, bottom: 2, right: 8))
        pin(s, to: self)
        setContentHuggingPriority(.required, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ s: String, tint t: NSColor?) {
        text.set(s)
        if tint != t { tint = t; needsDisplay = true }
        text.textColor = t.map { Pal.text($0) } ?? .secondaryLabelColor
    }

    override func draw(_ r: NSRect) {
        (tint?.withAlphaComponent(0.16) ?? NSColor.quaternaryLabelColor).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
}

final class SepView: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }
    override func draw(_ r: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: bounds.midY - 0.25, width: bounds.width, height: 0.5).fill()
    }
}

// MARK: - Ring

final class RingView: NSView {
    var segments: [(Double, NSColor)] = [] { didSet { needsDisplay = true } }
    var title = "" { didSet { if title != oldValue { needsDisplay = true } } }
    var caption = "" { didSet { if caption != oldValue { needsDisplay = true } } }
    override var intrinsicContentSize: NSSize { NSSize(width: 84, height: 84) }

    override func draw(_ r: NSRect) {
        let lw: CGFloat = 9
        let c = NSPoint(x: bounds.midX, y: bounds.midY)
        let rad = min(bounds.width, bounds.height) / 2 - lw / 2
        let track = NSBezierPath()
        track.appendArc(withCenter: c, radius: rad, startAngle: 0, endAngle: 360)
        track.lineWidth = lw
        NSColor.quaternaryLabelColor.setStroke()
        track.stroke()
        var start: CGFloat = 90, used = 0.0
        for (f, col) in segments where f > 0 {
            let frac = min(f, 1 - used)
            if frac <= 0 { break }
            let end = start - CGFloat(frac) * 360
            let p = NSBezierPath()
            p.appendArc(withCenter: c, radius: rad, startAngle: start, endAngle: end, clockwise: true)
            p.lineWidth = lw
            p.lineCapStyle = .butt
            col.setStroke()
            p.stroke()
            start = end; used += frac
        }
        let t = NSAttributedString(string: title, attributes: [.font: mono(20, .semibold), .foregroundColor: NSColor.labelColor, .kern: -0.4])
        let cp = NSAttributedString(string: caption, attributes: [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold), .foregroundColor: NSColor.tertiaryLabelColor, .kern: 0.4])
        let ts = t.size(), cs = cp.size(), total = ts.height + cs.height - 2
        t.draw(at: NSPoint(x: c.x - ts.width / 2, y: c.y - total / 2 + cs.height - 2))
        cp.draw(at: NSPoint(x: c.x - cs.width / 2, y: c.y - total / 2))
    }
}

// MARK: - Graphs

struct Series {
    enum Style { case line, area(CGFloat), areaLine(CGFloat) }
    var values: [Double]
    var color: NSColor
    var style: Style
}

class AreaGraphView: NSView {
    var series: [Series] = [] { didSet { needsDisplay = true } }
    var maxValue: Double?
    var minScale = 1.0
    var headroom = 1.1
    var stacked = false
    var grid = true
    var threshold: Double?
    var lineWidth: CGFloat = 1.6
    private let height: CGFloat

    init(height: CGFloat = 56) {
        self.height = height
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: height) }

    private func scale() -> Double {
        if let m = maxValue { return m }
        var peak = 0.0
        let n = series.map { $0.values.count }.max() ?? 0
        if stacked {
            for i in 0..<n { peak = max(peak, series.reduce(0) { $0 + (i < $1.values.count ? $1.values[i] : 0) }) }
        } else {
            peak = series.map { $0.values.max() ?? 0 }.max() ?? 0
        }
        return max(minScale, peak * headroom)
    }

    override func draw(_ r: NSRect) {
        let area = bounds.insetBy(dx: 0, dy: 1)
        let w = area.width, h = area.height
        NSBezierPath(rect: bounds).addClip()
        if grid {
            NSColor.separatorColor.setStroke()
            for f in [0.25, 0.5, 0.75] {
                let p = NSBezierPath()
                let y = (area.minY + h * f).rounded() + 0.5
                p.move(to: NSPoint(x: 0, y: y)); p.line(to: NSPoint(x: w, y: y))
                p.lineWidth = 0.5
                p.stroke()
            }
        }
        let top = scale()
        if let t = threshold {
            let y = area.minY + h * CGFloat(min(1, t / top))
            let p = NSBezierPath()
            p.move(to: NSPoint(x: 0, y: y)); p.line(to: NSPoint(x: w, y: y))
            p.setLineDash([3, 3], count: 2, phase: 0)
            p.lineWidth = 1
            NSColor.systemRed.withAlphaComponent(0.5).setStroke()
            p.stroke()
        }
        let step = w / CGFloat(Hist.cap - 1)
        var base: [Double] = []
        for s in series {
            let n = s.values.count
            guard n >= 2 else { continue }
            if base.count != n { base = [Double](repeating: 0, count: n) }
            let tops = (0..<n).map { stacked ? base[$0] + s.values[$0] : s.values[$0] }
            func pt(_ i: Int, _ v: Double) -> NSPoint {
                NSPoint(x: w - CGFloat(n - 1 - i) * step, y: area.minY + h * CGFloat(max(0, min(1, v / top))))
            }
            var fillA: CGFloat?, line = false
            switch s.style {
            case .line: line = true
            case .area(let a): fillA = a
            case .areaLine(let a): fillA = a; line = true
            }
            if let a = fillA {
                let p = NSBezierPath()
                p.move(to: pt(0, tops[0]))
                for i in 1..<n { p.line(to: pt(i, tops[i])) }
                for i in stride(from: n - 1, through: 0, by: -1) { p.line(to: pt(i, stacked ? base[i] : 0)) }
                p.close()
                s.color.withAlphaComponent(a).setFill()
                p.fill()
            }
            if line {
                let p = NSBezierPath()
                p.move(to: pt(0, tops[0]))
                for i in 1..<n { p.line(to: pt(i, tops[i])) }
                p.lineWidth = lineWidth
                p.lineJoinStyle = .round
                s.color.setStroke()
                p.stroke()
            }
            if stacked { base = tops }
        }
    }
}

final class SparklineView: AreaGraphView {
    init() {
        super.init(height: 22)
        grid = false
        lineWidth = 1.5
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ values: [Double], color: NSColor) {
        series = [Series(values: values, color: color, style: .areaLine(0.18))]
    }
}

final class BarView: NSView {
    var value: Double = 0 { didSet { if value != oldValue { needsDisplay = true } } }
    var color: NSColor = Pal.c1 { didSet { needsDisplay = true } }
    private let h: CGFloat
    init(height: CGFloat) {
        h = height
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: h) }

    override func draw(_ r: NSRect) {
        let rr = NSBezierPath(roundedRect: bounds, xRadius: h / 2, yRadius: h / 2)
        NSColor.quaternaryLabelColor.setFill()
        rr.fill()
        guard value > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        rr.addClip()
        color.setFill()
        NSRect(x: 0, y: 0, width: max(h, bounds.width * CGFloat(min(1, value))), height: bounds.height).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class CoreBarsView: NSView {
    var bars: [(Double, String, NSColor)] = [] { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 54) }

    override func draw(_ r: NSRect) {
        let n = bars.count
        guard n > 0 else { return }
        let gap: CGFloat = 5, bw = (bounds.width - gap * CGFloat(n - 1)) / CGFloat(n), labelH: CGFloat = 12
        let colH = bounds.height - labelH - 3
        for (i, b) in bars.enumerated() {
            let x = CGFloat(i) * (bw + gap)
            let col = NSRect(x: x, y: labelH + 3, width: bw, height: colH)
            let path = NSBezierPath(roundedRect: col, xRadius: 3, yRadius: 3)
            NSColor.quaternaryLabelColor.setFill()
            path.fill()
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            b.2.setFill()
            NSRect(x: x, y: col.minY, width: bw, height: colH * CGFloat(min(100, max(0, b.0)) / 100)).fill()
            NSGraphicsContext.restoreGraphicsState()
            let t = NSAttributedString(string: b.1, attributes: [.font: NSFont.systemFont(ofSize: 9.5, weight: .semibold), .foregroundColor: NSColor.tertiaryLabelColor])
            t.draw(at: NSPoint(x: x + (bw - t.size().width) / 2, y: 0))
        }
    }
}

// MARK: - Process list

enum Icons {
    private static var cache: [String: NSImage] = [:]
    static let generic: NSImage = symbol("gearshape", 12) ?? NSImage()
    /// Real app icon for a bundle path (cached), or nil for non-app processes.
    static func app(_ path: String?) -> NSImage? {
        guard let p = path else { return nil }
        if let i = cache[p] { return i }
        let i = NSWorkspace.shared.icon(forFile: p)
        i.size = NSSize(width: 16, height: 16)
        cache[p] = i
        return i
    }
}

final class ProcRowView: NSView {
    private let icon = NSImageView()
    private let name = label("", 12)
    private let bar = BarView(height: 4)
    private let val = label("", 12, .regular, .secondaryLabelColor, align: .right)
    private var curPath: String??
    var showSep = false { didSet { needsDisplay = true } }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyDown
        icon.widthAnchor.constraint(equalToConstant: 16).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 16).isActive = true
        name.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(400), for: .horizontal)
        name.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        bar.widthAnchor.constraint(equalToConstant: 60).isActive = true
        val.widthAnchor.constraint(equalToConstant: 56).isActive = true
        pin(stack(.horizontal, [icon, name, bar, val], spacing: 8, insets: NSEdgeInsets(top: 4, left: 2, bottom: 4, right: 2)), to: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ row: ProcRow, frac: Double, text: String, color: NSColor) {
        name.set(row.name)
        val.set(text)
        bar.value = frac
        bar.color = color
        if curPath == nil || curPath! != row.path {
            curPath = .some(row.path)
            if let i = Icons.app(row.path) { icon.image = i; icon.contentTintColor = nil }
            else { icon.image = Icons.generic; icon.contentTintColor = .secondaryLabelColor }
        }
    }

    override func draw(_ r: NSRect) {
        guard showSep else { return }
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: bounds.maxY - 0.5, width: bounds.width, height: 0.5).fill()
    }
}

final class ProcListView: VStack {
    private var rows: [ProcRowView] = []
    private let placeholder = label("Measuring...", 12, .regular, .tertiaryLabelColor)

    init(count: Int = 5) {
        super.init(frame: .zero)
        spacing = 0
        for i in 0..<count {
            let r = ProcRowView()
            r.showSep = i > 0
            rows.append(r)
            addArrangedSubview(r)
        }
        addArrangedSubview(placeholder)
        placeholder.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError() }

    /// `nil` rows shows the "Measuring..." placeholder.
    func set(_ list: [ProcRow]?, color: NSColor, fmt: (Double) -> String) {
        guard let list = list else {
            placeholder.isHidden = false
            rows.forEach { $0.isHidden = true }
            return
        }
        placeholder.isHidden = !list.isEmpty
        if list.isEmpty { placeholder.set("Nothing to show") } else { placeholder.set("Measuring...") }
        let peak = max(list.map { $0.value }.max() ?? 1, 0.0001)
        for (i, r) in rows.enumerated() {
            if i < list.count { r.set(list[i], frac: list[i].value / peak, text: fmt(list[i].value), color: color); r.isHidden = false }
            else { r.isHidden = true }
        }
    }
}

// MARK: - Legend

final class SwatchView: NSView {
    var color: NSColor = .clear { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: 8, height: 8) }
    override func draw(_ r: NSRect) {
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2).fill()
    }
}

final class LegendView: VStack {
    private var values: [NSTextField] = []

    init(_ items: [(String, NSColor)]) {
        super.init(frame: .zero)
        spacing = 6
        for (name, color) in items {
            let sw = SwatchView()
            sw.color = color
            let v = label("", 12, .regular, .secondaryLabelColor, align: .right)
            values.append(v)
            let n = label(name, 12)
            n.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
            addArrangedSubview(stack(.horizontal, [sw, n, v], spacing: 8))
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ v: [String]) { for (i, s) in v.enumerated() where i < values.count { values[i].set(s) } }
}

// MARK: - Tab bar

final class ThumbView: NSView {
    override func draw(_ r: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: 7, yRadius: 7)
        (isDark ? NSColor(white: 1, alpha: 0.16) : NSColor.white).setFill()
        p.fill()
        (isDark ? NSColor(white: 0, alpha: 0.2) : NSColor(white: 0, alpha: 0.08)).setStroke()
        p.lineWidth = 0.5
        p.stroke()
    }
}

final class TabCell: NSView {
    let tab: Tab
    private let icon: NSImageView, name: NSTextField, val: NSTextField
    var dot: NSColor? { didSet { needsDisplay = true } }
    var selected = false { didSet { restyle() } }
    var onClick: (() -> Void)?

    init(_ tab: Tab) {
        self.tab = tab
        icon = iconView(tab.symbol, 14, tint: .secondaryLabelColor, box: 18)
        name = label(tab.title, 11, .medium, .secondaryLabelColor, align: .center)
        val = label("", 10.5, .semibold, .tertiaryLabelColor, align: .center)
        super.init(frame: .zero)
        let s = stack(.vertical, [icon, name, val], spacing: 2, align: .centerX, insets: NSEdgeInsets(top: 6, left: 0, bottom: 5, right: 0))
        pin(s, to: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(value: String, dot d: NSColor?) { val.set(value); dot = d }

    private func restyle() {
        icon.contentTintColor = selected ? .labelColor : .secondaryLabelColor
        name.textColor = selected ? .labelColor : .secondaryLabelColor
        val.textColor = selected ? .secondaryLabelColor : .tertiaryLabelColor
    }

    override func draw(_ r: NSRect) {
        guard let d = dot else { return }
        d.setFill()
        NSBezierPath(ovalIn: NSRect(x: bounds.maxX - 18, y: bounds.maxY - 12, width: 6, height: 6)).fill()
    }
    override func mouseDown(with e: NSEvent) { onClick?() }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}

final class TabBarView: NSView {
    let cells = Tab.allCases.map { TabCell($0) }
    private let thumb = ThumbView()
    private(set) var selected: Tab = .memory
    var onSelect: ((Tab) -> Void)?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(thumb)
        for c in cells {
            addSubview(c)
            c.onClick = { [weak self] in self?.onSelect?(c.tab) }
        }
        select(.memory, animated: false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 62) }

    private func frame(_ i: Int) -> NSRect {
        let w = (bounds.width - 4 - 6) / 4
        return NSRect(x: 2 + CGFloat(i) * (w + 2), y: 2, width: w, height: bounds.height - 4)
    }

    override func layout() {
        super.layout()
        for (i, c) in cells.enumerated() { c.frame = frame(i) }
        thumb.frame = frame(selected.rawValue)
    }

    func select(_ t: Tab, animated: Bool) {
        selected = t
        for c in cells { c.selected = c.tab == t }
        guard bounds.width > 0 else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.7, 0.2, 1)
                thumb.animator().frame = frame(t.rawValue)
            }
        } else { thumb.frame = frame(t.rawValue) }
    }

    override func draw(_ r: NSRect) {
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
    }
}

// MARK: - Flat button

final class FlatButton: NSView {
    var onClick: (() -> Void)?
    var isOn = false { didSet { restyle(); needsDisplay = true } }
    private var hover = false { didSet { restyle(); needsDisplay = true } }
    private let icon: NSImageView?, text: NSTextField?
    private let normal: NSColor

    init(symbol name: String?, title: String? = nil, tint: NSColor = .secondaryLabelColor, tip: String? = nil) {
        normal = tint
        icon = name.map { iconView($0, 12, tint: tint, box: 15) }
        text = title.map { label($0, 12, .regular, tint) }
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = tip
        let views: [NSView] = (icon.map { [$0] } ?? []) + (text.map { [$0] } ?? [])
        pin(stack(.horizontal, views, spacing: 6, insets: ins(5, 8)), to: self)
        setContentHuggingPriority(.required, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }

    func setSymbol(_ name: String) { icon?.image = symbol(name, 12) }

    private func restyle() {
        let c: NSColor = (hover || isOn) && normal == .secondaryLabelColor ? .labelColor : normal
        icon?.contentTintColor = c
        text?.textColor = c
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hover = true }
    override func mouseExited(with e: NSEvent) { hover = false }
    override func mouseDown(with e: NSEvent) {}
    override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { onClick?() } }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    override func draw(_ r: NSRect) {
        guard hover || isOn else { return }
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }
}
