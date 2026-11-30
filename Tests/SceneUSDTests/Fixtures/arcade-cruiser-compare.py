# Compares the GLB and USDZ exports of the arcade cruiser corner by corner, independently of this package:
# GLB accessors are read directly and the USD stage through OpenUSD's Python bindings (pxr). Prints the
# findings ArcadeCruiserTests relies on. The tests themselves never use OpenUSD.
#
#   python Tests/SceneUSDTests/Fixtures/arcade-cruiser-compare.py \
#       Tests/SceneUSDTests/Fixtures/arcade-cruiser.glb Tests/SceneUSDTests/Fixtures/arcade-cruiser.usdz
import json, struct, sys
from pxr import Usd, UsdGeom
glb, usdz = sys.argv[1], sys.argv[2]
b = open(glb, 'rb').read()
jl = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20+jl]); bin0 = 20 + jl + 8
def acc(i):
    a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]
    n = {'SCALAR':1,'VEC2':2,'VEC3':3}[a['type']]; f = {5126:'f',5125:'I'}[a['componentType']]
    off = bin0 + v.get('byteOffset',0) + a.get('byteOffset',0)
    flat = struct.unpack_from('<%d%s' % (a['count']*n, f), b, off)
    return [tuple(flat[k*n:(k+1)*n]) for k in range(a['count'])] if n > 1 else list(flat)
P, UV, N, I = acc(0), acc(1), acc(2), acc(3)
s = Usd.Stage.Open(usdz); m = UsdGeom.Mesh(s.GetPrimAtPath('/Root/mesh1'))
up = m.GetPointsAttr().Get(); ui = m.GetFaceVertexIndicesAttr().Get()
ust = UsdGeom.PrimvarsAPI(m.GetPrim()).GetPrimvar('st').Get(); un = m.GetNormalsAttr().Get()
print('glb tris', len(I)//3, 'usd tris', len(ui)//3)
# Corner-by-corner in authored order.
exact = maxd = maxuv = maxn = 0
for c in range(len(I)):
    g = P[I[c]]; u = tuple(up[ui[c]])
    d = max(abs(g[k]-u[k]) for k in range(3)); maxd = max(maxd, d); exact += d == 0
    gu = UV[I[c]]; uu = ust[ui[c]]
    maxuv = max(maxuv, abs(gu[0]-uu[0]), abs((1-gu[1])-uu[1]))
    maxn = max(maxn, max(abs(N[I[c]][k]-un[ui[c]][k]) for k in range(3)))
print('corners', len(I), 'exact position', exact, 'max position diff', maxd, 'max uv diff (glb v flipped)', maxuv, 'max normal diff', maxn)
used = set(ui); print('usd points used', len(used), 'of', len(up), 'glb vertices used', len(set(I)), 'of', len(P))
unused = sorted(set(range(len(up))) - used); print('unused usd points', unused[:10])
# Distinct (position, uv, normal) combinations in USD.
print('usd distinct points', len(set(tuple(p) for p in up)), 'glb distinct', len(set(P)))
