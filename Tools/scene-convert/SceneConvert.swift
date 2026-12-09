import ArgumentParser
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

/// Converts a scene between the formats SceneFormats and SceneUSD read and write.
@main
struct SceneConvert: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "scene-convert",
        abstract: "Convert a scene from one format to another.",
        discussion: """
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
        --baked writes the scene as swift-scene's baked form (.scene), which SceneArchive reads without a format's
        decoder or Foundation: every node, mesh, material, camera, light and constraint the scene holds. Its textures are
        written beside it in <name>_textures/, PNG and JPEG files as they are and other images as PNG.
        Use -- to end options, allowing paths beginning with a dash.
        """
    )

    @Flag(help: "Replace an existing output file.")
    var force = false

    @Flag(help: "Fail instead of approximating, and on texture files that can't be read.")
    var strict = false

    @Flag(help: "Write swift-scene's baked form, for SceneArchive to read, whatever the output's extension.")
    var baked = false

    @Flag(help: "Omit cameras/lights; discard unsupported USD materials, opacity and extra vertex streams.")
    var geometryOnly = false

    @Option(name: .customLong("aspect-ratio"), help: ArgumentHelp("Positive width/height number for cameras without a fixed aspect.", valueName: "ratio"))
    var cameraAspectRatio: Float?

    @Argument(help: "The scene to read.")
    var input: String

    @Argument(help: "The file to write.")
    var output: String

    func validate() throws {
        if let cameraAspectRatio, !(cameraAspectRatio.isFinite && cameraAspectRatio > 0) {
            throw ValidationError("--aspect-ratio requires a positive finite number")
        }
    }

    func run() throws {
        do {
            let output = URL(fileURLWithPath: self.output)
            let encoder = USDSceneEncoder(geometryOnly: geometryOnly, cameraAspectRatio: cameraAspectRatio, approximating: !strict)
            let textures = output.deletingPathExtension().lastPathComponent + "_textures"
            var fileSetEncoders = encoder.fileSetEncoders(textureDirectory: textures)
            if baked {
                let baker = SceneBaker(textureDirectory: textures, strict: strict)
                fileSetEncoders[output.pathExtension.lowercased()] = baker.bake
            }
            try SceneAssetConverter.convert(from: URL(fileURLWithPath: input), to: output,
                                            overwrite: force, geometryOnly: geometryOnly, cameraAspectRatio: cameraAspectRatio,
                                            encoders: encoder.fileEncoders,
                                            fileSetEncoders: fileSetEncoders,
                                            resourceDecoders: USDSceneDecoder(geometryOnly: geometryOnly, strict: true).resourceFileDecoders,
                                            skipsMissingTextures: !strict)
            print("Wrote \(self.output) (\(baked ? "baked scene" : "static scene export"))")
        } catch {
            FileHandle.standardError.write(Data(("scene-convert: \(error)\n").utf8))
            Foundation.exit(65)
        }
    }
}
