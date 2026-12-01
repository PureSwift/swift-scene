import Foundation
import SceneFormats
import SceneUSD
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

let usage = """
usage: scene-convert [--force] [--strict] [--geometry-only] [--aspect-ratio ratio] <input> <output>
Inputs: .3dmf, .3dm, .obj, .gltf, .glb, .dae, .scn, .usda, .usd, .usdz
USD input supports standalone static USDA polygon scenes; USDC and composition are unsupported.
Outputs: .glb (embedded textures), .3dmf/.3dm (binary, limited color materials), .usda/.usd (text), .usdz
USD export supports static triangles, transforms, cameras, directional, point, spot and ambient lights, normals, UV0 and
Preview Surface materials; USDZ embeds diffuse, emissive, packed metallic/roughness, normal and occlusion maps, and
.usda/.usd write them beside the layer in <name>_textures/. What USD can't hold exactly is approximated, as scntool
does: cameras without an aspect ratio get a square aperture, lights lose falloffs and attenuation UsdLux lacks,
textures on meshes without UV0 and texture files that can't be read are left out.
Exports the current visible pose. Animation, physics and backgrounds are not exported
by GLB; legacy materials are approximated as nonmetallic PBR surfaces.
Legacy lights map normalized strength to glTF intensity; distance falloff changes.
--geometry-only  Omit cameras/lights; discard unsupported USD materials, opacity and extra vertex streams.
--aspect-ratio   Positive width/height number for cameras without a fixed aspect.
--force          Replace an existing output file.
--strict         Fail instead of approximating, and on texture files that can't be read.
--               End options, allowing paths beginning with a dash.
"""

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data(("scene-convert: \(message)\n").utf8))
    exit(code)
}

var paths: [String] = []
var overwrite = false
var geometryOnly = false
var strict = false
var options = true
var cameraAspectRatio: Float?
var expectsAspectRatio = false
for argument in CommandLine.arguments.dropFirst() {
    if expectsAspectRatio {
        guard let aspect = Float(argument), aspect.isFinite, aspect > 0 else {
            fail("--aspect-ratio requires a positive finite number", code: 64)
        }
        cameraAspectRatio = aspect
        expectsAspectRatio = false
    }
    else if options && argument == "--aspect-ratio" { expectsAspectRatio = true }
    else if options && argument == "--" { options = false }
    else if options && ["--help", "-h"].contains(argument) { print(usage); exit(0) }
    else if options && argument == "--force" { overwrite = true }
    else if options && argument == "--strict" { strict = true }
    else if options && argument == "--geometry-only" { geometryOnly = true }
    else if options && argument.hasPrefix("-") { fail("Unknown option \(argument)\n\(usage)", code: 64) }
    else { paths.append(argument) }
}
guard paths.count == 2 && !expectsAspectRatio else { fail(usage, code: 64) }
do {
    let output = URL(fileURLWithPath: paths[1])
    let encoder = USDSceneEncoder(geometryOnly: geometryOnly, cameraAspectRatio: cameraAspectRatio, approximating: !strict)
    let textures = output.deletingPathExtension().lastPathComponent + "_textures"
    try SceneAssetConverter.convert(from: URL(fileURLWithPath: paths[0]), to: output,
                                    overwrite: overwrite, geometryOnly: geometryOnly, cameraAspectRatio: cameraAspectRatio,
                                    encoders: encoder.fileEncoders,
                                    fileSetEncoders: encoder.fileSetEncoders(textureDirectory: textures),
                                    resourceDecoders: USDSceneDecoder(geometryOnly: geometryOnly, strict: true).resourceFileDecoders,
                                    skipsMissingTextures: !strict)
    print("Wrote \(paths[1]) (static scene export)")
} catch { fail(String(describing: error), code: 65) }
