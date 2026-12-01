"""Author the composition fixtures with OpenUSD and record the stage OpenUSD composes from them.

Run with OpenUSD 26.11's Python API (`pip install usd-core`):

    python3 generate-composition.py

Writes the same layers twice, as USDA text in `composition-text/` and as Crate in `composition-crate/`, all named
`.usd` so their asset paths are the same, and `composition-reference.json`: every prim OpenUSD composes from
`root.usd` (instance proxies included, classes left out), its type, and each attribute's value at the default time
and at several time codes, as flat lists of numbers (or strings).
"""
from pathlib import Path
import json
import shutil

from pxr import Sdf, Usd

here = Path(__file__).parent

LAYERS = {
    # Classes, inherits (local and implied), specializes, instancing and references with layer offsets.
    "root.usd": '''#usda 1.0
(
    defaultPrim = "World"
    endTimeCode = 40
    startTimeCode = 0
    subLayers = [
        @anim.usd@ (offset = 10; scale = 2)
    ]
)

class "_class_Tree"
{
    double height = 3
    double leaves = 100
}

def Xform "World"
{
    def Xform "Oak" (
        inherits = </_class_Tree>
    )
    {
    }

    def Xform "Pine" (
        inherits = </_class_Tree>
    )
    {
        double height = 5
    }

    def Xform "Birch" (
        references = @asset.usd@
    )
    {
    }

    def Xform "Shiny" (
        references = @asset.usd@</Coating>
        specializes = </World/Material>
    )
    {
    }

    def Xform "Material"
    {
        double roughness = 0.5
        double sheen = 0.25
    }

    def Xform "Forest"
    {
        def Xform "First" (
            instanceable = true
            references = @asset.usd@
        )
        {
            over "Trunk"
            {
                double girth = 9
            }
        }

        def Xform "Second" (
            instanceable = true
            references = @asset.usd@
        )
        {
            double leaves = 7
        }
    }

    def Xform "Clock" (
        references = @anim.usd@</Ticker> (offset = 5; scale = 0.5)
    )
    {
    }

    def Xform "Clipped" (
        clips = {
            dictionary default = {
                double2[] active = [(0, 0), (12, 1)]
                asset[] assetPaths = [@clip1.usd@, @clip2.usd@]
                string primPath = "/Model"
                double2[] times = [(0, 0), (40, 20)]
            }
        }
    )
    {
        double still = 4
        double pulse

        def Xform "Part"
        {
            double spin
        }
    }
}
''',
    "asset.usd": '''#usda 1.0
(
    defaultPrim = "Tree"
)

class "_class_Tree"
{
    double height = 1
    double width = 2
}

def Xform "Tree" (
    inherits = </_class_Tree>
)
{
    double leaves = 50

    def Xform "Trunk"
    {
        double girth = 1.5
    }
}

def Xform "Coating"
{
    double roughness = 0.9
}
''',
    "anim.usd": '''#usda 1.0

over "World"
{
    def Xform "Ticker"
    {
        double tick.timeSamples = {
            0: 0,
            10: 10,
        }
    }
}

def Xform "Ticker"
{
    double tock.timeSamples = {
        0: 1,
        4: 3,
    }
}
''',
    "clip1.usd": '''#usda 1.0

def Xform "Model"
{
    double pulse.timeSamples = {
        0: 0,
        5: 10,
        10: 0,
    }

    def Xform "Part"
    {
        double spin.timeSamples = {
            0: 0,
            10: 90,
        }
    }
}
''',
    "clip2.usd": '''#usda 1.0

def Xform "Model"
{
    double pulse.timeSamples = {
        0: 100,
        20: 200,
    }

    def Xform "Part"
    {
        double spin.timeSamples = {
            0: 180,
            20: 360,
        }
    }
}
''',
}

for folder, fmt in [("composition-text", "usda"), ("composition-crate", "usdc")]:
    directory = here / folder
    shutil.rmtree(directory, ignore_errors=True)
    directory.mkdir()
    for name, text in LAYERS.items():
        layer = Sdf.Layer.CreateAnonymous(".usda")
        assert layer.ImportFromString(text), name
        assert layer.Export(str(directory / name), args={"format": fmt}), name

TIMES = [0.0, 3.0, 7.5, 10.0, 12.0, 15.0, 20.0, 26.0, 30.0, 40.0]


def flat(value):
    if value is None:
        return None
    if isinstance(value, (bool, int, float)):
        return [float(value)]
    if isinstance(value, str):
        return [value]
    try:
        items = list(value)
    except TypeError:
        return [str(value)]
    result = []
    for item in items:
        result += flat(item) or []
    return result


def record(folder):
    stage = Usd.Stage.Open(str(here / folder / "root.usd"))
    prims = {}
    for prim in Usd.PrimRange.Stage(stage, Usd.TraverseInstanceProxies()):
        attributes = {}
        for attribute in prim.GetAttributes():
            # Schema fallbacks aren't composed opinions.
            if not attribute.HasValue() or attribute.GetResolveInfo().GetSource() == Usd.ResolveInfoSourceFallback:
                continue
            attributes[attribute.GetName()] = {
                "default": flat(attribute.Get(Usd.TimeCode.Default())),
                "times": {str(t): flat(attribute.Get(t)) for t in TIMES},
            }
        prims[str(prim.GetPath())] = {"type": str(prim.GetTypeName()), "attributes": attributes}
    return prims


text, crate = record("composition-text"), record("composition-crate")
assert text == crate, "the two formats compose differently"
(here / "composition-reference.json").write_text(json.dumps({"times": TIMES, "prims": text}, indent=1, sort_keys=True) + "\n")
print("wrote composition-text/, composition-crate/ and composition-reference.json")
