#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Testing
import SceneCore
import SceneFormats
@testable import SceneQuickDraw3D

/// Quesa's sample models, in `QUICKDRAW3D_ASSETS` (Tools/fetch-quickdraw3d-assets.sh fetches them there), or when a
/// checkout of Quesa sits beside this package or a folder above it (as it does beside a worktree's repository). They
/// aren't copied here.
private let quesaModels: String? = {
    if let assets = getenv("QUICKDRAW3D_ASSETS") {
        let path = String(cString: assets) + "/Quesa/SDK/Models"
        return access(path, R_OK) == 0 ? path : nil
    }
    var root = "/" + String(#filePath).split(separator: "/").dropLast(3).joined(separator: "/")
    for _ in 0..<5 {
        let path = root + "/../Quesa/SDK/Models"
        if access(path, R_OK) == 0 { return path }
        root += "/.."
    }
    return nil
}()

private func files(under directory: String, withExtension ext: String) -> [String] {
    guard let dir = opendir(directory) else { return [] }
    defer { closedir(dir) }
    var found: [String] = []
    while let entry = readdir(dir) {
        let name = withUnsafeBytes(of: entry.pointee.d_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        guard name != ".", name != ".." else { continue }
        let path = directory + "/" + name
        if Int32(entry.pointee.d_type) == Int32(DT_DIR) {
            found += files(under: path, withExtension: ext)
        } else if name.lowercased().hasSuffix("." + ext) {
            found.append(path)
        }
    }
    return found.sorted()
}

private func readFile(_ path: String) -> [UInt8]? {
    guard let file = fopen(path, "rb") else { return nil }
    defer { fclose(file) }
    var bytes: [UInt8] = []
    var buffer = [UInt8](repeating: 0, count: 65536)
    while true {
        let count = fread(&buffer, 1, buffer.count, file)
        if count <= 0 { break }
        bytes += buffer[0..<count]
    }
    return bytes
}

/// With `SCENE_REQUIRE_QUICKDRAW3D_ASSETS=1`, as in CI, missing models fail rather than skip.
@Test(.enabled(if: getenv("SCENE_REQUIRE_QUICKDRAW3D_ASSETS").map { String(cString: $0) } == "1"))
func quesaModelsAreThere() {
    #expect(quesaModels != nil, "No Quesa models; Tools/fetch-quickdraw3d-assets.sh fetches them into QUICKDRAW3D_ASSETS")
}

@Suite(.enabled(if: quesaModels != nil, "Needs a Quesa checkout beside this package"))
struct QuesaModelTests {

    /// Every sample model the codec parses reads as objects, writes back in its encoding and reads the same again,
    /// and draws through a view.
    @Test func readsWritesAndDrawsEverySampleModel() throws {
        let paths = files(under: quesaModels!, withExtension: "3dmf")
        #expect(!paths.isEmpty)
        var failures: [String] = []
        var drawn = 0
        for path in paths {
            guard let bytes = readFile(path), let metafile = try? Metafile3D(bytes) else { continue }
            do {
                let objects = try Q3Metafile.read(metafile)
                let written = try Q3Metafile.write(objects, encoding: metafile.encoding)
                let again = try Q3Metafile.read(written)
                if again.map(\.leafType) != objects.map(\.leafType) {
                    failures.append("\(path): \(objects.map(\.leafType)) became \(again.map(\.leafType))")
                }
                let backend = HeadlessRenderBackend()
                let context = Q3BackendDrawContext(backend: backend, width: 64, height: 64)
                let view = Q3View(defaultsFor: context)
                context.dispose()
                try view.startRendering()
                for object in objects where object.isDrawable { try view.submit(object) }
                _ = try view.endRendering()
                if (view.renderer as? Q3InteractiveRenderer)?.frameDrawCalls.isEmpty == false { drawn += 1 }
            } catch {
                failures.append("\(path): \(error)")
            }
        }
        #expect(failures.isEmpty, Comment(rawValue: "\(failures.count) of \(paths.count) failed:\n" + failures.joined(separator: "\n")))
        // Most samples have geometry to draw.
        #expect(drawn > paths.count / 2, "\(drawn) of \(paths.count) drew")
    }
}
