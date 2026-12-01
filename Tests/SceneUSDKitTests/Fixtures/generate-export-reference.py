"""Record how OpenUSD flattens and packages stages, for SceneUSDKit's `StageExportTests`.

Run with OpenUSD 26.11's Python API (`pip install -r Tests/SceneUSDTests/Fixtures/requirements.txt`) from the
repository root:

    python3 Tests/SceneUSDKitTests/Fixtures/generate-export-reference.py

Writes to `export-reference.json`:

- `flattened`: for each stage `generate-stage-reference.py` composes (by path from the repository root), with
  payloads loaded and not, the layer `UsdStage.Flatten` makes (without the comment `Export` adds), recorded as
  `generate-sdf-reference.py` records layers.
- `packages`: for each layer below, the files `UsdUtils.CreateNewUsdzPackage` puts in a package made from it, the
  first one first, and each layer in it, recorded the same way.

Asset paths OpenUSD makes absolute are recorded from the repository root.
"""
from pathlib import Path
import json
import tempfile
import zipfile

from pxr import Sdf, Usd, UsdUtils

root = Path(__file__).resolve().parents[3]


def shared(script, end):
    """The definitions in another generator, up to `end`."""
    path = Path(__file__).with_name(script)
    source = path.read_text()
    namespace = {"__file__": str(path)}
    exec(compile(source[:source.index(end)], str(path), "exec"), namespace)
    return namespace


record_layer = shared("generate-sdf-reference.py", "reference = {path")["record_layer"]
STAGES = shared("generate-stage-reference.py", "FLAGS = ")["FILES"]
PACKAGES = [
    "Tests/SceneUSDKitTests/Fixtures/package/proj/root.usda",
    "Tests/SceneUSDKitTests/Fixtures/stage/root.usda",
    "Tests/SceneUSDTests/Fixtures/composition-text/root.usd",
    "Tests/SceneUSDTests/Fixtures/hardening/root.usda",
    "Tests/SceneUSDTests/Fixtures/preview-surface.usda",
]
LAYER_EXTENSIONS = (".usd", ".usda", ".usdc")


def flattened(path, load):
    stage = Usd.Stage.Open(str(root / path), load)
    return record_layer(stage.Flatten(False))


def package(path):
    with tempfile.TemporaryDirectory() as directory:
        output = str(Path(directory) / "package.usdz")
        UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(root / path)), output)
        entries = [info.filename for info in zipfile.ZipFile(output).infolist()]
        layers = {entry: record_layer(Sdf.Layer.FindOrOpen(output + "[" + entry + "]"))
                  for entry in entries if entry.endswith(LAYER_EXTENSIONS)}
        return {"entries": entries, "layers": layers}


reference = {
    "flattened": {path: {"loaded": flattened(path, Usd.Stage.LoadAll), "unloaded": flattened(path, Usd.Stage.LoadNone)}
                  for path in STAGES},
    "packages": {path: package(path) for path in PACKAGES},
}
text = json.dumps(reference, indent=1, sort_keys=True).replace(str(root) + "/", "")
(Path(__file__).parent / "export-reference.json").write_text(text + "\n")
print(f"wrote export-reference.json: {len(reference['flattened'])} stages, {len(reference['packages'])} packages")
