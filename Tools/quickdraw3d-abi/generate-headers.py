#!/usr/bin/env python3
"""Generates QuickDraw 3D 1.6's C headers, under Apple's names, for the C ABI.

    python3 Tools/quickdraw3d-abi/generate-headers.py <Quesa>/SDK/Includes/Quesa

Quesa's headers (BSD) declare QuickDraw 3D's API and Quesa's own extensions to it. This takes each QuesaX.h, keeps
what QuickDraw 3D declares (QUESA_ALLOW_QD3D_EXTENSIONS off, and none of Quesa's Cocoa, Win32 or X11 sections),
and writes it as QD3DX.h, with QD3D.h's platform discovery replaced by preamble.h. Functions Quesa added without its
switch, which aren't in Apple's QuickDraw3DLib, are taken out by name, and then the comments of everything taken out.
Quesa left out QuickDraw 3D's classic Macintosh API, and renamed some of Apple's constants, so each
additions/QD3DX.h, declared from Apple's QuickDraw 3D documentation, is added to its header before the C++ postamble.
Where Quesa changed a 1.6 value, it's put back.

The headers are committed, so building needs neither Quesa nor this script; run it again to pick up a new Quesa.
"""

import pathlib
import re
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
OUTPUT = ROOT / "Sources" / "CQuickDraw3D" / "include"

# Quesa's headers that QuickDraw 3D has, under Apple's names.
HEADERS = [
    "Quesa", "QuesaCamera", "QuesaCustomElements", "QuesaDrawContext", "QuesaErrors", "QuesaExtension",
    "QuesaGeometry", "QuesaGroup", "QuesaIO", "QuesaLight", "QuesaMath", "QuesaMemory", "QuesaPick",
    "QuesaRenderer", "QuesaSet", "QuesaShader", "QuesaStorage", "QuesaString", "QuesaStyle", "QuesaTransform",
    "QuesaView",
]

# What unifdef settles: QuickDraw 3D's API only, on no particular platform.
UNIFDEF = [
    "-DQUESA_ALLOW_QD3D_EXTENSIONS=0",
    "-DQUESA_ALLOW_INLINE_APIS=0",
    "-DQUESA_OS_MACINTOSH=0",
    "-DQUESA_OS_COCOA=0",
    "-DQUESA_OS_WIN32=0",
    "-DQUESA_OS_UNIX=0",
]

# Quesa's extensions its switch doesn't cover, which use types only the extensions declare.
REMOVALS = {
    # Quesa's custom elements, from its triangle strips on: QuickDraw 3D's library has only the name, URL and wire
    # elements.
    "QuesaCustomElements": [
        r"/\*!\n\t@constant\tkQ3ClassNameCustomElementTriangleStrip\n.*?\"Quesa:HalfspaceFog\"\n",
        r"/\*!\n\t@struct\t\tTCEHalfspaceFogData\n.*?\n} TCEHalfspaceFogData;\n",
        r"/\*!\n\t@functiongroup\tTriangle strip element\n.*?(?=//=+\n//\s+C\+\+ postamble\n)",
    ],
    "QuesaRenderer": [r"/\*!\n\t@struct\t\tTQ3RendererPassInfo.*?\n};\n"],
    # What only the functions in QUESA_FUNCTIONS use.
    "QuesaCamera": [
        r"/\*!\n\t@enum\t\tTQ3FisheyeCroppingFormat\n.*?\n} TQ3FisheyeCroppingFormat;\n\n",
        r"/\*!\n\t@enum\t\tTQ3FisheyeMappingFunction\n.*?\n} TQ3FisheyeMappingFunction;\n\n",
        r"/\*!\n\t@struct\t\t\tTQ3FisheyeCameraData\n.*?\n} TQ3FisheyeCameraData;\n\n",
    ],
    "QuesaStorage": [r"/\*!\n\t@enum\t\tTQ3StorageOpenness\n.*?\n} TQ3StorageOpenness;\n\n"],
    # What the comments say of Quesa's own names.
    "Quesa": [
        r"  However, you can attach an object property of type\n \*\t\tkQ3RendererPropertyConvert.*?(?=\n \*\n)",
        r" \*\t\tThe function call <code>Q3Shape_SetSet\( o, s \)</code> is equivalent to\n[^\n]*\n",
    ],
    "QuesaIO": [
        r" \*\n \*\t\tCurrently, Quesa cannot actually write in text.*?"
        r"kQ3FileModeNormal \+ kQ3FileModeSwap\.\n(?= \*\n)",
    ],
    "QuesaLight": [r" or kQ3NoticeBrightnessLessThanZero"],
}

# The functions Quesa added that its switch doesn't cover: none is in Apple's QuickDraw3DLib.
QUESA_FUNCTIONS = {
    "Quesa": [
        "Q3LogMessage", "Q3CloseLog", "Q3SetDebugMode", "Q3Object_GetWeakReference", "Q3Object_ReleaseWeakReference",
        "Q3Shared_SetEditIndex", "Q3Shared_SetEditIndexLocked", "Q3Shared_IsEditIndexLocked",
    ],
    "QuesaCamera": [
        "Q3Camera_TransformViewToFrustum", "Q3Camera_TransformFrustumToView", "Q3Camera_IsBoundingBoxVisible",
        "Q3AllSeeingCamera_New", "Q3FisheyeCamera_New", "Q3FisheyeCamera_GetData", "Q3FisheyeCamera_SetData",
        "Q3FisheyeCamera_CalcAngleOfView", "Q3FisheyeCamera_CalcFocalLength",
    ],
    "QuesaDrawContext": ["Q3GenericDrawContext_New"],
    "QuesaGeometry": [
        "Q3GeneralPolygon_GetNumContours", "Q3GeneralPolygon_GetNumVertices", "Q3TriMesh_New_NoCopy",
        "Q3TriMesh_GetNakedGeometry", "Q3TriMesh_SetNakedGeometry",
    ],
    "QuesaLight": ["Q3PointLight_GetRadius", "Q3PointLight_SetRadius"],
    "QuesaPick": ["Q3Pick_GetFaceTolerance", "Q3Pick_SetFaceTolerance"],
    "QuesaShader": ["Q3NondirectionalIllumination_New"],
    "QuesaStorage": [
        "Q3Storage_Open", "Q3Storage_Close", "Q3Storage_GetOpenness", "Q3MemoryStorage_NewNoCopy",
        "Q3FileStreamStorage_New", "Q3FileStreamStorage_Get", "Q3FileStreamStorage_Set",
    ],
    "QuesaView": ["Q3View_GetIlluminationShaderState"],
}

# Values Quesa changed from QuickDraw 3D 1.6's, as (pattern, replacement), each expected once.
SUBSTITUTIONS = {
    # The example opens its file with Quesa's path storage.
    "QuesaIO": [(r"Q3PathStorage_New", "Q3UnixPathStorage_New")],
    # 1.6 counts the attribute types up to the surface shader (11); Quesa's count takes in its emissive colour
    # and metallic attributes.
    "QuesaSet": [(r"(kQ3AttributeTypeNumTypes\s+= )14,(\s+)// N/A",
                  r"\g<1>12,\g<2>// N/A, as QuickDraw 3D 1.6 counts them")],
}

# Where a header's additions go, when it uses them before the C++ postamble.
INSERT_BEFORE = {
    "QuesaRenderer": "Windows types",
}

NOTE = """/*  Generated by Tools/quickdraw3d-abi/generate-headers.py from Quesa's {source}: QuickDraw 3D 1.6's API,
    without Quesa's extensions{additions}. Don't edit; change the script or its additions and run it again.
*/
"""


def apple_name(quesa: str) -> str:
    return "QD3D" + quesa[len("Quesa"):]


def section(text: str, title: str) -> int:
    """The offset of the `//====` rule that opens a section titled `title`."""
    match = re.search(r"//=+\n//\s+" + re.escape(title) + r"\n", text)
    if not match:
        sys.exit(f"no '{title}' section")
    return match.start()


def without_function(text: str, function: str, source: str) -> str:
    """The header without a function's declaration and the comment that documents it."""
    found = re.findall(r"Q3_EXTERN_API_C\s*\([^()]*\)\s*" + function + r"\s*\([^;]*?\)\s*;\n*", text)
    if len(found) != 1:
        sys.exit(f"{source}: expected one declaration of {function}, found {len(found)}")
    before, after = text.split(found[0])
    start = before.rfind("/*!")
    comment = before[start:]
    if not comment.rstrip().endswith("*/") or comment.count("*/") != 1 or not re.search(rf"\b{function}\b", comment):
        sys.exit(f"{source}: {function} has no comment of its own")
    return before[:start] + after


def tidy(text: str, source: str) -> str:
    """The header without what unifdef leaves of Quesa's own API: the comments documenting what's no longer declared,
    the notes of inline forms there aren't, and the headings with nothing under them."""
    code = re.sub(r"/\*.*?\*/|//[^\n]*", "", text, flags=re.DOTALL)
    declared = set(re.findall(r"\w+", code))

    def documented(match: re.Match) -> str:
        comment, after = match.group(1), match.string[match.end():match.end() + 2]
        name = re.search(r"@(?:function|struct|enum|typedef)\b\s*\*?\s*((?:T?Q3|CE)\w+)", comment)
        if not name or name.group(1) in declared:
            return match.group(0)
        if after and after not in ("/*", "//") and not after.startswith("#"):
            # The comment of the declaration below it, under another name.
            print(f"{source}: the comment for {name.group(1)} is above something else")
            return match.group(0)
        return ""

    text = re.sub(r"(/\*!(?:(?!\*/).)*\*/)\s*", documented, text, flags=re.DOTALL)
    def constant(match: re.Match) -> str:
        return match.group(0) if match.group(1) in declared else ""

    text = re.sub(r"^[ \t]*\*?[ \t]*@constant[ \t]+(kQ3\w+)[^\n]*\n(?:(?![^\n]*(?:@|\*/))[^\n]*\n)*", constant, text,
                  flags=re.MULTILINE)
    text = re.sub(r" \*\s+Available in inline form as \w+\.\n(?: \*[ \t]*\n)?", "", text)

    heading = r"//=+\n//[^\n]*\n//-+\n"
    group = r"/\*!\s*@functiongroup[ \t]+\w[^\n]*\n\s*\*/"
    count = 1
    while count:
        # A group's end is the next group or heading, and a heading's the next heading.
        text, groups = re.subn(group + r"\s*(?=/\*!\s*@functiongroup|// Work around|//===)", "", text)
        text, headings = re.subn(heading + r"\s*(?=//===)", "", text)
        count = groups + headings
    return re.sub(r"\n{7,}", "\n" * 6, text)


def generate(source: pathlib.Path, name: str) -> str:
    text = source.read_text(encoding="utf-8", errors="replace")

    if name == "Quesa":
        start, end = section(text, "Platform Discovery"), section(text, "Platform independent pre-amble")
        text = text[:start] + (HERE / "preamble.h").read_text() + "\n\n\n" + text[end:]

    # Quesa refuses to sit beside Apple's headers; these are Apple's headers.
    text = re.sub(r"// Disable QD3D header\n#if defined\(__QD3D\w*__\)\n#error\n#endif\n", "", text)

    result = subprocess.run(["unifdef", *UNIFDEF], input=text, capture_output=True, text=True)
    if result.returncode > 1:
        sys.exit(f"unifdef failed on {source.name}: {result.stderr}")
    text = result.stdout

    if name == "Quesa":
        # Quesa fixes its enums' types only for C++ and Objective-C, where Clang on Apple's platforms always is. In C
        # elsewhere they'd have none, so Swift would import their constants with other types than on a Mac: Clang
        # fixes them in C too.
        old = "#if QUESA_CPP11 || __has_feature(objc_fixed_enum)"
        if text.count(old) != 1:
            sys.exit(f"{source.name}: expected one '{old}'")
        text = text.replace(old, old + " || __has_extension(c_fixed_enum)")

    text = re.sub(r'#include "Quesa(\w*)\.h"', r'#include "QD3D\1.h"', text)
    text = re.sub(r"\bQUESA_(\w+)_HDR\b", r"QD3D_\1_HDR", text)
    text = text.replace("QUESA_HDR", "QD3D_HDR")

    # Quesa marks some returned objects, positions and classes _Nonnull, but QuickDraw 3D returns NULL from any
    # function that fails to make or find one. A returned pointer, such as a math function's result, stays _Nonnull.
    text = re.sub(r"(Q3_EXTERN_API_C\s*\(\s*\w+)\s+_Nonnull(\s*\))", r"\1 _Nullable\2", text)

    for pattern in REMOVALS.get(name, []):
        text, count = re.subn(pattern, "", text, flags=re.DOTALL)
        if count != 1:
            sys.exit(f"{source.name}: expected one match of {pattern!r}, found {count}")

    for function in QUESA_FUNCTIONS.get(name, []):
        text = without_function(text, function, source.name)

    for pattern, replacement in SUBSTITUTIONS.get(name, []):
        text, count = re.subn(pattern, replacement, text)
        if count != 1:
            sys.exit(f"{source.name}: expected one match of {pattern!r}, found {count}")

    additions = HERE / "additions" / f"{apple_name(name)}.h"
    if additions.exists():
        at = section(text, INSERT_BEFORE.get(name, "C++ postamble"))
        text = text[:at] + additions.read_text() + "\n\n\n\n\n" + text[at:]

    note = NOTE.format(source=source.name, additions=", with what Apple declares and Quesa left out added"
                       if additions.exists() else "")
    return note + tidy(text, source.name)


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    quesa = pathlib.Path(sys.argv[1])
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for name in HEADERS:
        (OUTPUT / f"{apple_name(name)}.h").write_text(generate(quesa / f"{name}.h", name))
    print(f"wrote {len(HEADERS)} headers to {OUTPUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
