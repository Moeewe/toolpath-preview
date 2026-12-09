# Toolpath Preview

**See machine code before the machine reads it.** A free macOS Quick Look extension: select a G-code, HP-GL, KUKA, ABB, UR or Weber DXR file in Finder, press the space bar, and the toolpath shows up in 3D. Sliced `.gcode.3mf`, `.bgcode`, `.ufp` and `.gx` files, `.3mf` models, Rhino `.3dm` models and Grasshopper `.gh` / `.ghx` canvases, too. Finder icons show the path, too. Your machine writes its own format? Describe it in a small JSON file and the preview reads it ([own formats](#own-formats)).

Website: https://moeewe.github.io/toolpath-preview/ · [Deutsch](README.de.md)

![Toolpath Preview showing a 3D printer G-code](site/assets/en-vase.jpg)

![Toolpath Preview showing a Rhino model](site/assets/en-rhino.jpg)

## Install

1. Download **[Toolpath-Preview.dmg](https://github.com/Moeewe/toolpath-preview/releases/latest/download/Toolpath-Preview.dmg)** and open it (a ZIP is on the [Releases](https://github.com/Moeewe/toolpath-preview/releases/latest) page too).
2. Drag **Toolpath Preview** into Applications.
3. Open it once. macOS registers the preview then.
4. Select a file in Finder and press the space bar.

Needs macOS 13 or later, Apple silicon or Intel. If the space bar still shows text: System Settings › General › Login Items & Extensions › Quick Look, switch on Toolpath Preview, or run `qlmanage -r`.

## Formats

| Format | Extensions | Understood |
|---|---|---|
| G-code, 3D printing | `.gcode .gco .g` | extrusion (M82/M83/G92), layers from `;LAYER` comments (Cura, PrusaSlicer, Bambu Studio, Orca), temperatures, time from the header |
| G-code, milling and laser | `.nc .ngc .tap .cnc .mpf .spf .eia .din .gc .nc1 .ncc` | G0 rapids, G1–G3 cuts, arcs with I J K or R in G17/G18/G19, G20 inches, T tools, S spindle, `( )` comments |
| Weber DXR | `.dxr` | `XE=[v*P1]`, layer marker `V.E.GLOBAL[27]`, subprograms, temperature variables, the file rules of the Weber control |
| HP-GL / HP-GL/2 | `.plt .hpgl .hpg .hgl` | PU PD PA PR, CI AA AR EA ER, SP pens |
| Zünd HP-GL (3D milling) | `.plt` | MW x,y,z in 1/100 mm, XX351 router bit, XX150 spindle |
| KUKA KRL | `.src` | LIN, CIRC, PTP with coordinates, `_REL`, `$VEL.CP` |
| ABB RAPID | `.mod .modx .prg` | MoveL, MoveC, MoveJ, named robtargets, `Offs()` |
| Universal Robots | `.script .urscript` | movel, movep, movec, movej with `p[…]` and pose variables |
| APT / CL data | `.cls .apt .aptsource .cl .cldata` | GOTO, RAPID, FEDRAT, UNITS, LOADTL |
| G-code in a package | `.gcode.3mf` (Bambu Studio, Orca), `.bgcode` (PrusaSlicer binary), `.ufp` (UltiMaker Cura), `.gx` (FlashForge), `.gcode.gz` | unpacked in memory and read as G-code; a 3MF with several plates shows the first sliced one |
| 3MF model | `.3mf` (Bambu Studio, Orca, PrusaSlicer, Cura, Windows) | meshes of all build items with their placement on the plate, also when Bambu splits objects into several files |
| Rhino model | `.3dm` (Rhino 5 to 9) | curves, polysurfaces (shaded from the render meshes Rhino saves, plus edges), extrusions, meshes, NURBS surfaces, points, point clouds, blocks; layer and object colours, hidden objects and layers |
| Grasshopper | `.gh .ghx` | the canvas as saved: components with their inputs and outputs, parameters, wires, groups, panels, sliders, notes; plug-ins the file needs |

Rhino and Grasshopper files are read without openNURBS or Rhino: the app stays small and needs nothing installed. Not drawn from `.3dm`: SubD, text, dimensions, hatches (listed in the preview). Polysurfaces saved with *Save small* have no render meshes: they show as edges. Grasshopper files are not solved, only drawn. Finder icons of `.3dm` files stay the ones Rhino makes; if Rhino's own Quick Look still answers the space bar for `.3dm`, switch it off under System Settings › General › Login Items & Extensions › Quick Look.

Files without any extrusion count as milling programs (G1–G3 cut, G0 travels); the slider then walks through the program instead of the layers. Robot linear and circular moves count as working moves, joint moves as travel. Moves to points that are not in the file (KUKA `.dat` points, joint targets) are counted and reported, not drawn.

Not included yet: Heidenhain conversational, Fanuc TP, binary G-code (`.bgcode`), 3MF. Issues and pull requests welcome.

## Own formats

Your machine writes something else? Describe the format in a small JSON file, no programming and no new
build: menu **File › Own Formats …** makes the folder with two examples. A G-code dialect with its own
ending is one line (`"reader": "gcode"`); an own syntax gets one regular expression per kind of line.
How it works: [FORMATS.md](FORMATS.md).

![Toolpath Preview showing a file in an own format](site/assets/en-ownformat.jpg)

## Updates and messages

On first launch the app asks once whether it may check for new versions, messages and formats, at most once a day.
If you say yes, a new version shows up with a download button in the welcome window; nothing installs by itself.
New formats from the update file work at once, but never take over an ending the app or you already read.
Details: [server/README.md](server/README.md) (German).

## Checks

Shown in red at the top of the preview: NaN values, print moves below Z 0, print programs that extrude nothing, robot targets that are missing from the file, and for `.dxr` the rules of the Weber control (name ≤ 45 characters, only `A–Z 0–9 _ -`, CR LF line ends, plain ASCII).

## Privacy

The app and both extensions run in the macOS App Sandbox with read access only to the file you look at. The Quick Look
extensions have no network entitlement. The app asks for new versions, messages and formats at most once a day, and
only after you say yes once in its welcome window; only “ToolpathPreview/<version>” goes along ([server/README.md](server/README.md)).

## Build

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
./build.sh                 # build, install into ~/Applications, register Quick Look
tools/render.sh out samples/*   # render files to PNG with the same drawing code (tests)
python3 tools/make_samples.py   # rewrite the sample files
SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE=… ./release.sh   # signed, notarised DMG and ZIP
```

| Folder | |
|---|---|
| `Shared/` | `Toolpath` (model, layers, sizes), one reader per format family, `Renderer` (Core Graphics), `ViewerView` |
| `Preview/`, `Thumbnail/` | the two Quick Look extensions |
| `App/` | the app (opens files, carries the extensions) |
| `samples/` | one made-up file per format |
| `site/` | the website, built into `docs/` for GitHub Pages |

## Licence

MIT, see [LICENSE](LICENSE). Developed by Moritz Wesseler · [PARAMETRIC Solutions](https://parametricsolutions.de/), 2026, the makers of LARGER.slicer.
