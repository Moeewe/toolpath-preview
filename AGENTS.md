# Toolpath Preview

macOS-Quick-Look-Erweiterung, die Maschinenprogramme (G-Code, HP-GL, KUKA KRL, ABB RAPID, URScript, APT/CL, Weber DXR) als 3D-Pfad zeigt. Öffentlich, MIT. Entstanden aus `tools/dxr-viewer-macos` in LARGER.slicer.

Gilt: **ps-methode** (`~/Projekte/ps-methode`). Zuerst `~/Projekte/ps-methode/KI-EINSTIEG.md` lesen.

## Aufbau
- `Shared/Toolpath.swift` – Modell; Leser rufen nur `add`, `marker`; `finish` rechnet Layer, Maße, Längen für alle Formate gleich.
- Ein Leser je Formatfamilie: `GcodeReader`, `HpglReader`, `RobotReaders`, `RhinoReader` (.3dm, ohne openNURBS), `GhReader` (.gh/.ghx), `ThreeMFReader` (.3mf-Modelle). Verpackter G-Code (`.gcode.3mf`, `.bgcode`, `.ufp`, `.gx`, `.gcode.gz`) wird in `Packages.swift` im Speicher entpackt (ZIP, gzip, Heatshrink, MeatPack, nur Apples Compression) und dann vom `GcodeReader` gelesen; `.gz` nur als `name.gcode.gz`, damit andere Archive ihre Vorschau behalten. Testdateien dafür nie aus echten Kundendateien: erfunden oder selbst geslict. Modelle und Graphen laufen über `Document`, gezeichnet in `Model3D.swift` und `GhDraw.swift`. Neue Formate: Endung in `Toolpath.extensions`, UTI in `project.yml` (App und beide Erweiterungen), Zeile in README und `site/site.py`, Beispiel in `tools/make_samples.py` (`samples/workshop.3dm` macht `tools/make_sample_3dm.py` in Rhino).
- Eigene Formate: `Shared/CustomFormat.swift` liest JSON aus `~/Library/Application Support/Toolpath Preview/Formats` (Test: Umgebungsvariable `TOOLPATH_FORMATS`), Doku `FORMATS.md`/`FORMATS.de.md`. Quick Look bekommt nur Endungen, die beim Bauen in `project.yml` stehen: freie Endungen in `de.parametricsolutions.toolpath.other` und `CustomFormat.quickLookEndings` gleich halten; nie `public.data` beanspruchen (dann sieht macOS die Vorschau für alle Dateien).
- Updates und Nachrichten: `App/Updates.swift` liest `status.json` von parametricsolutions.de (`server/README.md`), aus bis zum Ja im Willkommensfenster; nur die App hat `network.client`, die Erweiterungen nie. Formate vom Server (`Server Formats/`) kommen nach eingebauten und eigenen. Hochladen macht Moritz, Nachrichten erst nach seinem OK (`G-10`).
- Leicht und schnell bleiben (Moritz, 09.12.2026): keine schweren Abhängigkeiten, Zeichenzeiten nach Änderungen messen.
- Prüfen ohne Sandbox: `tools/render.sh <out> <dateien>` (gleicher Zeichencode wie App und Vorschau).
- Webseite: `site/` mit `~/Projekte/website-system`, Ausgabe `docs/` (GitHub Pages).
- Seite und Projektkarte für parametricsolutions.de: nach dem Bauen `python3 parametricsolutions/make.py` (holt `docs/wordpress/home.html`, Bilder mit Präfix nach `parametricsolutions/uploads/`). Einfügen und Hochladen in WordPress macht Moritz (`G-10`).
- Release: `release.sh` mit `SIGN_IDENTITY` (Developer ID, Hash nehmen: zwei gleichnamige Zertifikate) und `NOTARY_PROFILE` → `dist/Toolpath-Preview.dmg` und `.zip`.

## Ausnahmen von der Methode
| Regel | Hier stattdessen | Grund |
|---|---|---|
| `T-01`, `T-02` | Texte als `Lang.t("English", "Deutsch")` im Code | kleine App, zwei Sprachen, kein Wörterbuch nötig |
| `T-05`, `T-10` | README englisch zuerst, `README.de.md` daneben | internationales Publikum |

## Grenzen
- Beispieldateien in `samples/` sind erfunden; nie echte Kunden- oder Maschinendateien ins Repo (öffentlich).
- Veröffentlichen (Push, Release, Pages) nur mit OK von Moritz (`K-05`).
