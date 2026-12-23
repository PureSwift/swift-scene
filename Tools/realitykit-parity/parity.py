#!/usr/bin/env python3
"""Compares Apple's RealityKit API with SceneReality's, or its USDKit's with SceneUSDKit's, from the compiler's symbol graphs of each.

usage: parity.py <apple graphs> <our graphs> [--types | --missing PREFIX... | --declarations PREFIX... | --overloads |
                                             --conformances]

Symbols match by their path, or that of a type they're inherited from or an alias names, and argument labels ("Entity.move(to:relativeTo:)"), so a match says the name is there,
not that its types or behaviour are the same. Deprecated, obsoleted and underscored symbols aren't counted, nor are
those conformances write by themselves (==, hash, raw values, Codable).

Overloads whose labels are the same count once, so --overloads lists where Apple has more of them than we do. A generic one
can stand for several of theirs, and one that returns at once for an async one, so what it lists is to be read, not zero.

--conformances lists the protocols Apple's types conform to and ours of the same name don't.
"""
import collections, glob, json, os, sys

# Extensions of these modules' types are theirs to name, so the module isn't part of a path.
CONFORMANCES = {"==(_:_:)", "!=(_:_:)", "hash(into:)", "hashValue", "rawValue", "RawValue", "init(rawValue:)", "init(from:)",
                "encode(to:)", "ArrayLiteralElement", "Element", "Iterator", "Index", "Indices", "SubSequence", "allCases", "AllCases", "StringLiteralType", "ExtendedGraphemeClusterLiteralType", "UnicodeScalarLiteralType",
                "FloatLiteralType", "StringInterpolation"}

overloads = collections.defaultdict(set)

def symbols(directory):
    found = {}
    for path in sorted(glob.glob(os.path.join(directory, "*.symbols.json"))):
        graph = json.load(open(path))
        # What's missing from another platform counts on this one.
        platform = graph["module"]["platform"]["operatingSystem"]["name"]
        domains = ("*", {"macosx": "macOS", "ios": "iOS", "xros": "visionOS", "tvos": "tvOS"}.get(platform, platform))
        for symbol in graph["symbols"]:
            parts = symbol["pathComponents"]
            if any(p.startswith("_") for p in parts):
                continue
            if parts[-1] in CONFORMANCES:
                continue
            if any(a.get("isUnconditionallyDeprecated") or a.get("isUnconditionallyUnavailable")
                   or "deprecated" in a or "obsoleted" in a for a in symbol.get("availability", [])
                   if a.get("domain", "*") in domains):
                continue
            kind = symbol["kind"]["identifier"].removeprefix("swift.")
            declaration = " ".join("".join(f["spelling"] for f in symbol.get("declarationFragments", [])).split())
            # What the compiler names the type of a property like `var body: some View`, which is only in a graph made from an
            # interface file.
            if declaration.startswith("typealias ") and " = some " in declaration:
                continue
            overloads[directory, ".".join(parts)].add(declaration)
            found[".".join(parts)] = (kind, os.path.basename(path).split(".")[0], declaration)
    return found

def related(directory):
    """Types that have another's members: what each typealias names, and what each type inherits from or conforms to."""
    paths, aliases, relations = {}, [], []
    for path in glob.glob(os.path.join(directory, "*.symbols.json")):
        graph = json.load(open(path))
        for symbol in graph["symbols"]:
            paths[symbol["identifier"]["precise"]] = ".".join(symbol["pathComponents"])
            if symbol["kind"]["identifier"] == "swift.typealias":
                named = [f["preciseIdentifier"] for f in symbol.get("declarationFragments", []) if "preciseIdentifier" in f]
                # What's after the equals sign, whose last part is the type itself.
                if named:
                    aliases.append((".".join(symbol["pathComponents"]), named[-1]))
        relations += [(r["source"], r["target"]) for r in graph["relationships"] if r["kind"] in ("swift.inheritsFrom", "inheritsFrom", "conformsTo")]
    found = collections.defaultdict(set)
    for path, target in aliases + [(paths.get(s), t) for s, t in relations]:
        if path and target in paths and paths[target] != path:
            found[path].add(paths[target])
    return found

def conformances(directory):
    """The protocols each type conforms to, by name, but underscored ones and those the compiler finds by itself."""
    paths, relations, found = {}, [], collections.defaultdict(set)
    for path in glob.glob(os.path.join(directory, "*.symbols.json")):
        graph = json.load(open(path))
        for symbol in graph["symbols"]:
            paths[symbol["identifier"]["precise"]] = ".".join(symbol["pathComponents"])
        relations += [r for r in graph["relationships"] if r["kind"] == "conformsTo"]
    for relation in relations:
        source = paths.get(relation["source"])
        target = paths.get(relation["target"], relation.get("targetFallback", "")).split(".")[-1]
        if source and target and not any(p.startswith("_") for p in source.split(".") + [target]):
            if target not in ("BitwiseCopyable", "Copyable", "Escapable", "SendableMetatype"):
                found[source].add(target)
    return found

class Ours(dict):
    """Our symbols, with those a type has through another: code that uses them compiles, though they're declared on the
    other, as CustomMaterial.Roughness.scale is on PhysicallyBasedMaterial.Roughness, its alias's type, and HasTransform.move
    on Entity, which its conformers are."""
    def __init__(self, found, others):
        super().__init__(found)
        self.others = others

    def __contains__(self, path, depth=0):
        if super().__contains__(path):
            return True
        if depth > 6:
            return False
        parts = path.split(".")
        for end in range(len(parts) - 1, 0, -1):
            for other in self.others.get(".".join(parts[:end]), ()):
                if self.__contains__(".".join([other] + parts[end:]), depth + 1):
                    return True
        return False

apple, ours = symbols(sys.argv[1]), Ours(symbols(sys.argv[2]), related(sys.argv[2]))
types = {p for p, (k, *_) in apple.items() if k in ("struct", "class", "enum", "protocol", "typealias", "actor")}
mode = sys.argv[3] if len(sys.argv) > 3 else ""
if mode == "--missing":
    for path in sorted(apple):
        if path not in ours and path.startswith(tuple(sys.argv[4:])):
            print(f"{apple[path][0]:18} {path}")
    sys.exit()
if mode == "--declarations":
    for path in sorted(apple):
        if path not in ours and (path + ".").startswith(tuple(p + "." for p in sys.argv[4:])):
            print(f"{path.rpartition('.')[0]}: {apple[path][2]}")
    sys.exit()

if mode == "--overloads":
    for path in sorted(apple):
        theirs, own = overloads[sys.argv[1], path], overloads[sys.argv[2], path]
        # Those it has through another type aren't counted.
        if own and len(own) < len(theirs):
            print(f"{path}: {len(own)} of {len(theirs)}")
            for declaration in sorted(theirs):
                print(f"    {declaration}")
    sys.exit()

if mode == "--conformances":
    theirs, own, others = conformances(sys.argv[1]), conformances(sys.argv[2]), related(sys.argv[2])
    def conforms(path, name, depth=0):
        return name in own[path] or depth < 6 and any(conforms(o, name, depth + 1) for o in others.get(path, ()))
    for path in sorted(theirs):
        missing = sorted(name for name in theirs[path] if not conforms(path, name))
        if missing and path in apple and path in ours:
            print(f"{path}: {', '.join(missing)}")
    sys.exit()

groups = collections.defaultdict(lambda: [0, 0])
for path, (kind, module, _) in apple.items():
    group = groups[(path.split(".")[0], module)]
    group[0] += 1
    group[1] += path in ours
total, have = len(apple), sum(p in ours for p in apple)
print(f"symbols {have}/{total} ({100 * have / total:.1f}%)")
print(f"types   {sum(t in ours for t in types)}/{len(types)}")
if mode == "--types":
    for (name, module), (count, here) in sorted(groups.items(), key=lambda g: g[1][1] - g[1][0]):
        if here < count:
            print(f"{count - here:5} missing of {count:5}  {name}  [{module}]{'' if name in ours else '  no type'}")
