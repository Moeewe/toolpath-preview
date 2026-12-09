"""Writes samples/workshop.3dm, a made-up Rhino model for tests and screenshots.

Run inside Rhino 8 or 9 (ScriptEditor, Python 3). Uses File3dm only, so no open document is touched.
Render meshes are attached to every brep face, as Rhino saves them, so the preview can shade them.
Rhino writes the user name and the file path into the file properties: replace both before committing
(the copy in samples/ says "Toolpath Sample" and "workshop.3dm").
"""
import math
import os
import Rhino
import Rhino.Geometry as G
from System.Drawing import Color

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "samples", "workshop.3dm")

f = Rhino.FileIO.File3dm()
f.Settings.ModelUnitSystem = Rhino.UnitSystem.Millimeters


def layer(name, color):
    l = Rhino.DocObjects.Layer()
    l.Name = name
    l.Color = color
    f.AllLayers.Add(l)
    return f.AllLayers.Count - 1


def att(index):
    a = Rhino.DocObjects.ObjectAttributes()
    a.LayerIndex = index
    return a


BED = layer("Bed", Color.FromArgb(170, 170, 170))
VASE = layer("Vase", Color.FromArgb(60, 110, 200))
CURVES = layer("Curves", Color.FromArgb(220, 80, 50))
MESH = layer("Mesh", Color.FromArgb(70, 160, 90))
mp = G.MeshingParameters.QualityRenderMesh


def brep(b, index):
    meshes = G.Mesh.CreateFromBrep(b, mp)
    if meshes and len(meshes) == b.Faces.Count:
        for i in range(b.Faces.Count):
            b.Faces[i].SetMesh(G.MeshType.Render, meshes[i])
    f.Objects.AddBrep(b, att(index))


brep(G.Box(G.Plane.WorldXY, G.Interval(-160, 160), G.Interval(-110, 110), G.Interval(-8, 0)).ToBrep(), BED)
sections = []
for k in range(9):
    z = k * 25.0
    r = 38 + 16 * math.sin(math.pi * k / 8.0 * 1.1) - 6 * k / 8.0
    turn = k * 0.12
    pts = [G.Point3d(-60 + r * math.cos(2 * math.pi * i / 6 + turn), r * math.sin(2 * math.pi * i / 6 + turn), z) for i in range(6)]
    sections.append(G.NurbsCurve.Create(True, 3, pts))
loft = G.Brep.CreateFromLoft(sections, G.Point3d.Unset, G.Point3d.Unset, G.LoftType.Normal, False)
brep(loft[0].CapPlanarHoles(0.01) or loft[0], VASE)
spiral = [G.Point3d(70 + (30 - t * 0.02) * math.cos(t * 0.25), (30 - t * 0.02) * math.sin(t * 0.25), t * 0.6) for t in range(300)]
f.Objects.AddCurve(G.Curve.CreateInterpolatedCurve(spiral, 3), att(CURVES))
f.Objects.AddCurve(G.Circle(G.Plane(G.Point3d(70, 0, 0), G.Vector3d.ZAxis), 34).ToNurbsCurve(), att(CURVES))
m = G.Mesh.CreateFromPlane(G.Plane(G.Point3d(10, -80, 0), G.Vector3d.ZAxis), G.Interval(-55, 55), G.Interval(-18, 18), 40, 12)
for i in range(m.Vertices.Count):
    v = m.Vertices[i]
    m.Vertices.SetVertex(i, v.X, v.Y, 6 + 5 * math.sin(v.X / 9.0) * math.cos(v.Y / 7.0))
m.Normals.ComputeNormals()
f.Objects.AddMesh(m, att(MESH))
brep(G.Sphere(G.Point3d(110, 75, 22), 22).ToBrep(), VASE)
brep(G.Cylinder(G.Circle(G.Plane(G.Point3d(-120, 70, 0), G.Vector3d.ZAxis), 18), 70).ToBrep(True, True), MESH)
print(f.Write(OUT, 8))
