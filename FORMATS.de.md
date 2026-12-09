# Eigene Formate

Deine Maschine schreibt ein Format, das Toolpath Preview nicht kennt? Beschreib es in einer kleinen
JSON-Datei, und die Vorschau liest es: Leertaste im Finder, die App und die Finder-Symbole. Ohne
Programmieren, ohne neu zu bauen, ohne Neustart. [English](FORMATS.md)

## Wo

`~/Library/Application Support/Toolpath Preview/Formats/`, eine `.json`-Datei je Format.
Die App legt den Ordner mit zwei Beispielen an: Menü **Ablage › Eigene Formate …** oder der Knopf im
Startfenster. Das Startfenster zeigt auch, welche Formate gelesen wurden und was an den anderen nicht stimmt.

## Weg 1: eine bekannte Sprache mit eigener Dateiendung

Dein Drucker schreibt G-Code, speichert ihn aber als `.prn`:

```json
{ "name": "Mein Drucker", "extensions": ["prn"], "reader": "gcode" }
```

Leser: `gcode` (auch Weber DXR), `hpgl`, `krl`, `rapid`, `urscript`, `apt`.

## Weg 2: eine eigene Schreibweise

Je Zeilenart ein regulärer Ausdruck. Benannte Gruppen holen die Werte heraus:
`x`, `y`, `z` (fehlt eine, bleibt der letzte Wert), `f` (Vorschub), `e` (Extrusion).

```json
{
  "name": "Example robot format",
  "extensions": ["tpdemo"],
  "process": "print",
  "feedUnit": "mm/s",
  "comment": [";"],
  "layer": "^LAYER\\s+(?<n>\\d+)",
  "moves": [
    { "match": "^TRAVEL\\s+(?<x>\\S+)\\s+(?<y>\\S+)\\s+(?<z>\\S+)", "work": false },
    { "match": "^EXTRUDE\\s+(?<x>\\S+)\\s+(?<y>\\S+)\\s+(?<z>\\S+)(?:\\s+SPEED\\s+(?<f>\\S+))?", "work": true }
  ]
}
```

liest Zeilen wie

```
LAYER 1
TRAVEL 40 0 0.8
EXTRUDE 20 34.641 0.8 SPEED 30
```

Das Beispiel und [samples/tower.tpdemo](samples/tower.tpdemo) liegen in dem Ordner, den die App anlegt:
`tower.tpdemo` auswählen und Leertaste drücken.

## Schlüssel

| Schlüssel | Bedeutung |
|---|---|
| `name` | Steht in der Vorschau, mit „(eigenes Format)“ |
| `extensions` | Dateiendungen ohne Punkt |
| `reader` | Weg 1: ein eingebauter Leser für diese Endungen |
| `process` | `print`, `cut`, `plot` oder `robot`: die Wörter in den Infozeilen |
| `units` | Faktor von Dateieinheit zu mm: `0.01` für 1/100 mm, `25.4` für Zoll. Sonst 1 |
| `feedUnit` | `mm/min` (Standard), `mm/s`, `m/min` |
| `comment` | Zeilenkommentare, alles dahinter zählt nicht: `[";", "//"]` |
| `relative` | `true`: Koordinaten zählen ab dem letzten Punkt |
| `caseInsensitive` | `true`: Muster unterscheiden nicht zwischen Groß- und Kleinschreibung |
| `layer` | Zeile, mit der ein neuer Layer beginnt; Gruppe `n` nummeriert ihn. Ohne: ein Layer beginnt, wo der Druck höher steigt |
| `workOn`, `workOff` | Zeilen, die Extrudieren, Schneiden oder den Stift ein- und ausschalten |
| `moves` | Liste von `{ "match": …, "work": true/false, "relative": … }`. Eine Bewegung je Zeile, das erste passende Muster gilt. Ohne `work` entscheiden `workOn`/`workOff` oder `e > 0` |

Die Muster sind [reguläre Ausdrücke nach ICU](https://unicode-org.github.io/icu/userguide/strings/regexp.html)
(wie `NSRegularExpression`); `^` und `$` stehen für Zeilenanfang und -ende. In JSON wird jeder Backslash
doppelt geschrieben. Ein Komma als Dezimaltrenner wird als Punkt gelesen.

## Gut zu wissen

- Ein eigenes Format geht vor die eingebauten Leser, auch bei Endungen wie `.nc`.
- Leertaste und Finder-Symbole: macOS gibt eine Datei nur für Endungen an Quick Look weiter, die die App
  beim Bauen genannt hat. Neben den eingebauten sind diese für eigene Formate frei: `toolpath`, `tpx`,
  `tpdemo`, `prn`, `sbp`, `jbi`, `mpr`, `cix`, `bpp`, `xxl`, `hnc`, `fnc`, `anc`, `knc`, `ncf`, `dnc`, `gcd`, `pim`.
  Jede andere Endung öffnet die App: Doppelklick über „Öffnen mit“ oder die Datei auf die App ziehen.
  Fehlt eine Endung? Als Issue melden, sie kommt in die nächste Version.
- Passt kein Muster, sagt die Vorschau das, statt leer zu bleiben.
- Tempo: 200.000 Zeilen dauern unter einer Sekunde (gemessen auf einem Mac mit M-Chip unter hoher Last), langsamer als die eingebauten Leser.
- Die Vorschau liest nur diesen Ordner und die Datei, die du ansiehst. Sie läuft in der macOS-Sandbox ohne Netzzugriff.

Ein Format, das funktioniert, gern teilen: Issue oder Pull Request mit der JSON-Datei und einer kleinen erfundenen Beispieldatei.
