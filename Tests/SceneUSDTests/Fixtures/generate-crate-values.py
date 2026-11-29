"""Generate the small independent scalar fixture with OpenUSD 26.11 (not needed by tests)."""
import os
os.environ['USD_WRITE_NEW_USDC_FILES_AS_VERSION'] = '0.8.0'
from pathlib import Path
from pxr import Usd, Sdf, Gf
path = Path(__file__).with_name('scalar-values.usdc')
stage = Usd.Stage.CreateNew(str(path))
prim = stage.DefinePrim('/Values')
for name, kind, value in [
    ('enabled', Sdf.ValueTypeNames.Bool, True),
    ('signed', Sdf.ValueTypeNames.Int64, -5000000000),
    ('unsigned', Sdf.ValueTypeNames.UInt64, 18446744073709551615),
    ('precise', Sdf.ValueTypeNames.Double, 1.23456789012345),
    ('factor', Sdf.ValueTypeNames.Float, 0.25),
    ('label', Sdf.ValueTypeNames.String, 'Cyber Warrior'),
    ('texture', Sdf.ValueTypeNames.Asset, Sdf.AssetPath('./texture.png')),
    ('axis', Sdf.ValueTypeNames.Token, 'Y'),
    ('direction', Sdf.ValueTypeNames.Float3, Gf.Vec3f(-1, 2, 3)),
    ('position', Sdf.ValueTypeNames.Double3, Gf.Vec3d(0.125, -0.25, 12345.6789)),
]:
    prim.CreateAttribute(name, kind).Set(value)
stage.GetRootLayer().Save()
