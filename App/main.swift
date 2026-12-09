import AppKit
import UniformTypeIdentifiers

/// Toolpath Preview: opens machine programs (double click, drag onto the Dock icon, File > Open) and
/// carries the Quick Look extensions for Finder.
///
/// Test mode without a window: `Toolpath Preview --render <file> <out.png> [width height] [layer]`
/// draws the viewer into a PNG and quits.

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windows: [NSWindow] = []
    private var welcome: NSWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if self.windows.isEmpty { self.showWelcome() }
        }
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

    private func showWelcome() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 260), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Toolpath Preview"
        w.isReleasedWhenClosed = false
        let text = NSTextField(wrappingLabelWithString: Lang.t(
            "Open a machine program (G-code, Weber .dxr, HP-GL .plt, KUKA .src, ABB .mod, URScript, APT/CL), a Rhino model (.3dm) or a Grasshopper file (.gh, .ghx): File > Open, or drag it onto this app.\n\nIn Finder: select the file and press the space bar for a preview. The file icons show the path. Nothing else to set up: this app only has to be in Applications and opened once.\n\nIn the preview and here: drag to turn, Option-drag to move, scroll to zoom, arrow keys for the layers (or the program steps), T top, F front, I iso, C or the Centre button brings everything back into view, double click resets.",
            "Öffne ein Maschinenprogramm (G-Code, Weber .dxr, HP-GL .plt, KUKA .src, ABB .mod, URScript, APT/CL), ein Rhino-Modell (.3dm) oder eine Grasshopper-Datei (.gh, .ghx): Ablage > Öffnen oder auf dieses Programm ziehen.\n\nIm Finder: Datei auswählen und Leertaste drücken, dann kommt die Vorschau. Die Dateisymbole zeigen den Pfad. Sonst ist nichts einzurichten: das Programm muss nur in „Programme“ liegen und einmal geöffnet sein.\n\nIn der Vorschau und hier: ziehen dreht, mit Wahltaste verschieben, scrollen zoomt, Pfeiltasten für die Layer (oder Programmschritte), T oben, F vorne, I schräg, C oder der Knopf „Zentrieren“ holt alles wieder ins Bild, Doppelklick setzt zurück."))
        let button = NSButton(title: Lang.t("Open …", "Öffnen …"), target: self, action: #selector(openDocument(_:)))
        button.keyEquivalent = "\r"
        let stack = NSStackView(views: [text, button])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        w.contentView = stack
        w.center()
        w.makeKeyAndOrderFront(nil)
        welcome = w
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: Lang.t("About Toolpath Preview", "Über Toolpath Preview"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: Lang.t("Hide", "Ausblenden"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: Lang.t("Quit", "Beenden"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let fileItem = NSMenuItem()
        main.addItem(fileItem)
        let fileMenu = NSMenu(title: Lang.t("File", "Ablage"))
        fileMenu.addItem(withTitle: Lang.t("Open …", "Öffnen …"), action: #selector(openDocument(_:)), keyEquivalent: "o")
        fileMenu.addItem(withTitle: Lang.t("Close", "Schließen"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        let winItem = NSMenuItem()
        main.addItem(winItem)
        let winMenu = NSMenu(title: Lang.t("Window", "Fenster"))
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
