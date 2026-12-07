# Toolpath Preview

**Maschinencode ansehen, bevor die Maschine ihn liest.** Eine kostenlose Quick-Look-Erweiterung für macOS: im Finder eine G-Code-, HP-GL-, KUKA-, ABB-, UR- oder Weber-DXR-Datei auswählen, Leertaste drücken, und der Werkzeugweg erscheint in 3D. Auch die Dateisymbole im Finder zeigen den Pfad.

Webseite: https://moeewe.github.io/toolpath-preview/ · [English](README.md)

## Installieren

1. `Toolpath-Preview.zip` unter [Releases](https://github.com/Moeewe/toolpath-preview/releases/latest) laden und öffnen.
2. **Toolpath Preview** in den Ordner Programme ziehen.
3. Einmal öffnen. Dabei meldet macOS die Vorschau an.
4. Im Finder eine Datei auswählen und die Leertaste drücken.

Braucht macOS 13 oder neuer, Apple Silicon oder Intel. Zeigt die Leertaste weiter nur Text: Systemeinstellungen › Allgemein › Anmeldeobjekte & Erweiterungen › Quick Look, Toolpath Preview einschalten, oder im Terminal `qlmanage -r`.

## Bedienung

Ziehen dreht, Wahltaste und Ziehen (oder rechte Maustaste) verschiebt, Scrollen oder Zwei-Finger-Zoom zoomt, Pfeiltasten oder der Regler gehen durch die Layer (bei Fräs- und Plotdateien durch das Programm), `T` oben, `F` vorne, `I` schräg, Doppelklick setzt zurück.

Die Formate, Prüfungen und der Aufbau stehen im [englischen README](README.md).

## Lizenz

MIT, siehe [LICENSE](LICENSE). Von [parametricsolutions](https://parametricsolutions.de/), den Machern von LARGER.slicer.
