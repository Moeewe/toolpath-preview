# Toolpath Preview

**Maschinencode ansehen, bevor die Maschine ihn liest.** Eine kostenlose Quick-Look-Erweiterung für macOS: im Finder eine G-Code-, HP-GL-, KUKA-, ABB-, UR- oder Weber-DXR-Datei auswählen, Leertaste drücken, und der Werkzeugweg erscheint in 3D. Rhino-Modelle (`.3dm`) und Grasshopper-Dateien (`.gh`, `.ghx`) ebenso. Auch die Dateisymbole im Finder zeigen den Pfad.

Webseite: https://moeewe.github.io/toolpath-preview/ · [English](README.md)

## Installieren

1. **[Toolpath-Preview.dmg](https://github.com/Moeewe/toolpath-preview/releases/latest/download/Toolpath-Preview.dmg)** laden und öffnen (eine ZIP liegt auch unter [Releases](https://github.com/Moeewe/toolpath-preview/releases/latest)).
2. **Toolpath Preview** in den Ordner Programme ziehen.
3. Einmal öffnen. Dabei meldet macOS die Vorschau an.
4. Im Finder eine Datei auswählen und die Leertaste drücken.

Braucht macOS 13 oder neuer, Apple Silicon oder Intel. Zeigt die Leertaste weiter nur Text: Systemeinstellungen › Allgemein › Anmeldeobjekte & Erweiterungen › Quick Look, Toolpath Preview einschalten, oder im Terminal `qlmanage -r`.

## Bedienung

Ziehen dreht, Wahltaste und Ziehen (oder rechte Maustaste) verschiebt, Scrollen oder Zwei-Finger-Zoom zoomt zur Mausposition hin, Pfeiltasten oder der Regler gehen durch die Layer (bei Fräs- und Plotdateien durch das Programm), `T` oben, `F` vorne, `I` schräg, `C` oder der Knopf **Zentrieren** holt alles wieder ins Bild, Doppelklick setzt zurück. Ganz aus dem Fenster schieben lässt sich die Zeichnung nicht.

Auch Rhino-Modelle (`.3dm`, Rhino 5 bis 9: Kurven, Flächenverbände schattiert mit Kanten, Extrusionen, Netze, Flächen, Punkte, Blöcke, in Layer- und Objektfarben) und Grasshopper-Dateien (`.gh`, `.ghx`: die Leinwand mit Komponenten, Verbindungen, Gruppen, Panels und den nötigen Plug-ins) erscheinen mit der Leertaste. Beantwortet bei `.3dm` noch Rhinos eigene Vorschau die Leertaste, diese unter Systemeinstellungen › Allgemein › Anmeldeobjekte & Erweiterungen › Quick Look ausschalten.

Die Formate, Prüfungen und der Aufbau stehen im [englischen README](README.md).

## Lizenz

MIT, siehe [LICENSE](LICENSE). Von [parametricsolutions](https://parametricsolutions.de/), den Machern von LARGER.slicer.
