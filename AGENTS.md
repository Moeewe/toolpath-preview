# Toolpath Preview

macOS-Quick-Look-Erweiterung, die Maschinenprogramme (G-Code, HP-GL, KUKA KRL, ABB RAPID, URScript, APT/CL, Weber DXR) als 3D-Pfad zeigt. Öffentlich, MIT. Entstanden aus `tools/dxr-viewer-macos` in LARGER.slicer.

Gilt: **ps-methode** (`~/Projekte/ps-methode`). Zuerst `~/Projekte/ps-methode/KI-EINSTIEG.md` lesen.

## Aufbau
- `Shared/Toolpath.swift` – Modell; Leser rufen nur `add`, `marker`; `finish` rechnet Layer, Maße, Längen für alle Formate gleich.
- Ein Leser je Formatfamilie: `GcodeReader`, `HpglReader`, `RobotReaders`, `RhinoReader` (.3dm, ohne openNURBS), `GhReader` (.gh/.ghx). Modelle und Graphen laufen über `Document`, gezeichnet in `Model3D.swift` und `GhDraw.swift`. Neue Formate: Endung in `Toolpath.extensions`, UTI in `project.yml` (App und beide Erweiterungen), Zeile in README und `site/site.py`, Beispiel in `tools/make_samples.py` (`samples/workshop.3dm` macht `tools/make_sample_3dm.py` in Rhino).
- Leicht und schnell bleiben (Moritz, 09.12.2026): keine schweren Abhängigkeiten, Zeichenzeiten nach Änderungen messen.
- Prüfen ohne Sandbox: `tools/render.sh <out> <dateien>` (gleicher Zeichencode wie App und Vorschau).
- Webseite: `site/` mit `~/Projekte/website-system`, Ausgabe `docs/` (GitHub Pages), `docs/wordpress` löschen.

## Ausnahmen von der Methode
| Regel | Hier stattdessen | Grund |
|---|---|---|
| `T-01`, `T-02` | Texte als `Lang.t("English", "Deutsch")` im Code | kleine App, zwei Sprachen, kein Wörterbuch nötig |
| `T-05`, `T-10` | README englisch zuerst, `README.de.md` daneben | internationales Publikum |

## Grenzen
- Beispieldateien in `samples/` sind erfunden; nie echte Kunden- oder Maschinendateien ins Repo (öffentlich).
- Veröffentlichen (Push, Release, Pages) nur mit OK von Moritz (`K-05`).
