# Toolpath Preview

**Maschinencode ansehen, bevor die Maschine ihn liest.** Eine kostenlose Quick-Look-Erweiterung für macOS: im Finder eine G-Code-, HP-GL-, KUKA-, ABB-, UR- oder Weber-DXR-Datei auswählen, Leertaste drücken, und der Werkzeugweg erscheint in 3D. Geslicte `.gcode.3mf`-, `.bgcode`-, `.ufp`- und `.gx`-Dateien, `.3mf`-Modelle, Rhino-Modelle (`.3dm`) und Grasshopper-Dateien (`.gh`, `.ghx`) ebenso. Auch die Dateisymbole im Finder zeigen den Pfad. Deine Maschine schreibt ein eigenes Format? In einer kleinen JSON-Datei beschreiben, und die Vorschau liest es ([eigene Formate](#eigene-formate)).

Webseite: https://moeewe.github.io/toolpath-preview/ · [English](README.md)

## Installieren

1. **[Toolpath-Preview.dmg](https://github.com/Moeewe/toolpath-preview/releases/latest/download/Toolpath-Preview.dmg)** laden und öffnen (eine ZIP liegt auch unter [Releases](https://github.com/Moeewe/toolpath-preview/releases/latest)).
2. **Toolpath Preview** in den Ordner Programme ziehen.
3. Einmal öffnen. Dabei meldet macOS die Vorschau an.
4. Im Finder eine Datei auswählen und die Leertaste drücken.

Braucht macOS 13 oder neuer, Apple Silicon oder Intel. Zeigt die Leertaste weiter nur Text: Systemeinstellungen › Allgemein › Anmeldeobjekte & Erweiterungen › Quick Look, Toolpath Preview einschalten, oder im Terminal `qlmanage -r`.

## Bedienung

Ziehen dreht, Wahltaste und Ziehen (oder rechte Maustaste) verschiebt, Scrollen oder Zwei-Finger-Zoom zoomt zur Mausposition hin, Pfeiltasten oder der Regler gehen durch die Layer (bei Fräs- und Plotdateien durch das Programm), `T` oben, `F` vorne, `I` schräg, `C` oder der Knopf **Zentrieren** holt alles wieder ins Bild, Doppelklick setzt zurück. Ganz aus dem Fenster schieben lässt sich die Zeichnung nicht.

Verpackter G-Code erscheint wie normaler G-Code: `.gcode.3mf` aus Bambu Studio und Orca (bei mehreren Platten die erste geslicte), `.bgcode` aus PrusaSlicer, `.ufp` aus UltiMaker Cura, `.gx` von FlashForge und `.gcode.gz`. `.3mf`-Modelle ohne G-Code zeigen die Objekte so, wie sie auf der Platte stehen.

Auch Rhino-Modelle (`.3dm`, Rhino 5 bis 9: Kurven, Flächenverbände schattiert mit Kanten, Extrusionen, Netze, Flächen, Punkte, Blöcke, in Layer- und Objektfarben) und Grasshopper-Dateien (`.gh`, `.ghx`: die Leinwand mit Komponenten, Verbindungen, Gruppen, Panels und den nötigen Plug-ins) erscheinen mit der Leertaste. Beantwortet bei `.3dm` noch Rhinos eigene Vorschau die Leertaste, diese unter Systemeinstellungen › Allgemein › Anmeldeobjekte & Erweiterungen › Quick Look ausschalten.

Die Formate, Prüfungen und der Aufbau stehen im [englischen README](README.md).

## Eigene Formate

Deine Maschine schreibt etwas anderes? Das Format in einer kleinen JSON-Datei beschreiben, ohne
Programmieren und ohne neu zu bauen: Menü **Ablage › Eigene Formate …** legt den Ordner mit zwei Beispielen an.
Ein G-Code-Dialekt mit eigener Endung ist eine Zeile (`"reader": "gcode"`); eine eigene Schreibweise bekommt
je Zeilenart einen regulären Ausdruck. So geht es: [FORMATS.de.md](FORMATS.de.md).

![Toolpath Preview mit einer Datei im eigenen Format](site/assets/de-ownformat.jpg)

## Updates und Nachrichten

Beim ersten Start fragt die App einmal, ob sie höchstens einmal am Tag nach neuen Versionen, Nachrichten und Formaten
fragen darf. Bei Ja steht eine neue Version mit Download-Knopf im Willkommensfenster; installiert wird nichts von selbst.
Neue Formate aus der Update-Datei gelten sofort, übernehmen aber nie eine Endung, die die App oder du schon liest.
Einzelheiten: [server/README.md](server/README.md).

## Lizenz

MIT, siehe [LICENSE](LICENSE). Entwickelt von Moritz Wesseler · [PARAMETRIC Solutions](https://parametricsolutions.de/), 2026, den Machern von LARGER.slicer.
