"""Record what OpenUSD makes of the USD Working Group's sample assets, for `USDSampleAssetTests`.

Run with OpenUSD 26.11's Python API (`pip install usd-core`) on the assets `Tools/fetch-usd-wg-assets.sh` fetches
from https://github.com/usd-wg/assets (or a checkout of it):

    python3 generate-usd-wg-reference.py <directory>

Writes `usd-wg-reference.json`: the commit, and for each `.usd`, `.usda`, `.usdc` and `.usdz` file (by path in the
checkout) whether OpenUSD opens it without composition errors and, if it does, every gprim OpenUSD draws for the
`default` and `proxy` purposes at the stage's start time code, by path:
- `range`: the local bounds of its points (or the analytic extent of an implicit surface), min then max;
- `matrix`: its transform to the stage's root, row-major as OpenUSD's `GfMatrix4d`;
- `materials`: the names of the materials bound for the `preview` purpose to its faces, sorted: the gprim's own for
  faces no `materialBind` subset claims, and each subset's; an empty name for none, and `-` for a material without
  a universal UsdPreviewSurface surface;
- `skinned`: whether UsdSkel deforms it, so its points at rest aren't the drawn ones.
A point instancer's descendants are drawn only as its prototypes: each instance's gprims are recorded as
`<instancer>/instance_<index>/<prototype>/…`.
Files OpenUSD can't open, or opens with composition errors, record only `opens: false`; each file is read in a
process of its own, since OpenUSD crashes on some.
"""
from pathlib import Path
import json
import subprocess
import sys

from pxr import Usd, UsdGeom, UsdShade, UsdSkel

here = Path(__file__).resolve().parent

PURPOSES = [UsdGeom.Tokens.default_, UsdGeom.Tokens.proxy]


def rounded(values):
    return [float(f"{v:.6g}") for v in values]


def material_name(material):
    if not material:
        return ""
    surface = material.ComputeSurfaceSource()
    shader = surface[0] if surface else None
    if not shader or shader.GetIdAttr().Get() != "UsdPreviewSurface":
        return "-"
    return material.GetPrim().GetName()


def bound(prim):
    return UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial(UsdShade.Tokens.preview)[0]


SHAPES = ("Cube", "Sphere", "Cylinder", "Cylinder_1", "Cone", "Capsule", "Capsule_1", "Plane")


def drawn(prim, time):
    imageable = UsdGeom.Imageable(prim)
    return imageable.ComputePurpose() in PURPOSES and imageable.ComputeVisibility(time) != UsdGeom.Tokens.invisible


def in_instancer(prim):
    """Whether an ancestor is a point instancer, which draws its descendants only as prototypes."""
    parent = prim.GetParent()
    while parent:
        if parent.IsA(UsdGeom.PointInstancer):
            return True
        parent = parent.GetParent()
    return False


def entry(prim, time, matrix):
    """The gprim's record, or None when it draws nothing."""
    if prim.IsA(UsdGeom.Mesh):
        points = UsdGeom.Mesh(prim).GetPointsAttr().Get(time)
        if not points or not UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get(time):
            return None
        extent = UsdGeom.PointBased.ComputeExtent(points)
    elif prim.GetTypeName() in SHAPES:
        extent = UsdGeom.Boundable.ComputeExtentFromPlugins(UsdGeom.Boundable(prim), time)
    else:
        return None
    names = set()
    subsets = UsdShade.MaterialBindingAPI(prim).GetMaterialBindSubsets() if prim.IsA(UsdGeom.Mesh) else []
    claimed = set()
    for subset in subsets:
        names.add(material_name(bound(subset.GetPrim())))
        claimed.update(subset.GetIndicesAttr().Get(time) or [])
    counts = UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get(time) if prim.IsA(UsdGeom.Mesh) else [0]
    if not subsets or len(claimed) < len(counts):
        names.add(material_name(bound(prim)))
    return {
        "range": rounded(list(extent[0]) + list(extent[1])),
        "matrix": rounded([matrix[r][c] for r in range(4) for c in range(4)]),
        "materials": sorted(names),
        "skinned": bool(UsdSkel.BindingAPI(prim).GetInheritedSkeleton()),
    }


def record(path):
    try:
        stage = Usd.Stage.Open(str(path))
    except Exception:
        return {"opens": False}
    if stage is None or stage.GetCompositionErrors():
        return {"opens": False}
    time = Usd.TimeCode(stage.GetStartTimeCode())
    xforms = UsdGeom.XformCache(time)
    gprims = {}
    for prim in Usd.PrimRange.Stage(stage, Usd.TraverseInstanceProxies()):
        if not prim.IsA(UsdGeom.Gprim) or in_instancer(prim) or not drawn(prim, time):
            continue
        if record := entry(prim, time, xforms.GetLocalToWorldTransform(prim)):
            gprims[str(prim.GetPath())] = record
    # Each point instance draws its prototype's gprims, as `<instancer>/instance_<index>/<prototype>/…`.
    for instancer in Usd.PrimRange.Stage(stage, Usd.TraverseInstanceProxies()):
        if not instancer.IsA(UsdGeom.PointInstancer) or in_instancer(instancer) or not drawn(instancer, time):
            continue
        api = UsdGeom.PointInstancer(instancer)
        transforms = api.ComputeInstanceTransformsAtTime(time, time)
        mask = api.ComputeMaskAtTime(time)
        prototypes = api.GetPrototypesRel().GetTargets()
        world = xforms.GetLocalToWorldTransform(instancer)
        # The transforms leave out hidden instances.
        visible = -1
        for index, prototype in enumerate(api.GetProtoIndicesAttr().Get(time) or []):
            if mask and not mask[index]:
                continue
            visible += 1
            root = stage.GetPrimAtPath(prototypes[prototype])
            base = xforms.GetLocalToWorldTransform(root).GetInverse()
            for prim in Usd.PrimRange(root, Usd.TraverseInstanceProxies()):
                if not prim.IsA(UsdGeom.Gprim) or not drawn(prim, time):
                    continue
                # The instance transforms include the prototype's own.
                matrix = xforms.GetLocalToWorldTransform(prim) * base * transforms[visible] * world
                name = f"{instancer.GetPath()}/instance_{index}/{root.GetName()}{str(prim.GetPath())[len(str(root.GetPath())):]}"
                if record := entry(prim, time, matrix):
                    gprims[name] = record
    return {"opens": True, "gprims": gprims}


def write(path, header, files):
    """Writes the files' records as JSON after `header`'s entries, one line per gprim to keep it small and its diffs
    readable."""
    lines = ["{"] + [f' {json.dumps(key)}: {json.dumps(value)},' for key, value in header.items()] + [' "files": {']
    for index, (name, record_) in enumerate(sorted(files.items())):
        comma = "," if index < len(files) - 1 else ""
        if not record_["opens"]:
            lines.append(f'  {json.dumps(name)}: {{"opens": false}}{comma}')
            continue
        gprims = sorted(record_["gprims"].items())
        lines.append(f'  {json.dumps(name)}: {{"opens": true, "gprims": {{')
        for g, (path_, gprim) in enumerate(gprims):
            lines.append(f'   {json.dumps(path_)}: {json.dumps(gprim, sort_keys=True, separators=(",", ":"))}{"," if g < len(gprims) - 1 else ""}')
        lines.append(f'  }}}}{comma}')
    lines += [" }", "}"]
    path.write_text("\n".join(lines) + "\n")


def main():
    checkout = Path(sys.argv[1]).resolve()
    if len(sys.argv) > 2:
        # One file, in its own process, since OpenUSD crashes on some (`timeCodesPerSecond = 0`).
        print(json.dumps(record(Path(sys.argv[2]))))
        return
    marker = checkout / "COMMIT"
    commit = marker.read_text().strip() if marker.exists() else subprocess.run(
        ["git", "-C", str(checkout), "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
    files = {}
    for path in sorted(checkout.rglob("*")):
        if ".git" in path.parts or path.suffix not in (".usd", ".usda", ".usdc", ".usdz"):
            continue
        run = subprocess.run([sys.executable, __file__, str(checkout), str(path)], capture_output=True, text=True)
        files[str(path.relative_to(checkout))] = json.loads(run.stdout) if run.returncode == 0 else {"opens": False}
    write(here / "usd-wg-reference.json", {"commit": commit}, files)
    print(f"wrote usd-wg-reference.json: {len(files)} files, {sum(f['opens'] for f in files.values())} open")


if __name__ == "__main__":
    main()
