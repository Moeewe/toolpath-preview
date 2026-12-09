#!/usr/bin/env python3
"""Made-up 3MF samples: samples/tower.3mf (a twisted tower as a 3MF model, two copies on the plate).
samples/tower.bgcode is the same tower sliced by PrusaSlicer with default settings:
  PrusaSlicer --export-gcode --binary-gcode --center 100,100 --output samples/tower.bgcode tower.stl
"""
import math, os, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "samples", "tower.3mf")

N, H, L = 6, 30.0, 31
verts, tris = [], []
for k in range(L):
    z = H * k / (L - 1)
    r = 20 * (1 + 0.15 * math.sin(z / 5))
    for i in range(N):
        a = k * 0.04 + 2 * math.pi * i / N
        verts.append((r * math.cos(a), r * math.sin(a), z))
for k in range(L - 1):
    for i in range(N):
        j = (i + 1) % N
        a, b, c, d = k * N + i, k * N + j, (k + 1) * N + j, (k + 1) * N + i
        tris += [(a, b, c), (a, c, d)]
bottom, top = len(verts), len(verts) + 1
verts += [(0, 0, 0), (0, 0, H)]
for i in range(N):
    j = (i + 1) % N
    tris.append((bottom, j, i))
    tris.append((top, (L - 1) * N + i, (L - 1) * N + j))

mesh = "".join(f'<vertex x="{x:.3f}" y="{y:.3f}" z="{z:.3f}"/>' for x, y, z in verts)
faces = "".join(f'<triangle v1="{a}" v2="{b}" v3="{c}"/>' for a, b, c in tris)
model = f'''<?xml version="1.0" encoding="UTF-8"?>
<model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02">
<resources><object id="1" type="model"><mesh><vertices>{mesh}</vertices><triangles>{faces}</triangles></mesh></object></resources>
<build><item objectid="1" transform="1 0 0 0 1 0 0 0 1 80 100 0"/><item objectid="1" transform="0.7 0 0 0 0.7 0 0 0 1.4 140 100 0"/></build>
</model>'''
rels = '''<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>'''
types = '''<?xml version="1.0" encoding="UTF-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>'''
with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", types)
    z.writestr("_rels/.rels", rels)
    z.writestr("3D/3dmodel.model", model)
print(OUT)
