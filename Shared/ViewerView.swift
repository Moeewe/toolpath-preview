import AppKit

/// The drawing: drag to turn, right-drag or Option-drag to move, scroll or pinch to zoom (towards the
/// pointer), C or the Centre button to bring everything back into view, double click to reset,
/// arrow keys for the layers, T / F / I for top, front and iso view.
/// Shows a machine program, a Rhino model or a Grasshopper canvas (that one only moves and zooms).
final class CanvasView: NSView {
    var program: Toolpath? { didSet { camera = .iso; needsDisplay = true } }
    var model: Model3D? { didSet { camera = .iso; needsDisplay = true } }
    var graph: GhGraph? { didSet { camera = .iso; needsDisplay = true } }
    var camera = Camera.iso { didSet { needsDisplay = true } }
    var upToLayer = Int.max { didSet { needsDisplay = true } }
    var showTravel = true { didSet { needsDisplay = true } }
    var showInfo = true { didSet { needsDisplay = true } }
    var onLayerStep: ((Int) -> Void)?
    var message: String? { didSet { needsDisplay = true } }

    private let raster = Renderer.RasterCache()
    private var interacting = false
    private var settle: Timer?

    /// Marks a turn, move or zoom: the model draws coarser until the hand rests for a moment.
    private func moving() {
        guard model != nil else { return }
        interacting = true
        settle?.invalidate()
        settle = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
            self?.interacting = false
            self?.needsDisplay = true
        }
    }

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let dark = isDark
        ctx.setFillColor(dark ? CGColor(red: 0.11, green: 0.12, blue: 0.13, alpha: 1) : CGColor(red: 0.975, green: 0.975, blue: 0.97, alpha: 1))
        ctx.fill(bounds)
        if let g = graph {
            Renderer.draw(g, in: ctx, rect: bounds, camera: camera, dark: dark)
            if showInfo { drawText(graphLines(g), at: CGPoint(x: 14, y: bounds.maxY - 12)) }
            return
        }
        if let m = model {
            // while turning or zooming: half the pixels, full sharpness again a moment after
            let full = window?.backingScaleFactor ?? 2
            if !m.isEmpty { Renderer.draw(m, in: ctx, rect: bounds, camera: camera, dark: dark, pixelScale: interacting ? min(1, full) : full, cache: raster) }
            if showInfo { drawText(modelLines(m), at: CGPoint(x: 14, y: bounds.maxY - 12)) }
            return
        }
        guard let p = program else {
            drawText([(message ?? Lang.t("Reading …", "Lese …"), true, nil)], at: CGPoint(x: 16, y: bounds.maxY - 16))
            return
        }
        var o = DrawOptions()
        o.upToLayer = upToLayer
        o.showTravel = showTravel
        o.dark = dark
        o.lineWidth = 1.1
        if p.segmentCount == 0 {
            var l: [(String, Bool, NSColor?)] = [(Lang.t("No moves found in this file.", "Keine Bewegungen in dieser Datei gefunden."), true, nil)]
            if let f = p.customFormat {
                l.append((Lang.t("Read with your own format \u{201C}\(f)\u{201D}: no pattern in \u{201C}moves\u{201D} matched a line. Check the patterns in the formats folder.",
                                 "Gelesen mit deinem eigenen Format \u{201E}\(f)\u{201C}: kein Muster in \u{201E}moves\u{201C} passte auf eine Zeile. Die Muster im Formate-Ordner prüfen."), false, .systemOrange))
            }
            drawText(l, at: CGPoint(x: 16, y: bounds.maxY - 16))
            return
        }
        Renderer.draw(p, in: ctx, rect: bounds, camera: camera, options: o)
        if showInfo { drawText(infoLines(p), at: CGPoint(x: 14, y: bounds.maxY - 12)) }
    }

    private func infoLines(_ p: Toolpath) -> [(String, Bool, NSColor?)] {
        var l: [(String, Bool, NSColor?)] = []
        l.append((p.name, true, nil))
        var kind = p.format
        if p.customFormat != nil { kind += Lang.t(" (own format)", " (eigenes Format)") }
        if !p.machine.isEmpty { kind += " · " + p.machine }
        let layers = p.headerLayers ?? p.layerCount
        kind += " · " + Fmt.n(Double(p.moves), 0) + Lang.t(" moves", " Bewegungen")
        if !p.stepMode { kind += " · " + Fmt.n(Double(layers), 0) + Lang.t(" layers", " Layer") }
        l.append((kind, false, nil))
        let s = p.maxP - p.minP
        l.append((Lang.t("Size ", "Größe ") + Fmt.n(Double(s.x), 0) + " × " + Fmt.n(Double(s.y), 0) + " × " + Fmt.n(Double(s.z), 0) + " mm · Z " + Fmt.n(Double(p.minP.z), 1) + " – " + Fmt.n(Double(p.maxP.z), 1) + " mm", false, nil))
        let work: String
        switch p.process {
        case .print: work = Lang.t("Print ", "Druck ")
        case .cut: work = Lang.t("Cut ", "Schnitt ")
        case .plot: work = Lang.t("Pen down ", "Stift unten ")
        case .robot: work = Lang.t("Linear moves ", "Linearbewegungen ")
        }
        var t = work + Fmt.length(p.printLength) + " · " + Lang.t("Travel ", "Leerweg ") + Fmt.length(p.travelLength)
        if let f = p.fileSeconds { t += " · " + Lang.t("Time ", "Zeit ") + Fmt.time(f) + Lang.t(" (file)", " (Datei)") }
        else if p.seconds > 1 { t += " · " + Lang.t("Time about ", "Zeit etwa ") + Fmt.time(p.seconds) }
        l.append((t, false, nil))
        var temps: [String] = []
        if let n = p.nozzleTemp { temps.append(Lang.t("Nozzle ", "Düse ") + Fmt.n(n, 0) + " °C") }
        if let b = p.bedTemp { temps.append(Lang.t("Bed ", "Bett ") + Fmt.n(b, 0) + " °C") }
        if let f = p.fan { temps.append(Lang.t("Fan ", "Lüfter ") + Fmt.n(f, 0)) }
        if let s = p.spindle { temps.append(Lang.t("Spindle ", "Spindel ") + Fmt.n(s, 0) + " 1/min") }
        if !p.tools.isEmpty { temps.append((p.process == .plot ? Lang.t("Pens ", "Stifte ") : Lang.t("Tools ", "Werkzeuge ")) + p.tools.sorted().map(String.init).joined(separator: ", ")) }
        if !temps.isEmpty { l.append((temps.joined(separator: " · "), false, nil)) }
        if p.unresolved > 0 { l.append((Fmt.n(Double(p.unresolved), 0) + Lang.t(" moves go to points that are not in this file (not shown).", " Bewegungen gehen zu Punkten, die nicht in dieser Datei stehen (nicht gezeigt)."), false, .systemOrange)) }
        if p.tilted { l.append((Lang.t("Tilted tool (A B C): shown is the tool tip.", "Gekipptes Werkzeug (A B C): gezeigt ist die Werkzeugspitze."), false, .systemOrange)) }
        if p.badNumbers > 0 { l.append((Fmt.n(Double(p.badNumbers), 0) + Lang.t(" values are not numbers (NaN): do not run this file.", " Werte sind keine Zahlen (NaN): Datei nicht abfahren."), false, .systemRed)) }
        if p.belowZero > 0 { l.append((Fmt.n(Double(p.belowZero), 0) + Lang.t(" print moves below Z 0.", " Druckbewegungen unter Z 0."), false, .systemRed)) }
        for w in p.weberProblems { l.append(("Weber: " + w, false, .systemRed)) }
        if p.printMoves == 0 && p.process == .print { l.append((Lang.t("No move extrudes material.", "Keine Bewegung fördert Material."), false, .systemOrange)) }
        return l
    }

    private func modelLines(_ m: Model3D) -> [(String, Bool, NSColor?)] {
        var l: [(String, Bool, NSColor?)] = [(m.name, true, nil)]
        var kind = m.format + " · " + m.detail
        if !m.units.isEmpty { kind += " · " + m.units }
        l.append((kind, false, nil))
        let s = m.maxP - m.minP
        if !m.isEmpty {
            let u = m.units.isEmpty ? "" : " " + m.units
            l.append((Lang.t("Size ", "Größe ") + Fmt.n(Double(s.x), 1) + " × " + Fmt.n(Double(s.y), 1) + " × " + Fmt.n(Double(s.z), 1) + u, false, nil))
        }
        // (key, English one, English many, German one, German many)
        let names: [(String, String, String, String, String)] = [
            ("brep", "polysurface", "polysurfaces", "Flächenverband", "Flächenverbände"),
            ("brepWire", "polysurface (edges only, saved without render meshes)", "polysurfaces (edges only, saved without render meshes)",
             "Flächenverband (nur Kanten, ohne Render-Netze gespeichert)", "Flächenverbände (nur Kanten, ohne Render-Netze gespeichert)"),
            ("extrusion", "extrusion", "extrusions", "Extrusion", "Extrusionen"), ("mesh", "mesh", "meshes", "Netz", "Netze"),
            ("surface", "surface", "surfaces", "Fläche", "Flächen"), ("curve", "curve", "curves", "Kurve", "Kurven"),
            ("point", "point", "points", "Punkt", "Punkte"), ("pointcloud", "point cloud", "point clouds", "Punktwolke", "Punktwolken"),
            ("block", "block", "blocks", "Block", "Blöcke")]
        func counted(_ n: Int, _ en1: String, _ en: String, _ de1: String, _ de: String) -> String {
            Fmt.n(Double(n), 0) + " " + (n == 1 ? Lang.t(en1, de1) : Lang.t(en, de))
        }
        let shown = names.compactMap { k, en1, en, de1, de in m.shown[k].map { counted($0, en1, en, de1, de) } }
        if !shown.isEmpty { l.append((shown.joined(separator: " · "), false, nil)) }
        var missing: [String] = []
        let other: [(String, String, String, String, String)] = [
            ("textdot", "text dot", "text dots", "Textpunkt", "Textpunkte"), ("hatch", "hatch", "hatches", "Schraffur", "Schraffuren"),
            ("block", "block without definition", "blocks without definition", "Block ohne Definition", "Blöcke ohne Definition"),
            ("other", "other object (SubD, text, dimension …)", "other objects (SubD, text, dimensions …)", "anderes Objekt (SubD, Text, Maß …)", "andere Objekte (SubD, Text, Maße …)")]
        for (k, en1, en, de1, de) in other { if let n = m.notShown[k] { missing.append(counted(n, en1, en, de1, de)) } }
        if !missing.isEmpty { l.append((Lang.t("Not shown: ", "Nicht gezeigt: ") + missing.joined(separator: " · "), false, .secondaryLabelColor)) }
        if m.hiddenObjects > 0 { l.append((Fmt.n(Double(m.hiddenObjects), 0) + (m.hiddenObjects == 1 ? Lang.t(" hidden object or object on a hidden layer.", " ausgeblendetes Objekt oder Objekt auf einem ausgeblendeten Layer.") : Lang.t(" hidden objects or objects on hidden layers.", " ausgeblendete Objekte oder Objekte auf ausgeblendeten Layern.")), false, .secondaryLabelColor)) }
        if m.truncated { l.append((Lang.t("Very large file: only the first part is shown.", "Sehr große Datei: nur der erste Teil ist gezeigt."), false, .systemOrange)) }
        if m.isEmpty { l.append((Lang.t("Nothing to draw in this file.", "In dieser Datei ist nichts zu zeichnen."), false, .systemOrange)) }
        return l
    }

    private func graphLines(_ g: GhGraph) -> [(String, Bool, NSColor?)] {
        var l: [(String, Bool, NSColor?)] = [(g.name, true, nil)]
        var kind = g.format
        if !g.saved.isEmpty { kind += " · " + Lang.t("saved with ", "gespeichert mit ") + g.saved }
        l.append((kind, false, nil))
        func count(_ n: Int, _ en1: String, _ en: String, _ de1: String, _ de: String) -> String {
            Fmt.n(Double(n), 0) + " " + (n == 1 ? Lang.t(en1, de1) : Lang.t(en, de))
        }
        l.append((count(g.components, "component", "components", "Komponente", "Komponenten") + " · "
                  + count(g.params, "parameter", "parameters", "Parameter", "Parameter") + " · "
                  + count(g.wires.count, "wire", "wires", "Verbindung", "Verbindungen"), false, nil))
        if !g.plugins.isEmpty { l.append((Lang.t("Plug-ins: ", "Plug-ins: ") + g.plugins.joined(separator: ", "), false, nil)) }
        return l
    }

    private func drawText(_ lines: [(String, Bool, NSColor?)], at origin: CGPoint) {
        let texts = lines.map { (s, bold, color) -> NSAttributedString in
            let font = bold ? NSFont.systemFont(ofSize: 13, weight: .semibold) : NSFont.systemFont(ofSize: 11.5)
            return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color ?? (bold ? NSColor.labelColor : NSColor.secondaryLabelColor)])
        }
        // a quiet plate in the background colour keeps the lines readable over the drawing
        if model != nil || graph != nil, let ctx = NSGraphicsContext.current?.cgContext {
            let w = texts.map { $0.size().width }.max() ?? 0
            let h = texts.reduce(0) { $0 + $1.size().height + 2 }
            let plate = CGRect(x: origin.x - 6, y: origin.y - h - 5, width: w + 12, height: h + 9)
            ctx.setFillColor(isDark ? CGColor(red: 0.11, green: 0.12, blue: 0.13, alpha: 0.85) : CGColor(red: 0.975, green: 0.975, blue: 0.97, alpha: 0.85))
            ctx.addPath(CGPath(roundedRect: plate, cornerWidth: 5, cornerHeight: 5, transform: nil))
            ctx.fillPath()
        }
        var y = origin.y
        for a in texts {
            y -= a.size().height + 2
            a.draw(at: CGPoint(x: origin.x, y: y))
        }
    }

    // MARK: interaction

    private var lastDrag = CGPoint.zero

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        lastDrag = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2 { camera = graph == nil ? .iso : Camera() }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let d = CGPoint(x: pt.x - lastDrag.x, y: pt.y - lastDrag.y)
        lastDrag = pt
        moving()
        if graph != nil || event.modifierFlags.contains(.option) || event.modifierFlags.contains(.shift) { pan(d); return }
        var c = camera
        c.yaw -= Double(d.x) * 0.01
        c.pitch = min(.pi / 2, max(-0.2, c.pitch - Double(d.y) * 0.01))
        camera = c
    }

    override func rightMouseDown(with event: NSEvent) { lastDrag = convert(event.locationInWindow, from: nil) }
    override func rightMouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        pan(CGPoint(x: pt.x - lastDrag.x, y: pt.y - lastDrag.y))
        lastDrag = pt
    }

    private func pan(_ d: CGPoint) {
        moving()
        var c = camera
        c.pan = CGPoint(x: c.pan.x + d.x, y: c.pan.y + d.y)
        camera = kept(c)
    }

    override func scrollWheel(with event: NSEvent) {
        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.1
        zoom(by: exp(Double(dy)), at: convert(event.locationInWindow, from: nil))
    }

    override func magnify(with event: NSEvent) { zoom(by: 1 + Double(event.magnification), at: convert(event.locationInWindow, from: nil)) }

    /// Zooms so the point under the pointer stays where it is.
    private func zoom(by f: Double, at p: CGPoint) {
        moving()
        var c = camera
        let z = min(200, max(0.05, c.zoom * f))
        let k = CGFloat(z / c.zoom)
        c.zoom = z
        c.pan = CGPoint(x: c.pan.x * k + (bounds.midX - p.x) * (k - 1), y: c.pan.y * k + (bounds.midY - p.y) * (k - 1))
        camera = kept(c)
    }

    /// Everything back in view, the direction of view stays.
    func centre() {
        var c = camera
        c.zoom = 1
        c.pan = .zero
        camera = c
    }

    /// The drawing may be moved away, but never so far that none of it is left in the window.
    private func kept(_ c: Camera) -> Camera {
        guard let box = screenBox(c), bounds.width > 0 else { return c }
        var c = c
        let keep: CGFloat = 60
        let minX = bounds.minX + min(keep, box.width) - box.maxX, maxX = bounds.maxX - min(keep, box.width) - box.minX
        let minY = bounds.minY + min(keep, box.height) - box.maxY, maxY = bounds.maxY - min(keep, box.height) - box.minY
        if minX > 0 { c.pan.x += minX } else if maxX < 0 { c.pan.x += maxX }
        if minY > 0 { c.pan.y += minY } else if maxY < 0 { c.pan.y += maxY }
        return c
    }

    /// Where the content lies on screen with camera c.
    private func screenBox(_ c: Camera) -> CGRect? {
        if let g = graph { return Renderer.Flat(g.bounds, c, bounds).r(g.bounds) }
        let lohi: (SIMD3<Float>, SIMD3<Float>)
        if let m = model, !m.isEmpty { lohi = (m.minP, m.maxP) } else if let p = program, p.segmentCount > 0 { lohi = (p.minP, p.maxP) } else { return nil }
        let proj = Renderer.Projection(lo: lohi.0, hi: lohi.1, c, bounds)
        var r = CGRect.null
        for i in 0..<8 {
            let q = SIMD3<Float>(i & 1 == 0 ? lohi.0.x : lohi.1.x, i & 2 == 0 ? lohi.0.y : lohi.1.y, i & 4 == 0 ? lohi.0.z : lohi.1.z)
            let p = proj.point(q)
            r = r.union(CGRect(origin: p, size: .zero))
        }
        return r
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "t" where graph == nil: camera = .top
        case "f" where graph == nil: camera = .front
        case "i" where graph == nil: camera = .iso
        case "c", "0", "z": centre()
        default:
            switch event.keyCode {
            case 115: centre()                  // Home
            case 126, 124: onLayerStep?(1)     // up, right
            case 125, 123: onLayerStep?(-1)    // down, left
            default: super.keyDown(with: event)
            }
        }
    }
}

/// Canvas with a layer slider and a travel switch underneath.
final class ViewerView: NSView {
    let canvas = CanvasView()
    private let slider = NSSlider(value: 1, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let label = NSTextField(labelWithString: "")
    private let travel = NSButton(checkboxWithTitle: Lang.t("Travel", "Leerwege"), target: nil, action: nil)
    private let centreButton = NSButton(title: Lang.t("Centre", "Zentrieren"), target: nil, action: nil)
    private let bar = NSVisualEffectView()

    /// Any file: machine program, Rhino model or Grasshopper canvas.
    var document: Document? {
        didSet {
            switch document {
            case .toolpath(let p)?: program = p
            case .model(let m)?: program = nil; canvas.graph = nil; canvas.model = m; setProgramControls(false)
            case .graph(let g)?: program = nil; canvas.model = nil; canvas.graph = g; setProgramControls(false)
            case nil: program = nil
            }
        }
    }

    private func setProgramControls(_ on: Bool) {
        slider.isHidden = !on
        travel.isHidden = !on
        label.isHidden = !on
    }

    var program: Toolpath? {
        didSet {
            canvas.program = program
            if program != nil { canvas.model = nil; canvas.graph = nil; setProgramControls(true) }
            let n = max((program?.layerCount ?? 1) - 1, 0)
            slider.minValue = 0
            slider.maxValue = Double(max(n, 1))
            slider.doubleValue = Double(n)
            slider.isEnabled = n > 0
            if n > 0 { slider.numberOfTickMarks = 0; slider.allowsTickMarkValuesOnly = false }
            layerChanged()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        bar.material = .headerView
        bar.blendingMode = .withinWindow
        for v in [canvas, bar] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        for v in [slider, label, travel, centreButton] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; bar.addSubview(v) }
        centreButton.bezelStyle = .rounded
        centreButton.controlSize = .small
        centreButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        centreButton.target = self
        centreButton.action = #selector(centreClicked)
        centreButton.toolTip = Lang.t("Bring the whole drawing back into view (C)", "Alles wieder ins Bild holen (C)")
        slider.target = self
        slider.action = #selector(sliderMoved)
        slider.isContinuous = true
        travel.state = .on
        travel.target = self
        travel.action = #selector(travelToggled)
        label.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: trailingAnchor),
            canvas.topAnchor.constraint(equalTo: topAnchor),
            canvas.bottomAnchor.constraint(equalTo: bar.topAnchor),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor),
            bar.heightAnchor.constraint(equalToConstant: 36),
            label.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12),
            label.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            label.widthAnchor.constraint(greaterThanOrEqualToConstant: 170),
            slider.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 10),
            slider.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            travel.leadingAnchor.constraint(equalTo: slider.trailingAnchor, constant: 12),
            travel.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            centreButton.leadingAnchor.constraint(equalTo: travel.trailingAnchor, constant: 12),
            centreButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12),
            centreButton.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
        ])
        canvas.onLayerStep = { [weak self] d in
            guard let self = self else { return }
            self.slider.doubleValue = min(self.slider.maxValue, max(0, self.slider.doubleValue.rounded() + Double(d)))
            self.layerChanged()
        }
        layerChanged()
    }

    @objc private func sliderMoved() { layerChanged() }
    @objc private func centreClicked() { canvas.centre(); window?.makeFirstResponder(canvas) }
    @objc private func travelToggled() { canvas.showTravel = travel.state == .on }

    private func layerChanged() {
        guard let p = program, p.layerCount > 0 else { label.stringValue = ""; return }
        let l = Int(slider.doubleValue.rounded())
        let last = p.layerCount - 1
        canvas.upToLayer = l >= last ? Int.max : l
        let z = l < p.layerTop.count ? Double(p.layerTop[l]) : 0
        if p.stepMode {
            label.stringValue = Lang.t("Program ", "Programm ") + "\(Int((Double(l + 1) / Double(p.layerCount) * 100).rounded())) % · Z " + Fmt.n(z, 1) + " mm"
        } else {
            label.stringValue = "Layer \(l + 1) / \(p.layerCount) · Z " + Fmt.n(z, 1) + " mm"
        }
    }
}
