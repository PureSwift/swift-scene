# Prints the independent reference values that CyberWarriorAssetTests compares the pure-Swift import against.
# Needs OpenUSD's Python bindings (pxr); the tests themselves never use OpenUSD.
#
#   python Tests/SceneUSDTests/Fixtures/cyber-warrior-reference.py Tests/SceneUSDTests/Fixtures/Cyber_Warrior_Buster_.usdz
import sys, struct, zipfile
from pxr import Usd, UsdGeom
path = sys.argv[1]
stage = Usd.Stage.Open(path)
mesh = UsdGeom.Mesh(stage.GetPrimAtPath("/Root/mesh1"))
pts = mesh.GetPointsAttr().Get(); idx = mesh.GetFaceVertexIndicesAttr().Get()
nrm = mesh.GetNormalsAttr().Get()
pv = UsdGeom.PrimvarsAPI(mesh.GetPrim())
st = pv.GetPrimvar("st").Get(); tan = pv.GetPrimvar("tangents").Get()
print("extent attr", mesh.GetExtentAttr().Get())
bb = UsdGeom.BBoxCache(0, ["default"]).ComputeWorldBound(mesh.GetPrim()).ComputeAlignedRange()
print("bbox", bb.GetMin(), bb.GetMax())
n = len(idx)
sx=sy=sz=0.0
for i in idx:
    p = pts[i]; sx += p[0]; sy += p[1]; sz += p[2]
print("corner position sum", repr(sx), repr(sy), repr(sz))
su=sv=0.0
for i in idx:
    t = st[i]; su += t[0]; sv += t[1]
print("corner st sum", repr(su), repr(sv))
for c in [0, 1, 2, 1000003, 1262997, 2525993]:
    v = idx[c]
    print("corner", c, "point", v, tuple(pts[v]), "n", tuple(nrm[v]), "st", tuple(st[v]), "tan", tuple(tan[v]))
z = zipfile.ZipFile(path)
png = z.read("extracted_image_0.png")
w, h = struct.unpack(">II", png[16:24]); print("png", w, h, "bitdepth", png[24], "colortype", png[25])
