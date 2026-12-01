import SceneCore
import SceneFormats
import SceneGraph

/// Shared validation for zero-angle distant lights and normalized point-source approximations.
enum USDDistantLight {
    static func attributes(_ light: Light, point: Bool = false) throws(SceneFormatError) -> [String] {
        let l = light.descriptor
        guard l.kind == (point ? .omni : .directional) else { throw .unsupported("USD export supports directional and inverse-square point lights") }
        if point, l.falloffModel != .inverseSquare { throw .unsupported("USD point lights require inverse-square falloff") }
        guard l.temperature == 6500, !l.castsShadow, l.attenuationStartDistance == 0,
              l.attenuationEndDistance == 0, l.attenuationFalloffExponent == 2 else {
            throw .unsupported("USD light temperature, shadows or attenuation")
        }
        guard l.intensity.isFinite, l.intensity >= 0,
              [l.color.x,l.color.y,l.color.z].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
            throw USDRead.invalid("Invalid USD light color or intensity")
        }
        var attributes = [
            "color3f inputs:color = (\(l.color.x), \(l.color.y), \(l.color.z))",
            "float inputs:intensity = \(l.intensity / 1000)",
            "float inputs:exposure = 0",
            "bool inputs:normalize = true",
            "bool inputs:enableColorTemperature = false",
            "bool inputs:shadow:enable = false"
        ]
        attributes += point ? ["bool treatAsPoint = true", "float inputs:radius = 0"] : ["float inputs:angle = 0"]
        return attributes
    }

    static let types: Set<String> = ["DistantLight", "SphereLight", "RectLight", "DiskLight", "CylinderLight", "DomeLight"]

    /// A UsdLux light as the nearest SceneGraph light:
    ///
    /// - **Strength.** `intensity × 2^exposure × 1000`, as candela for point-like lights and lux for distant ones.
    ///   An area light that isn't normalized emits per unit area, so its strength is multiplied by the area it
    ///   shows head-on (πr² for a sphere or disk, width × height for a rectangle, 2r × length for a cylinder), and
    ///   a distant light's by the solid angle of its `angle`. A sphere with `treatAsPoint` or no radius, and a
    ///   distant light with no angle, aren't scaled.
    /// - **Kind.** A distant light is directional and a sphere or cylinder omnidirectional; a sphere with
    ///   `shaping:cone:angle` under 90° is a spot whose full cone is twice the angle and whose inner cone is
    ///   narrower by `shaping:cone:softness`. Rectangle and disk lights face -Z: spots of 180° or their cone. A
    ///   dome light without a texture is ambient. The light's own size only scales it.
    /// - **Color.** `color`, with `colorTemperature` when enabled. `shadow:enable` (on by default) casts shadows.
    /// - **Unsupported.** Dome textures, IES profiles, `shaping:focus`, diffuse or specular multipliers other than 1
    ///   and properties outside UsdLux throw.
    ///
    /// Unless `strict`, the unsupported features are left out instead.
    static func decode(_ prim: USDPrim, strict: Bool = true) throws(SceneFormatError) -> Light {
        let type = prim.typeName ?? ""
        var allowed: Set<String> = ["inputs:color", "inputs:intensity", "inputs:exposure", "inputs:normalize",
            "inputs:enableColorTemperature", "inputs:colorTemperature", "inputs:shadow:enable", "inputs:shadow:color",
            "inputs:shadow:distance", "inputs:shadow:falloff", "inputs:shadow:falloffGamma",
            "inputs:diffuse", "inputs:specular", "visibility", "purpose", "light:shaderId", "extent",
            "inputs:shaping:cone:angle", "inputs:shaping:cone:softness", "inputs:shaping:focus", "inputs:shaping:focusTint"]
        switch type {
        case "DistantLight": allowed.insert("inputs:angle")
        case "SphereLight": allowed.formUnion(["treatAsPoint", "inputs:radius"])
        case "RectLight": allowed.formUnion(["inputs:width", "inputs:height"])
        case "DiskLight": allowed.insert("inputs:radius")
        case "CylinderLight": allowed.formUnion(["treatAsLine", "inputs:radius", "inputs:length"])
        case "DomeLight": allowed.formUnion(["inputs:texture:format", "guideRadius", "poleAxis"])
        default: throw .unsupported("USD light type \(type)")
        }
        for property in prim.properties {
            // Light filters and light linking would change what a light reaches, so they aren't dropped.
            guard !strict || allowed.contains(property.name) || property.name.hasPrefix("xformOp") else {
                throw .unsupported("USD light property \(property.name)")
            }
        }
        func scalar(_ name: String, _ fallback: Float) throws(SceneFormatError) -> Float {
            try USDRead.scalar(USDRead.attribute(prim, name, types: ["float"]) ?? .number(String(fallback)))
        }
        func boolean(_ name: String, _ fallback: Bool) throws(SceneFormatError) -> Bool {
            try USDRead.boolean(USDRead.attribute(prim, name, types: ["bool"]) ?? .boolean(fallback))
        }
        let multipliers = (try scalar("inputs:diffuse", 1), try scalar("inputs:specular", 1))
        guard !strict || (multipliers.0 == 1 && multipliers.1 == 1) else {
            throw .unsupported("USD light diffuse or specular multipliers")
        }
        guard try scalar("inputs:shaping:focus", 0) == 0 || !strict else { throw .unsupported("USD light shaping focus") }
        let normalize = try boolean("inputs:normalize", false)
        var kind = LightDescriptor.Kind.omni
        var area: Float = 1
        var cone: Float = 180
        switch type {
        case "DistantLight":
            kind = .directional
            let angle = try scalar("inputs:angle", 0.53)
            guard angle >= 0, angle <= 360 else { throw USDRead.invalid("Invalid USD distant light angle") }
            if !normalize, angle > 0 { area = 2 * .pi * (1 - Elementary.cos(radians(degrees: angle) / 2)) }
        case "SphereLight":
            let radius = try scalar("inputs:radius", 0.5)
            guard radius >= 0 else { throw USDRead.invalid("Invalid USD light radius") }
            if !normalize, radius > 0, try !boolean("treatAsPoint", false) { area = .pi * radius * radius }
        case "DiskLight":
            let radius = try scalar("inputs:radius", 0.5)
            guard radius >= 0 else { throw USDRead.invalid("Invalid USD light radius") }
            if !normalize { area = .pi * radius * radius }
            kind = .spot
        case "RectLight":
            let width = try scalar("inputs:width", 1), height = try scalar("inputs:height", 1)
            guard width >= 0, height >= 0 else { throw USDRead.invalid("Invalid USD light size") }
            if try USDRead.attribute(prim, "inputs:texture:file", types: ["asset"]) != nil, strict { throw .unsupported("USD rect light textures") }
            if !normalize { area = width * height }
            kind = .spot
        case "CylinderLight":
            let radius = try scalar("inputs:radius", 0.5), length = try scalar("inputs:length", 1)
            guard radius >= 0, length >= 0 else { throw USDRead.invalid("Invalid USD light size") }
            if !normalize, try !boolean("treatAsLine", false) { area = 2 * radius * length }
        default:
            if prim[property: "inputs:texture:file"] != nil, strict { throw .unsupported("USD dome light textures") }
            kind = .ambient
        }
        if prim[property: "inputs:shaping:ies:file"] != nil, strict { throw .unsupported("USD IES light profiles") }
        let coneAngle = try scalar("inputs:shaping:cone:angle", 90)
        guard coneAngle >= 0 else { throw USDRead.invalid("Invalid USD light cone angle") }
        if coneAngle < 90, kind == .omni || kind == .spot {
            kind = .spot
            cone = 2 * coneAngle
        }
        let softness = min(max(try scalar("inputs:shaping:cone:softness", 0), 0), 1)
        let values = try USDRead.tuple(USDRead.attribute(prim, "inputs:color", types: ["color3f"]) ??
            .tuple([.number("1"), .number("1"), .number("1")]), count: 3)
        let intensity = try scalar("inputs:intensity", type == "DistantLight" ? 50000 : 1)
        let exposure = try scalar("inputs:exposure", 0)
        let strength = Double(intensity) * Elementary.pow(2, Double(exposure)) * 1000 * Double(area)
        guard intensity >= 0, strength.isFinite, strength <= Double(Float.greatestFiniteMagnitude),
              values.allSatisfy({ (0...1).contains($0) }) else { throw USDRead.invalid("Invalid USD light strength or color") }
        let temperature = try boolean("inputs:enableColorTemperature", false) ? try scalar("inputs:colorTemperature", 6500) : 6500
        guard temperature > 0 else { throw USDRead.invalid("Invalid USD color temperature") }
        let shadows = try boolean("inputs:shadow:enable", true)
        let light = Light(LightDescriptor(kind: kind, color: SIMD3(values[0], values[1], values[2]), intensity: Float(strength),
                                          temperature: temperature, castsShadow: kind != .ambient && shadows,
                                          spotInnerAngle: kind == .spot ? cone * (1 - softness) : 0,
                                          spotOuterAngle: kind == .spot ? cone : 45,
                                          falloffModel: kind == .ambient ? .legacy : .inverseSquare))
        light.name = try USDRead.string(prim.metadata["displayName"] ?? .string(prim.name))
        return light
    }
}
