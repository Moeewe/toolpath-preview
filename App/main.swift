import AppKit
import UniformTypeIdentifiers

/// Toolpath Preview: opens machine programs (double click, drag onto the Dock icon, File > Open) and
/// carries the Quick Look extensions for Finder.
///
/// Test mode without a window: `Toolpath Preview --render <file> <out.png> [width height] [layer]`
/// draws the viewer into a PNG and quits.

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var windows: [NSWindow] = []
    private var welcome: NSWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if self.windows.isEmpty { self.showWelcome() }
        }
        // at most once a day, only after a yes; shows what came in the welcome window
        Updates.shared.checkIfDue { [weak self] in self?.refreshWelcome() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls { open(u) }
    }

    func open(_ url: URL) {
        welcome?.close(); welcome = nil
        let viewer = ViewerView(frame: NSRect(x: 0, y: 0, width: 1100, height: 760))
        let w = NSWindow(contentRect: viewer.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.contentView = viewer
        w.title = url.lastPathComponent
        w.representedURL = url
        w.isReleasedWhenClosed = false
        w.setFrameAutosaveName("ToolpathPreview")
        if windows.count > 0, let last = windows.last { w.setFrameTopLeftPoint(NSPoint(x: last.frame.minX + 24, y: last.frame.maxY - 24)) } else { w.center() }
        windows.append(w)
        w.makeKeyAndOrderFront(nil)
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let d = try Document.load(url: url)
                DispatchQueue.main.async { viewer.document = d; w.makeFirstResponder(viewer.canvas) }
            } catch {
                DispatchQueue.main.async { viewer.canvas.message = error.localizedDescription }
            }
        }
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { for u in panel.urls { open(u) } }
    }

    @objc func showWelcomeWindow(_ sender: Any?) {
        if let w = welcome { w.makeKeyAndOrderFront(nil) } else { showWelcome() }
    }

    private func showWelcome() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 320), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Toolpath Preview"
        w.isReleasedWhenClosed = false
        welcome = w
        refreshWelcome()
        w.center()
        w.makeKeyAndOrderFront(nil)
    }

    private static let welcomeWidth: CGFloat = 560

    private func label(_ s: String, size: CGFloat = 13, bold: Bool = false, grey: Bool = false) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        if grey { l.textColor = .secondaryLabelColor }
        l.preferredMaxLayoutWidth = Self.welcomeWidth - 40
        return l
    }

    /// Fills the welcome window again (after the update answer came in or a message was clicked away).
    func refreshWelcome() {
        guard let w = welcome else { return }
        let text = NSTextField(wrappingLabelWithString: Lang.t(
            "Open a machine program (G-code, Weber .dxr, HP-GL .plt, KUKA .src, ABB .mod, URScript, APT/CL), G-code in a package (.gcode.3mf, .bgcode, .ufp, .gx), a 3D model (.3mf, Rhino .3dm) or a Grasshopper file (.gh, .ghx): use File › Open or drag it onto this window.\n\nIn Finder: select a file and press the space bar to see the preview. The file icons show the path, too. There is nothing else to set up: the app only has to be in the Applications folder and opened once.\n\nIn the preview and here: drag to turn, Option-drag to move, scroll to zoom, arrow keys to step through the layers (or program steps). T shows the top, F the front, I an angled view. C or the Centre button brings everything back into view, a double click resets the view.",
            "Öffne ein Maschinenprogramm (G-Code, Weber .dxr, HP-GL .plt, KUKA .src, ABB .mod, URScript, APT/CL), verpackten G-Code (.gcode.3mf, .bgcode, .ufp, .gx), ein 3D-Modell (.3mf, Rhino .3dm) oder eine Grasshopper-Datei (.gh, .ghx): über Ablage › Öffnen oder indem du die Datei auf dieses Fenster ziehst.\n\nIm Finder: Datei auswählen und die Leertaste drücken, dann erscheint die Vorschau. Auch die Dateisymbole zeigen den Pfad. Einrichten musst du sonst nichts: Die App muss nur im Ordner „Programme“ liegen und einmal geöffnet worden sein.\n\nIn der Vorschau und hier: Ziehen dreht, Ziehen mit gedrückter Wahltaste verschiebt, Scrollen zoomt, die Pfeiltasten blättern durch die Layer (oder Programmschritte). T zeigt von oben, F von vorne, I schräg. C oder der Knopf „Zentrieren“ holt alles wieder ins Bild, ein Doppelklick setzt die Ansicht zurück."))
        let button = NSButton(title: Lang.t("Open …", "Öffnen …"), target: self, action: #selector(openDocument(_:)))
        button.keyEquivalent = "\r"
        let formats = NSButton(title: Lang.t("Own formats …", "Eigene Formate …"), target: self, action: #selector(showFormats(_:)))
        let buttons = NSStackView(views: [button, formats])
        buttons.spacing = 10
        let status = NSTextField(wrappingLabelWithString: Self.formatStatus())
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: 11.5)
        text.preferredMaxLayoutWidth = Self.welcomeWidth - 40
        status.preferredMaxLayoutWidth = Self.welcomeWidth - 40
        let credit = NSTextField(labelWithString: Lang.t("Developed by Moritz Wesseler · PARAMETRIC Solutions, 2026", "Entwickelt von Moritz Wesseler · PARAMETRIC Solutions, 2026"))
        credit.textColor = .tertiaryLabelColor
        credit.font = .systemFont(ofSize: 11)
        let stack = NSStackView(views: updateViews() + [text, status, buttons, credit])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.widthAnchor.constraint(equalToConstant: Self.welcomeWidth).isActive = true
        w.contentView = stack
        w.setContentSize(NSSize(width: Self.welcomeWidth, height: stack.fittingSize.height))
    }

    /// Above the help text: the one question about the update check, a newer version, messages.
    private func updateViews() -> [NSView] {
        let u = Updates.shared
        var out: [NSView] = []
        func box(_ views: [NSView]) -> NSView {
            let s = NSStackView(views: views)
            s.orientation = .vertical
            s.alignment = .leading
            s.spacing = 6
            return s
        }
        func row(_ buttons: [NSButton]) -> NSStackView {
            let r = NSStackView(views: buttons)
            r.spacing = 8
            return r
        }
        if u.enabled == nil {
            let yes = NSButton(title: Lang.t("Yes, ask", "Ja, nachfragen"), target: self, action: #selector(updatesYes(_:)))
            let no = NSButton(title: Lang.t("No", "Nein"), target: self, action: #selector(updatesNo(_:)))
            out.append(box([
                label(Lang.t("New versions, messages and formats", "Neue Versionen, Nachrichten und Formate"), bold: true),
                label(Lang.t("May the app check parametricsolutions.de for news once a day? Only “ToolpathPreview” and the version number are sent, nothing about your files. Nothing is installed automatically. You can change this later in the Toolpath Preview menu.",
                             "Darf die App einmal am Tag bei parametricsolutions.de nach Neuigkeiten fragen? Dabei werden nur „ToolpathPreview“ und die Versionsnummer übertragen, nichts über deine Dateien. Installiert wird nichts automatisch. Du kannst das später im Menü „Toolpath Preview“ ändern."), size: 12, grey: true),
                row([yes, no]),
            ]))
        }
        if let up = u.update {
            var v: [NSView] = [label(Lang.t("Version \(up.version) is out (you have \(Updates.appVersion)).", "Version \(up.version) ist da (du hast \(Updates.appVersion))."), bold: true)]
            if let n = up.notes { v.append(label(n, size: 12, grey: true)) }
            if up.url != nil { v.append(row([NSButton(title: Lang.t("Download …", "Laden …"), target: self, action: #selector(downloadUpdate(_:)))])) }
            out.append(box(v))
        }
        for m in u.messages {
            var v: [NSView] = []
            if let t = Lang.t(m.title ?? "", m.titleDE ?? m.title ?? "").nilIfEmpty { v.append(label(t, bold: true)) }
            if let t = Lang.t(m.text ?? "", m.textDE ?? m.text ?? "").nilIfEmpty { v.append(label(t, size: 12)) }
            var buttons: [NSButton] = []
            if let s = m.url, URL(string: s) != nil {
                let b = NSButton(title: Lang.t(m.linkTitle ?? "Open …", m.linkTitleDE ?? m.linkTitle ?? "Öffnen …"), target: self, action: #selector(openMessageLink(_:)))
                b.identifier = NSUserInterfaceItemIdentifier(s)
                buttons.append(b)
            }
            let hide = NSButton(title: Lang.t("Hide", "Ausblenden"), target: self, action: #selector(hideMessage(_:)))
            hide.identifier = NSUserInterfaceItemIdentifier(m.id)
            buttons.append(hide)
            v.append(row(buttons))
            out.append(box(v))
        }
        if !out.isEmpty {
            let line = NSBox()
            line.boxType = .separator
            line.widthAnchor.constraint(equalToConstant: Self.welcomeWidth - 40).isActive = true
            out.append(line)
        }
        return out
    }

    @objc func updatesYes(_ sender: Any?) {
        Updates.shared.enabled = true
        refreshWelcome()
        Updates.shared.fetch { [weak self] _, _ in self?.refreshWelcome() }
    }

    @objc func updatesNo(_ sender: Any?) {
        Updates.shared.enabled = false
        refreshWelcome()
    }

    @objc func toggleUpdates(_ sender: NSMenuItem) {
        let on = Updates.shared.enabled != true
        Updates.shared.enabled = on
        sender.state = on ? .on : .off
        if on { Updates.shared.fetch { [weak self] _, _ in self?.refreshWelcome() } } else { refreshWelcome() }
    }

    @objc func downloadUpdate(_ sender: Any?) {
        if let url = Updates.shared.status?.downloadURL.flatMap(URL.init(string:)) { NSWorkspace.shared.open(url) }
    }

    @objc func openMessageLink(_ sender: NSButton) {
        // only web links from a message, never files or other schemes
        if let s = sender.identifier?.rawValue, let url = URL(string: s), url.scheme == "https" { NSWorkspace.shared.open(url) }
    }

    @objc func hideMessage(_ sender: NSButton) {
        if let id = sender.identifier?.rawValue { Updates.shared.dismiss(id) }
        refreshWelcome()
    }

    /// "Check for Updates …": asks now, also without the daily check, and always says what came out.
    @objc func checkForUpdates(_ sender: Any?) {
        Updates.shared.fetch { ok, why in
            let a = NSAlert()
            if !ok {
                a.messageText = Lang.t("The update server could not be reached.", "Der Update-Server war nicht zu erreichen.")
                a.informativeText = why ?? ""
                a.runModal()
                return
            }
            let s = Updates.shared.status
            if let v = s?.version, Updates.compare(v, Updates.appVersion) > 0 {
                a.messageText = Lang.t("Version \(v) is out.", "Version \(v) ist da.")
                a.informativeText = Lang.t("You have \(Updates.appVersion). ", "Du hast \(Updates.appVersion). ") + Lang.t(s?.notes ?? "", s?.notesDE ?? s?.notes ?? "")
                a.addButton(withTitle: Lang.t("Download …", "Laden …"))
                a.addButton(withTitle: Lang.t("Later", "Später"))
                if a.runModal() == .alertFirstButtonReturn { self.downloadUpdate(nil) }
            } else {
                a.messageText = Lang.t("You have the newest version.", "Du hast die neueste Version.")
                a.informativeText = "Toolpath Preview \(Updates.appVersion)"
                a.runModal()
            }
            self.refreshWelcome()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.item(withTag: 77)?.state = Updates.shared.enabled == true ? .on : .off
    }

    /// One line on the own formats: which are there, which have a mistake (full text, never cut).
    static func formatStatus() -> String {
        let l = CustomFormat.all()
        var s: String
        if l.formats.isEmpty {
            s = Lang.t("Own formats: none yet. Describe a file format in a small JSON file and the preview reads it, no programming needed.",
                       "Eigene Formate: noch keine. Beschreibe ein Dateiformat in einer kleinen JSON-Datei, dann liest die Vorschau es, ganz ohne Programmieren.")
        } else {
            s = Lang.t("Own formats: ", "Eigene Formate: ") + l.formats.map { $0.name + " (." + $0.extensions.joined(separator: ", .") + ")" }.joined(separator: " · ")
        }
        for (file, why) in l.problems { s += "\n" + Lang.t("Not read: ", "Nicht gelesen: ") + file + ": " + why }
        let server = CustomFormat.all(in: CustomFormat.serverFolder).formats
        if !server.isEmpty {
            s += "\n" + Lang.t("From the server: ", "Vom Server: ") + server.map { $0.name + " (." + $0.extensions.joined(separator: ", .") + ")" }.joined(separator: " · ")
        }
        return s
    }

    /// Makes the formats folder with the examples (only if it has no format yet) and shows it in Finder.
    @objc func showFormats(_ sender: Any?) {
        let fm = FileManager.default
        let dir = CustomFormat.folder
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let has = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).contains { $0.lowercased().hasSuffix(".json") }
            if !has, let res = Bundle.main.resourceURL {
                let ex = res.appendingPathComponent("formats")
                for f in (try? fm.contentsOfDirectory(at: ex, includingPropertiesForKeys: nil)) ?? [] {
                    try? fm.copyItem(at: f, to: dir.appendingPathComponent(f.lastPathComponent))
                }
                try? fm.copyItem(at: res.appendingPathComponent("tower.tpdemo"), to: dir.appendingPathComponent("tower.tpdemo"))
            }
            let readme = dir.appendingPathComponent(Lang.t("READ ME.txt", "LIES MICH.txt"))
            if !fm.fileExists(atPath: readme.path) { try Self.readme.write(to: readme, atomically: true, encoding: .utf8) }
            NSWorkspace.shared.activateFileViewerSelecting([readme])
        } catch {
            let a = NSAlert()
            a.messageText = Lang.t("The formats folder could not be made.", "Der Formate-Ordner ließ sich nicht anlegen.")
            a.informativeText = dir.path + "\n" + error.localizedDescription
            a.runModal()
        }
    }

    static let readme = Lang.t("""
    Own formats for Toolpath Preview
    ================================

    Each .json file in this folder describes one file format. The preview (space bar in Finder), the app and
    the Finder icons read it at once; nothing to build, no restart. Full description: FORMATS.md on
    https://github.com/Moeewe/toolpath-preview

    Two ways:

    1. Your files are a known language with an own file ending (a G-code dialect saved as .prn):
       { "name": "My printer", "extensions": ["prn"], "reader": "gcode" }
       Readers: gcode, hpgl, krl, rapid, urscript, apt.

    2. Your files have their own syntax: one regular expression per kind of line, with named groups
       x, y, z (a missing one keeps its last value), f (feed) and e (extrusion). See
       "Example robot format.json" and try it: select tower.tpdemo and press the space bar.

    Keys: name, extensions, reader, process (print, cut, plot, robot), units (factor to mm),
    feedUnit (mm/min, mm/s, m/min), comment (line comments, e.g. [";", "//"]), relative,
    caseInsensitive, layer (line that starts a layer, group n numbers it), workOn / workOff
    (lines that switch extruding or cutting on and off), moves (match, work, relative).

    An own format comes before the built-in readers, also for endings like .nc.
    Open the app to see which formats were read and what is wrong with the others.
    """, """
    Eigene Formate für Toolpath Preview
    ===================================

    Jede .json-Datei in diesem Ordner beschreibt ein Dateiformat. Die Vorschau (Leertaste im Finder), die App
    und die Finder-Symbole lesen es sofort; nichts zu bauen, kein Neustart. Ausführlich: FORMATS.de.md auf
    https://github.com/Moeewe/toolpath-preview

    Zwei Wege:

    1. Deine Dateien sind eine bekannte Sprache mit eigener Endung (ein G-Code-Dialekt als .prn):
       { "name": "Mein Drucker", "extensions": ["prn"], "reader": "gcode" }
       Leser: gcode, hpgl, krl, rapid, urscript, apt.

    2. Deine Dateien haben eine eigene Schreibweise: je Zeilenart ein regulärer Ausdruck mit den benannten
       Gruppen x, y, z (fehlt eine, bleibt der letzte Wert), f (Vorschub) und e (Extrusion). Siehe
       "Example robot format.json" und ausprobieren: tower.tpdemo auswählen und Leertaste drücken.

    Schlüssel: name, extensions, reader, process (print, cut, plot, robot), units (Faktor zu mm),
    feedUnit (mm/min, mm/s, m/min), comment (Zeilenkommentare, z. B. [";", "//"]), relative,
    caseInsensitive, layer (Zeile, die einen Layer beginnt, Gruppe n nummeriert ihn), workOn / workOff
    (Zeilen, die Extrudieren oder Schneiden ein- und ausschalten), moves (match, work, relative).

    Ein eigenes Format geht vor die eingebauten Leser, auch bei Endungen wie .nc.
    Die App zeigt beim Öffnen, welche Formate gelesen wurden und was an den anderen nicht stimmt.
    """)

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: Lang.t("About Toolpath Preview", "Über Toolpath Preview"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: Lang.t("Check for Updates …", "Nach Updates suchen …"), action: #selector(checkForUpdates(_:)), keyEquivalent: "")
        let auto = appMenu.addItem(withTitle: Lang.t("Ask for Updates and Messages Daily", "Täglich nach Updates und Nachrichten fragen"), action: #selector(toggleUpdates(_:)), keyEquivalent: "")
        auto.tag = 77
        appMenu.delegate = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: Lang.t("Hide", "Ausblenden"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: Lang.t("Quit", "Beenden"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let fileItem = NSMenuItem()
        main.addItem(fileItem)
        let fileMenu = NSMenu(title: Lang.t("File", "Ablage"))
        fileMenu.addItem(withTitle: Lang.t("Open …", "Öffnen …"), action: #selector(openDocument(_:)), keyEquivalent: "o")
        fileMenu.addItem(withTitle: Lang.t("Own Formats …", "Eigene Formate …"), action: #selector(showFormats(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: Lang.t("Close", "Schließen"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        let winItem = NSMenuItem()
        main.addItem(winItem)
        let winMenu = NSMenu(title: Lang.t("Window", "Fenster"))
        winMenu.addItem(withTitle: Lang.t("Welcome", "Willkommen"), action: #selector(showWelcomeWindow(_:)), keyEquivalent: "")
        winMenu.addItem(withTitle: Lang.t("Minimize", "Im Dock ablegen"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = winMenu
        NSApp.windowsMenu = winMenu
        NSApp.mainMenu = main
    }
}

let args = Array(CommandLine.arguments.dropFirst())
if let i = args.firstIndex(of: "--render") {
    _ = NSApplication.shared
    exit(renderToFile(Array(args[(i + 1)...])))
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
