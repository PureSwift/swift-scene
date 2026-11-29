"""Generate the small independent scalar fixture with OpenUSD 26.11 (not needed by tests)."""
import os
os.environ['USD_WRITE_NEW_USDC_FILES_AS_VERSION'] = '0.8.0'
from pathlib import Path
from pxr import Usd, Sdf, Gf
path = Path(__file__).with_name('scalar-values.usdc')
stage = Usd.Stage.CreateNew(str(path))
prim = stage.DefinePrim('/Values')
for name, kind, value in [
    ('signedWide', Sdf.ValueTypeNames.Int64Array, [i * 5000000000 - 40000000000 for i in range(40)]),
    ('unsignedWide', Sdf.ValueTypeNames.UInt64Array, [i * 4000000000000 for i in range(40)] + [18446744073709551615]),
    ('signedNarrow', Sdf.ValueTypeNames.Int64Array, [-7, 3, 100000, -100000] * 8),
    ('halfIntegers', Sdf.ValueTypeNames.HalfArray, list(range(-16, 16))),
    ('floatIntegers', Sdf.ValueTypeNames.FloatArray, list(range(-16, 16))),
    ('doubleIntegers', Sdf.ValueTypeNames.DoubleArray, list(range(-16, 16))),
    ('halfLookup', Sdf.ValueTypeNames.HalfArray, [0.125, -0.25, 0.5] * 16),
    ('floatLookup', Sdf.ValueTypeNames.FloatArray, [0.125, -0.25, 0.5] * 16),
    ('doubleLookup', Sdf.ValueTypeNames.DoubleArray, [0.125, -0.25, 0.5] * 16),
    ('indices', Sdf.ValueTypeNames.IntArray, list(range(64))),
    ('unsignedIndices', Sdf.ValueTypeNames.UIntArray, [4294967295, 0, 2147483648] * 16),
    ('smallIndices', Sdf.ValueTypeNames.IntArray, [-1, 2, -3]),
    ('points', Sdf.ValueTypeNames.Point3fArray, [Gf.Vec3f(0.25, 0.5, 1), Gf.Vec3f(-1, 2, 3)]),
    ('labels', Sdf.ValueTypeNames.TokenArray, ['one', 'two']),
    ('emptyPoints', Sdf.ValueTypeNames.Point3fArray, []),
    ('matrix2', Sdf.ValueTypeNames.Matrix2d, Gf.Matrix2d(1.25, 2, 3, 4.5)),
    ('matrix3', Sdf.ValueTypeNames.Matrix3d, Gf.Matrix3d(1, 2, 3, 4, 5.25, 6, 7, 8, 9)),
    ('matrix4', Sdf.ValueTypeNames.Matrix4d, Gf.Matrix4d(1, 0, 0, 0, 0, 2, 0, 0, 0, 0, 3, 0, 4.25, 5.5, 6.75, 1)),
    ('diagonal2', Sdf.ValueTypeNames.Matrix2d, Gf.Matrix2d(-2)),
    ('diagonal3', Sdf.ValueTypeNames.Matrix3d, Gf.Matrix3d(3)),
    ('diagonal4', Sdf.ValueTypeNames.Matrix4d, Gf.Matrix4d(1)),
    ('quatd', Sdf.ValueTypeNames.Quatd, Gf.Quatd(0.5, Gf.Vec3d(0.125, -0.25, 0.75))),
    ('quatf', Sdf.ValueTypeNames.Quatf, Gf.Quatf(0.5, Gf.Vec3f(0.125, -0.25, 0.75))),
    ('quath', Sdf.ValueTypeNames.Quath, Gf.Quath(0.5, Gf.Vec3h(0.125, -0.25, 0.75))),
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


# Prim hierarchy, metadata dictionaries and list operations.
structure = Path(__file__).with_name('structure-values.usdc')
stage = Usd.Stage.CreateNew(str(structure))
a = stage.DefinePrim('/A')
b = stage.DefinePrim('/B')
a.SetCustomDataByKey('note', 'hi')
a.SetCustomDataByKey('nested:count', 3)
a.SetAssetInfo({'name': 'asset', 'version': '1.0'})
out = a.CreateAttribute('out', Sdf.ValueTypeNames.Float)
out.Set(2.5)
out.SetCustomDataByKey('k', 1.5)
b.CreateAttribute('in', Sdf.ValueTypeNames.Float).AddConnection('/A.out')
targets = b.CreateRelationship('targets')
targets.AddTarget('/A')
targets.AddTarget('/A.out')
stage.GetRootLayer().Save()

# Variant sets, which the stage builder must reject rather than flatten.
variantFixture = Path(__file__).with_name('variants-values.usdc')
stage = Usd.Stage.CreateNew(str(variantFixture))
v = stage.DefinePrim('/V')
variants = v.GetVariantSets().AddVariantSet('look')
variants.AddVariant('red')
variants.AddVariant('blue')
variants.SetVariantSelection('red')
with variants.GetVariantEditContext():
    stage.DefinePrim('/V/Inside')
stage.GetRootLayer().Save()
