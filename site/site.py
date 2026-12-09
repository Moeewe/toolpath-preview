"""Website of Toolpath Preview (GitHub Pages). Built with the website-system generator (a separate tool):

    python3 <website-system>/build.py site --check     (output in ../docs)

Facts on this page come from the code (Shared/*Reader.swift) and from measurements noted beside them.
"""
from wsys import btn, hero, section, head, steps, stats, table, faq_html, callout, ticks

VERSION = "1.3.0"
REPO = "https://github.com/Moeewe/toolpath-preview"
DOWNLOAD = REPO + "/releases/latest/download/Toolpath-Preview.dmg"
# page on parametricsolutions.de (WordPress + TranslatePress, German at /de/toolpath-preview/); the fragment is
# written to ../docs/wordpress and copied to parametricsolutions/ (see AGENTS.md). Images go to the media library
# in December 2026, so they live under WP_UPLOADS.
WP_PAGE = "https://parametricsolutions.de/toolpath-preview/"
WP_UPLOADS = "https://parametricsolutions.de/wp-content/uploads/2026/12/"

CONFIG = dict(
    name="Toolpath Preview",
    base_url="https://moeewe.github.io/toolpath-preview/",
    default_lang="de",
    langs={"de": dict(label="DE", name="Deutsch", locale="de_DE", wp_locale="de_DE"),
           "en": dict(label="EN", name="English", locale="en_GB", wp_locale="en_US")},
    scope="tpp",
    favicon="favicon.png",
    assets=["assets/" + n for n in [
        "favicon.png", "icon.png", "icons.png",
        "de-vase.jpg", "de-pocket.jpg", "de-relief_zund.jpg", "de-robot_kuka.jpg", "de-robot_ur.jpg", "de-plot.jpg",
        "en-vase.jpg", "en-pocket.jpg", "en-relief_zund.jpg", "en-robot_kuka.jpg", "en-robot_ur.jpg", "en-plot.jpg",
        "de-rhino.jpg", "de-grasshopper.jpg", "en-rhino.jpg", "en-grasshopper.jpg", "de-ownformat.jpg", "en-ownformat.jpg"]],
    tokens=dict(light={"--accent": "#2a6bdc", "--accent-ink": "#1f56b5", "--accent-soft": "#dce8fb", "--on-accent": "#ffffff"},
                dark={"--accent": "#6d9cf0", "--accent-ink": "#9dbcf5", "--accent-soft": "#16284a", "--on-accent": "#0b1424"}),
    nav=["home"],
    nav_external={"de": [("Formate", "#formate"), ("GitHub", REPO)], "en": [("Formats", "#formats"), ("GitHub", REPO)]},
    ui={"de": dict(skip="Zum Inhalt", nav="Hauptnavigation", menu="Menü", lang="Sprache", theme="Hell oder dunkel"),
        "en": dict(skip="Skip to content", nav="Main navigation", menu="Menu", lang="Language", theme="Light or dark")},
    org={"name": "parametricsolutions", "url": "https://parametricsolutions.de/"},
    footer=lambda L, ctx: (
        f'<footer class="site-foot"><div class="in"><div><b>Toolpath Preview</b><p>'
        + ctx.t("Kostenlos und quelloffen (MIT). Von parametricsolutions, den Machern von LARGER.slicer.",
                "Free and open source (MIT). By parametricsolutions, the makers of LARGER.slicer.")
        + f'</p></div><div><b>{ctx.t("Projekt", "Project")}</b><ul>'
        f'<li><a href="{REPO}">GitHub</a></li><li><a href="{REPO}/releases">{ctx.t("Versionen", "Releases")}</a></li>'
        f'<li><a href="{REPO}/issues">{ctx.t("Fehler melden", "Report a problem")}</a></li></ul></div>'
        f'<div><b>parametricsolutions</b><ul><li><a href="https://parametricsolutions.de/">parametricsolutions.de</a></li></ul></div>'
        f'<div class="legal"><span>{ctx.t("Entwickelt von Moritz Wesseler · PARAMETRIC Solutions, 2026", "Developed by Moritz Wesseler · PARAMETRIC Solutions, 2026")} · Version {VERSION}</span></div></div></footer>'),
    llms=dict(summary={"de": "Toolpath Preview zeigt Maschinenprogramme (G-Code, HP-GL, KUKA KRL, ABB RAPID, URScript, APT/CL, Weber DXR) als 3D-Pfad, verpackten G-Code (.gcode.3mf, .bgcode, .ufp, .gx), 3MF- und Rhino-Modelle (.3mf, .3dm) schattiert und Grasshopper-Definitionen (.gh, .ghx) als Leinwand in der Finder-Übersicht des Mac, ohne dass Rhino laufen muss. Kostenlos, MIT-Lizenz.",
                          "en": "Toolpath Preview shows machine programs (G-code, HP-GL, KUKA KRL, ABB RAPID, URScript, APT/CL, Weber DXR) as 3D paths, packed G-code (.gcode.3mf, .bgcode, .ufp, .gx), 3MF and Rhino models (.3mf, .3dm) shaded and Grasshopper definitions (.gh, .ghx) as a canvas in macOS Quick Look, without Rhino running. Free, MIT licence."},
              section={"de": "Seiten (Deutsch)", "en": "Pages (English)"}),
    forbidden=[r"lorem ipsum", r"®"],
    extra_css=["tpp.css"],
    out="../docs",
    wp_translatepress=True,
    wp_dark=False,   # parametricsolutions.de is light only
    wp_bleed=True,
    wp_asset_base=WP_UPLOADS,
    wp_urls={"home": WP_PAGE},
)


def shot(ctx, L, name, alt, h=1029):
    return (f'<figure class="shot"><img src="{ctx.asset(L + "-" + name + ".jpg")}" alt="{alt}" width="1600" height="{h}" loading="lazy">'
            f'</figure>')


def home(L, ctx):
    t = ctx.t
    fmt_id = t("formate", "formats")
    rows = [
        (t("G-Code (3D-Druck)", "G-code (3D printing)"), "<code>.gcode .gco .g</code>",
         t("Extrusion mit M82/M83/G92, Layer aus <code>;LAYER</code>-Kommentaren (Cura, PrusaSlicer, Bambu Studio, Orca), Temperaturen, Zeit aus dem Dateikopf",
           "Extrusion with M82/M83/G92, layers from <code>;LAYER</code> comments (Cura, PrusaSlicer, Bambu Studio, Orca), temperatures, time from the header")),
        (t("G-Code (Fräsen, Laser)", "G-code (milling, laser)"), "<code>.nc .ngc .tap .cnc .mpf .spf .eia .din</code>",
         t("G0 Eilgang, G1 bis G3 Schnitt, Bögen mit I J K oder R in G17/G18/G19, G20 Zoll, Werkzeuge T, Spindel S, ( )-Kommentare",
           "G0 rapids, G1 to G3 cuts, arcs with I J K or R in G17/G18/G19, G20 inches, tools T, spindle S, ( ) comments")),
        ("Weber DXR", "<code>.dxr</code>",
         t("<code>XE=[v*P1]</code>, Layer-Marker <code>V.E.GLOBAL[27]</code>, Unterprogramme, Temperaturvariablen; prüft die Dateiregeln der Weber-Steuerung",
           "<code>XE=[v*P1]</code>, layer marker <code>V.E.GLOBAL[27]</code>, subprograms, temperature variables; checks the file rules of the Weber control")),
        ("HP-GL / HP-GL/2", "<code>.plt .hpgl .hpg .hgl</code>",
         t("PU PD PA PR, CI AA AR EA ER, Stifte SP; Plotter, Schneidplotter, Laser", "PU PD PA PR, CI AA AR EA ER, pens SP; plotters, cutters, lasers")),
        (t("Zünd-HP-GL (3D-Fräsen)", "Zünd HP-GL (3D milling)"), "<code>.plt</code>",
         t("MW x,y,z in 1/100 mm, Fräser XX351, Spindel XX150", "MW x,y,z in 1/100 mm, router bit XX351, spindle XX150")),
        ("KUKA KRL", "<code>.src</code>", t("LIN, CIRC, PTP mit Koordinaten, <code>_REL</code>, <code>$VEL.CP</code>", "LIN, CIRC, PTP with coordinates, <code>_REL</code>, <code>$VEL.CP</code>")),
        ("ABB RAPID", "<code>.mod .modx .prg</code>", t("MoveL, MoveC, MoveJ, benannte robtargets, <code>Offs()</code>", "MoveL, MoveC, MoveJ, named robtargets, <code>Offs()</code>")),
        ("Universal Robots", "<code>.script .urscript</code>", t("movel, movep, movec, movej mit <code>p[…]</code> und Posen-Variablen", "movel, movep, movec, movej with <code>p[…]</code> and pose variables")),
        ("APT / CL", "<code>.cls .apt .aptsource .cl .cldata</code>", t("GOTO, RAPID, FEDRAT, UNITS, LOADTL", "GOTO, RAPID, FEDRAT, UNITS, LOADTL")),
        (t("Verpackter G-Code", "Packed G-code"), "<code>.gcode.3mf .bgcode .ufp .gx .gcode.gz</code>",
         t("Bambu Studio und Orca (.gcode.3mf, erste geslicte Platte), PrusaSlicer binär, UltiMaker Cura, FlashForge; im Speicher entpackt und als G-Code gelesen",
           "Bambu Studio and Orca (.gcode.3mf, first sliced plate), PrusaSlicer binary, UltiMaker Cura, FlashForge; unpacked in memory and read as G-code")),
        (t("3MF-Modell", "3MF model"), "<code>.3mf</code>",
         t("Netze aller Objekte so, wie sie auf der Platte stehen (Bambu, Orca, PrusaSlicer, Cura)",
           "meshes of all objects as they sit on the plate (Bambu, Orca, PrusaSlicer, Cura)")),
        (t("Rhino-Modell", "Rhino model"), "<code>.3dm</code>",
         t("Rhino 5 bis 9: Kurven, Flächenverbände schattiert mit Kanten, Extrusionen, Netze, Flächen, Punkte, Blöcke; Layer- und Objektfarben, ausgeblendete Objekte",
           "Rhino 5 to 9: curves, polysurfaces shaded with edges, extrusions, meshes, surfaces, points, blocks; layer and object colours, hidden objects")),
        ("Grasshopper", "<code>.gh .ghx</code>",
         t("die Leinwand wie gespeichert: Komponenten, Verbindungen, Gruppen, Panels, Slider, Notizen, nötige Plug-ins",
           "the canvas as saved: components, wires, groups, panels, sliders, notes, plug-ins needed")),
        (t("Eigenes Format", "Own format"), t("frei wählbar", "your choice"),
         t('in einer kleinen JSON-Datei beschrieben: <a href="#eigene-formate">so geht es</a>', 'described in a small JSON file: <a href="#own-formats">how it works</a>')),
    ]
    return (
        hero([t("Maschinencode ansehen,", "See machine code"), t('<span class="hl">bevor</span> die Maschine ihn liest.', '<span class="hl">before</span> the machine reads it.')],
             t("Leertaste im Finder, und G-Code, HP-GL, KUKA-, ABB- und UR-Programme erscheinen als 3D-Pfad. Rhino-Modelle und Grasshopper-Definitionen auch, ohne Rhino zu starten. Fehlt dein Format, beschreibst du es in einer kleinen Datei. Kostenlos für den Mac.",
               "Press the space bar in Finder and G-code, HP-GL, KUKA, ABB and UR programs show up as 3D paths. Rhino models and Grasshopper definitions too, without starting Rhino. Missing your format? Describe it in a small file. Free for the Mac."),
             [btn(DOWNLOAD, t("Für Mac laden", "Download for Mac"), solid=True), btn("#" + fmt_id, t("Formate ansehen", "See the formats"))],
             [t("Kostenlos, MIT-Lizenz", "Free, MIT licence"), t("macOS 13 oder neuer", "macOS 13 or later"), t("Apple Silicon und Intel", "Apple silicon and Intel"),
              t("Vorschau ohne Netzzugriff", "Preview without network access")],
             kicker=f'<img class="hero-icon" src="{ctx.asset("icon.png")}" alt="" width="112" height="112">')
        + section(f'<div class="icons-wrap"><img class="icons" src="{ctx.asset("icons.png")}" width="2288" height="240" '
                  f'alt="{t("Finder-Symbole von neun Beispieldateien: Druck, Fräsen, Plotter, Zünd-Relief, KUKA, ABB, UR, APT, Weber", "Finder icons of nine sample files: print, milling, plotter, Zünd relief, KUKA, ABB, UR, APT, Weber")}"></div>'
                  + f'<p class="small muted center">{t("Auch die Dateisymbole im Finder zeigen den Pfad.", "The file icons in Finder show the path, too.")}</p>', tight=True)
        + section(head(t("In vier Schritten.", "Four steps."), id="schritte")
                  + steps([(t("Laden", "Download"), t("Die DMG-Datei laden und öffnen.", "Download the DMG file and open it.")),
                           (t("Verschieben", "Move"), t("<code>Toolpath Preview</code> in den Ordner Programme ziehen.", "Drag <code>Toolpath Preview</code> into Applications.")),
                           (t("Einmal öffnen", "Open once"), t("Das Programm einmal starten. Dabei meldet macOS die Vorschau an.", "Start the app once. macOS registers the preview then.")),
                           (t("Leertaste", "Space bar"), t("Im Finder eine Datei wählen und die Leertaste drücken.", "Select a file in Finder and press the space bar."), True)], cols=4))
        + section(head(t("Drucken, Fräsen, Plotten, Roboter.", "Printing, milling, plotting, robots."),
                       t("Ziehen dreht, Wahltaste und Ziehen verschiebt, Scrollen zoomt, Pfeiltasten gehen durch die Layer. T oben, F vorne, I schräg, C zentriert.",
                         "Drag to turn, Option-drag to move, scroll to zoom, arrow keys step through the layers. T top, F front, I iso, C centres."))
                  + '<div class="shots">'
                  + shot(ctx, L, "vase", t("Vorschau eines G-Codes für einen 3D-Drucker: gewellte Vase, Layer blau bis rot", "Preview of 3D printer G-code: a wavy vase, layers blue to red"))
                  + shot(ctx, L, "pocket", t("Vorschau eines Fräsprogramms: Planfräsen, runde Tasche mit Bögen, Nut", "Preview of a milling program: facing, a round pocket with arcs, a slot"))
                  + shot(ctx, L, "robot_kuka", t("Vorschau eines KUKA-Programms mit LIN- und CIRC-Bewegungen", "Preview of a KUKA program with LIN and CIRC moves"))
                  + shot(ctx, L, "relief_zund", t("Vorschau einer Zünd-PLT-Datei: 3D-Relief in Zeilen gefräst", "Preview of a Zünd PLT file: a 3D relief milled in lines"))
                  + '</div>', band=True)
        + section(head(t("Rhino und Grasshopper, ohne Rhino.", "Rhino and Grasshopper, without Rhino."),
                       t("Ein .3dm erscheint schattiert mit Kanten, in Layer- und Objektfarben. Eine .gh- oder .ghx-Datei zeigt ihre Leinwand: Komponenten, Verbindungen, Gruppen, Panels und welche Plug-ins sie braucht. Ist das Modell aus dem Bild gerutscht, holt <b>Zentrieren</b> oder die Taste C es zurück.",
                         "A .3dm shows up shaded with edges, in layer and object colours. A .gh or .ghx file shows its canvas: components, wires, groups, panels and which plug-ins it needs. If the model slid out of view, <b>Centre</b> or the C key brings it back."), id="rhino")
                  + '<div class="shots">'
                  + shot(ctx, L, "rhino", t("Vorschau einer Rhino-Datei: Vase, Kugel und Zylinder schattiert, eine Netzfläche, Kurven, auf einer Platte", "Preview of a Rhino file: vase, sphere and cylinder shaded, a mesh, curves, on a plate"), 1028)
                  + shot(ctx, L, "grasshopper", t("Vorschau einer Grasshopper-Definition: Komponenten mit Ein- und Ausgängen, Verbindungen, Gruppe und Panels", "Preview of a Grasshopper definition: components with inputs and outputs, wires, a group and panels"), 1028)
                  + '</div>')
        + section(head(t("Was gelesen wird.", "What it reads."), id=fmt_id)
                  + table([t("Format", "Format"), t("Endungen", "Extensions"), t("Verstanden", "Understood")], rows,
                          caption=t("Nicht dabei: Heidenhain Klartext, Fanuc TP, Binär-G-Code (.bgcode), 3MF. Wünsche gern als Issue auf GitHub.",
                                    "Not included: Heidenhain conversational, Fanuc TP, binary G-code (.bgcode), 3MF. Requests welcome as GitHub issues.")))
        + section(head(t("Dein Format fehlt? Beschreib es.", "Your format is missing? Describe it."),
                       t("Ein Dateiformat in einer kleinen JSON-Datei beschreiben, und die Vorschau liest es sofort: ohne Programmieren, ohne neu zu bauen. "
                         "Ablage › Eigene Formate … legt den Ordner mit zwei Beispielen an.",
                         "Describe a file format in a small JSON file and the preview reads it at once: no programming, no new build. "
                         "File › Own Formats … makes the folder with two examples."), id=t("eigene-formate", "own-formats"))
                  + '<div class="shots fmtshots">'
                  + shot(ctx, L, "ownformat", t("Vorschau einer Datei im eigenen Beispielformat: ein verdrehter Sechseckturm, Layer blau bis rot", "Preview of a file in the own example format: a twisted hexagon tower, layers blue to red"), 1028)
                  + '<div class="fmt2">'
                  + f'<div><p><b>{t("Bekannte Sprache, eigene Endung", "Known language, own ending")}</b><br>'
                  + t("Dein Drucker schreibt G-Code, speichert ihn aber als .prn: eine Zeile.", "Your printer writes G-code but saves it as .prn: one line.")
                  + '</p><pre><code>{\n  "name": "My printer",\n  "extensions": ["prn"],\n  "reader": "gcode"\n}</code></pre></div>'
                  + f'<div><p><b>{t("Eigene Schreibweise", "Own syntax")}</b><br>'
                  + t("Je Zeilenart ein regulärer Ausdruck mit den Gruppen x, y, z, f und e.", "One regular expression per kind of line, with the groups x, y, z, f and e.")
                  + '</p><pre><code>{\n  "match": "^E (?&lt;x&gt;\\S+) (?&lt;y&gt;\\S+) (?&lt;z&gt;\\S+)",\n  "work": true\n}</code></pre></div>'
                  + f'<p><a href="{REPO}/blob/main/{t("FORMATS.de.md", "FORMATS.md")}">{t("Anleitung mit allen Schlüsseln", "Guide with all keys")}</a></p>'
                  + '</div></div>', band=True)
        + section(stats([("11", t("Formatfamilien", "format families"), t("Druck, Fräsen, Plotter, Roboter, Rhino, Grasshopper", "print, milling, plotter, robot, Rhino, Grasshopper"), True),
                         ("33", t("Dateiendungen", "file extensions"), t("eine App für alle", "one app for all of them")),
                         ("0,2 s", "für 220 000 Bewegungen", "Lesezeit, gemessen auf einem Mac mit M-Chip") if L == "de" else
                         ("0.2 s", "for 220,000 moves", "read time, measured on an M-series Mac")], cols=3), dark=True)
        + section(head(t("Was es prüft.", "What it checks."),
                       t("Rot steht oben in der Vorschau, bevor die Datei an die Maschine geht.", "Shown in red at the top of the preview, before the file goes to the machine."))
                  + ticks([(t("NaN-Werte", "NaN values"), t("Koordinaten, die keine Zahl sind", "coordinates that are not numbers")),
                           (t("Unter Z 0", "Below Z 0"), t("Druckbewegungen unter dem Bett", "print moves below the bed")),
                           (t("Keine Extrusion", "No extrusion"), t("ein Druckprogramm, das nichts fördert", "a print program that extrudes nothing")),
                           (t("Fehlende Punkte", "Missing points"), t("Roboterziele, die nur in der .dat-Datei stehen", "robot targets that live only in the .dat file")),
                           (t("Weber-Regeln", "Weber rules"), t("Name höchstens 45 Zeichen, nur A–Z 0–9 _ -, Windows-Zeilenenden, reines ASCII", "name at most 45 characters, only A–Z 0–9 _ -, Windows line ends, plain ASCII"))]))
        + section(head(t("Fragen", "Questions")) + faq_html(FAQ(L)), narrow=True)
        + section('<div class="center">' + btn(DOWNLOAD, t("Toolpath Preview für Mac laden", "Download Toolpath Preview for Mac"), solid=True)
                  + f'<p class="small muted">{t("Version", "Version")} {VERSION} · <a href="{REPO}">{t("Quellcode auf GitHub", "Source code on GitHub")}</a><br>{t("Entwickelt von Moritz Wesseler · PARAMETRIC Solutions, 2026", "Developed by Moritz Wesseler · PARAMETRIC Solutions, 2026")}</p></div>', tight=True)
    )


def FAQ(L):
    if L == "de":
        return [
            ("Was kostet es?", "Nichts. Toolpath Preview ist quelloffen unter der MIT-Lizenz."),
            ("Die Leertaste zeigt nur Text.", "Das Programm muss in „Programme“ liegen und einmal geöffnet worden sein. Hilft das nicht: Systemeinstellungen > Allgemein > Anmeldeobjekte & Erweiterungen > Quick Look, dort Toolpath Preview einschalten. Oder im Terminal <code>qlmanage -r</code> ausführen."),
            ("Warnt macOS beim ersten Öffnen?", "Nein. Toolpath Preview ist signiert und von Apple notarisiert und öffnet wie jede andere App. Eine ältere Version (1.2.0 oder früher) brauchte noch einmal „Dennoch öffnen“ unter Systemeinstellungen > Datenschutz & Sicherheit."),
            ("Liest die App meine Dateien irgendwohin?", "Nein. Die App und ihre Vorschau laufen in der macOS-Sandbox und dürfen nur die Datei lesen, die du ansiehst. Die Vorschau hat keinen Netzzugriff. Die App fragt nur, wenn du einmal Ja sagst, höchstens einmal am Tag nach neuen Versionen, Nachrichten und Formaten; mit geht dabei nur der Name und die Versionsnummer."),
            ("Eine .mod-Datei ist Musik, keine ABB-Datei.", "Dann gibt die Vorschau ab und macOS zeigt, was es sonst zeigt."),
            ("Stimmt die angezeigte Zeit?", "Steht eine Zeit im Dateikopf, wird sie gezeigt und als „Datei“ markiert. Sonst ist es eine Schätzung aus Weg und Vorschub, ohne Beschleunigung, also eher zu kurz."),
            ("Muss Rhino installiert sein?", "Nein. Toolpath Preview liest .3dm, .gh und .ghx selbst. Gezeigt werden die gespeicherten Render-Netze; Flächenverbände ohne Render-Netz erscheinen als Kanten."),
            ("Bei .3dm kommt Rhinos eigene Vorschau.", "Rhino bringt eine eigene Quick-Look-Erweiterung mit. Welche gewinnt, entscheidet macOS. In Systemeinstellungen > Allgemein > Anmeldeobjekte & Erweiterungen > Quick Look lässt sich die von Rhino ausschalten."),
            ("Wie kommen neue Versionen und Formate zu mir?", "Beim ersten Start fragt die App einmal, ob sie täglich nachsehen darf. Sagst du Ja, steht eine neue Version mit Download-Knopf im Willkommensfenster, neue Formate gelten sofort. Installiert wird nichts von selbst. Umschalten im Menü Toolpath Preview."),
            ("Kann ich ein Format teilen?", "Gern: als Issue oder Pull Request auf GitHub, mit der JSON-Datei und einer kleinen erfundenen Beispieldatei. Gute Formate kommen für alle über die Updates."),
            ("Gibt es das für Windows?", "Nein, nur für macOS 13 und neuer."),
        ]
    return [
        ("What does it cost?", "Nothing. Toolpath Preview is open source under the MIT licence."),
        ("The space bar shows only text.", "The app has to be in Applications and opened once. If that does not help: System Settings > General > Login Items & Extensions > Quick Look, switch on Toolpath Preview. Or run <code>qlmanage -r</code> in Terminal."),
        ("Does macOS warn on first launch?", "No. Toolpath Preview is signed and notarised by Apple and opens like any other app. Older versions (1.2.0 and before) needed “Open Anyway” once in System Settings > Privacy & Security."),
        ("Does the app send my files anywhere?", "No. The app and its preview run in the macOS sandbox and may read only the file you look at. The preview has no network access. Only if you say yes once does the app ask, at most once a day, for new versions, messages and formats; only its name and version number go along."),
        ("A .mod file is music, not ABB.", "Then the preview steps aside and macOS shows what it would show anyway."),
        ("Is the time right?", "If the file header carries a time, it is shown and marked “file”. Otherwise it is an estimate from length and feed, without acceleration, so rather too short."),
        ("Does Rhino have to be installed?", "No. Toolpath Preview reads .3dm, .gh and .ghx on its own. It shows the saved render meshes; polysurfaces without a render mesh appear as edges."),
        ("For .3dm I get Rhino's own preview.", "Rhino brings its own Quick Look extension. macOS decides which one wins. You can switch Rhino's off in System Settings > General > Login Items & Extensions > Quick Look."),
        ("How do new versions and formats reach me?", "On first launch the app asks once whether it may check daily. If you say yes, a new version shows up with a download button in the welcome window, and new formats work at once. Nothing installs by itself. Switch it in the Toolpath Preview menu."),
        ("Can I share a format?", "Please do: as a GitHub issue or pull request, with the JSON file and a small made-up sample. Good formats reach everyone through the updates."),
        ("Is there a Windows version?", "No, macOS 13 and later only."),
    ]


PAGES = [
    dict(id="home", slug={"de": "", "en": ""}, nav={"de": "Start", "en": "Home"},
         title={"de": "Toolpath Preview: G-Code, Rhino und Grasshopper im Finder ansehen", "en": "Toolpath Preview: G-code, Rhino and Grasshopper in Quick Look"},
         description={"de": "G-Code, HP-GL, KUKA, ABB, UR und Weber DXR als 3D-Pfad, Rhino .3dm und Grasshopper .gh in der Finder-Übersicht. Kostenlos für macOS.",
                      "en": "G-code, HP-GL, KUKA, ABB, UR and Weber DXR as 3D paths, Rhino .3dm and Grasshopper .gh in macOS Quick Look. Free for the Mac."},
         body=home, faq=FAQ),
]
