# Own formats

Your machine writes a format Toolpath Preview does not know? Describe it in a small JSON file and the
preview reads it: space bar in Finder, the app, and the Finder icons. No programming, no new build, no restart.
[Deutsch](FORMATS.de.md)

## Where

`~/Library/Application Support/Toolpath Preview/Formats/`, one `.json` file per format.
The app makes this folder with two examples: menu **File › Own Formats …** or the button on the start window.
The start window also lists which formats were read and what is wrong with the others.

## Way 1: a known language with its own file ending

Your printer writes G-code but saves it as `.prn`:

```json
{ "name": "My printer", "extensions": ["prn"], "reader": "gcode" }
```

Readers: `gcode` (also Weber DXR), `hpgl`, `krl`, `rapid`, `urscript`, `apt`.

## Way 2: an own syntax

One regular expression per kind of line. Named groups pick out the values:
`x`, `y`, `z` (a missing one keeps its last value), `f` (feed), `e` (extrusion).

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

reads lines like

```
LAYER 1
TRAVEL 40 0 0.8
EXTRUDE 20 34.641 0.8 SPEED 30
```

The example and [samples/tower.tpdemo](samples/tower.tpdemo) are in the folder the app makes: select
`tower.tpdemo` and press the space bar.

## Keys

| Key | Meaning |
|---|---|
| `name` | Shown in the preview, with “(own format)” |
| `extensions` | File endings without the dot |
| `reader` | Way 1: a built-in reader for these endings |
| `process` | `print`, `cut`, `plot` or `robot`: the words in the info lines |
| `units` | Factor from file units to mm: `0.01` for 1/100 mm, `25.4` for inches. Default 1 |
| `feedUnit` | `mm/min` (default), `mm/s`, `m/min` |
| `comment` | Line comments, everything after them is ignored: `[";", "//"]` |
| `relative` | `true`: coordinates count from the last point |
| `caseInsensitive` | `true`: patterns ignore upper and lower case |
| `layer` | A line that starts a new layer; group `n` numbers it. Without it, a layer starts where printing climbs |
| `workOn`, `workOff` | Lines that switch extruding, cutting or the pen on and off |
| `moves` | List of `{ "match": …, "work": true/false, "relative": … }`. One move per line, the first pattern that matches wins. Without `work`: `workOn`/`workOff` decide, or `e > 0` |

Patterns are [ICU regular expressions](https://unicode-org.github.io/icu/userguide/strings/regexp.html)
(as in `NSRegularExpression`); `^` and `$` mark the start and end of a line. In JSON every backslash is
written twice. A comma as decimal separator is read as a point.

## Good to know

- An own format comes before the built-in readers, also for endings like `.nc`.
- Space bar and Finder icons: macOS hands a file to Quick Look only for endings the app named when it was
  built. Besides the built-in ones these are kept free for own formats: `toolpath`, `tpx`, `tpdemo`, `prn`,
  `sbp`, `jbi`, `mpr`, `cix`, `bpp`, `xxl`, `hnc`, `fnc`, `anc`, `knc`, `ncf`, `dnc`, `gcd`, `pim`.
  Every other ending opens in the app: double click with “Open With”, or drag the file onto the app.
  Missing an ending? Open an issue, it goes into the next version.
- If no pattern matches, the preview says so instead of staying empty.
- Speed: 200,000 lines take under a second (measured on an M-series Mac under heavy load), slower than the built-in readers.
- The preview only reads this folder and the file you look at. It runs in the macOS sandbox without network access.

Share a format that works: open an issue or a pull request with the JSON file and a small made-up sample.
