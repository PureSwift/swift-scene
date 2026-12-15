import Foundation
import SceneCore
#if canImport(AVFAudio)
import AVFAudio
#endif

/// What sounds are described with, as RealityKit's `Audio`.
public enum Audio {

    /// A level against another: zero for as it is, 20 for ten times as high, minus infinity for silence.
    public typealias Decibel = Double

    #if canImport(AVFAudio)
    /// Makes a generator's sound, on the thread that plays it.
    public typealias GeneratorRenderHandler = AVAudioSourceNodeRenderBlock
    #else
    /// Makes a generator's sound, on the thread that plays it: whether it's silent, when it's for, how many frames, and
    /// where they go.
    public typealias GeneratorRenderHandler = (UnsafeMutablePointer<Bool>, UnsafePointer<AudioTimeStamp>, AVAudioFrameCount,
                                               UnsafeMutablePointer<AudioBufferList>) -> OSStatus
    #endif

    /// How much more of a sound goes forward, along its entity's -z, than behind.
    public enum Directivity: Equatable, Hashable, Codable, Sendable {
        /// From 0, every way alike, to 1, all forward.
        case beam(focus: Double)
    }

    /// How a sound fades with distance.
    public enum DistanceAttenuation: Equatable, Hashable, Codable, Sendable {
        /// The power of the distance in metres it's divided by: 1 as in life, 0 for no fading.
        case rolloff(factor: Double)

        public static let `default` = DistanceAttenuation.rolloff(factor: 1)
    }

    /// How much of a sound a surface takes in, from 0 to 1, for each of ten octaves from 31.5 Hz to 16 kHz.
    public struct Absorption: Hashable, Sendable, ExpressibleByDictionaryLiteral {
        public typealias Key = Float
        public typealias Value = Float

        let coefficients: [Float]

        /// Ten of them.
        public init(_ coefficients: [Float]) {
            self.coefficients = Octaves.checked(coefficients)
        }

        /// Some by frequency in hertz, those between blended and those beyond as the nearest.
        public init(_ coefficientByFrequency: [Float: Float]) {
            coefficients = Octaves.filled(coefficientByFrequency)
        }

        public init(dictionaryLiteral elements: (Float, Float)...) {
            self.init(Dictionary(elements) { $1 })
        }

        public static let `default` = Absorption.uniform(0.2)

        public static func uniform(_ coefficient: Float) -> Absorption {
            Absorption([Float](repeating: coefficient, count: Octaves.frequencies.count))
        }

        /// Each times what's given for its frequency, kept between 0 and 1.
        public func scaled(by frequencyDependentScalar: (Float) -> Float) -> Absorption {
            Absorption(Octaves.scaled(coefficients, frequencyDependentScalar))
        }
    }

    /// How much of a sound a surface sends back every way, rather than as a mirror does, for each of ten octaves.
    public struct Scattering: Hashable, Sendable, ExpressibleByDictionaryLiteral {
        public typealias Key = Float
        public typealias Value = Float

        let coefficients: [Float]

        public init(_ coefficients: [Float]) {
            self.coefficients = Octaves.checked(coefficients)
        }

        public init(_ coefficientByFrequency: [Float: Float]) {
            coefficients = Octaves.filled(coefficientByFrequency)
        }

        public init(dictionaryLiteral elements: (Float, Float)...) {
            self.init(Dictionary(elements) { $1 })
        }

        public static let `default` = Scattering.uniform(0.5)

        public static func uniform(_ coefficient: Float) -> Scattering {
            Scattering([Float](repeating: coefficient, count: Octaves.frequencies.count))
        }

        public func scaled(by frequencyDependentScalar: (Float) -> Float) -> Scattering {
            Scattering(Octaves.scaled(coefficients, frequencyDependentScalar))
        }
    }

    enum Octaves {
        static let frequencies: [Float] = [31.5, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

        static func checked(_ coefficients: [Float]) -> [Float] {
            precondition(coefficients.count == frequencies.count, "There's a coefficient for each of ten octaves")
            return coefficients
        }

        static func filled(_ known: [Float: Float]) -> [Float] {
            let points = known.sorted { $0.key < $1.key }
            precondition(!points.isEmpty, "There needs to be a coefficient")
            return frequencies.map { frequency in
                guard let above = points.firstIndex(where: { $0.key >= frequency }) else { return points[points.count - 1].value }
                guard above > 0, points[above].key > frequency else { return points[above].value }
                let low = points[above - 1], high = points[above]
                let along = Float(log(Double(frequency / low.key)) / log(Double(high.key / low.key)))
                return low.value + (high.value - low.value) * along
            }
        }

        static func scaled(_ coefficients: [Float], _ scalar: (Float) -> Float) -> [Float] {
            zip(coefficients, frequencies).map { min(max($0 * scalar($1), 0), 1) }
        }
    }

    /// What a surface does with sound.
    public struct Material: Hashable, Sendable {

        public var name: String?
        var absorption: Absorption
        var scattering: Scattering

        public init(name: String? = nil, absorption: Absorption, scattering: Scattering) {
            self.name = name
            self.absorption = absorption
            self.scattering = scattering
        }

        public func absorption(_ data: Absorption) -> Material {
            Material(name: name, absorption: data, scattering: scattering)
        }

        public func scattering(_ data: Scattering) -> Material {
            Material(name: name, absorption: absorption, scattering: data)
        }

        public func scalingAbsorption(by frequencyDependentScalar: (Float) -> Float) -> Material {
            absorption(absorption.scaled(by: frequencyDependentScalar))
        }

        public func scalingScattering(by frequencyDependentScalar: (Float) -> Float) -> Material {
            scattering(scattering.scaled(by: frequencyDependentScalar))
        }

        public func scaleAbsorption(by frequencyDependentScalar: (Float) -> Float) -> Material {
            scalingAbsorption(by: frequencyDependentScalar)
        }

        public func scaleScattering(by frequencyDependentScalar: (Float) -> Float) -> Material {
            scalingScattering(by: frequencyDependentScalar)
        }

        public func absorption(scaledBy frequencyDependentScalar: (Float) -> Float) -> Material {
            scalingAbsorption(by: frequencyDependentScalar)
        }

        public func scattering(scaledBy frequencyDependentScalar: (Float) -> Float) -> Material {
            scalingScattering(by: frequencyDependentScalar)
        }

        private init(_ name: String, _ absorption: [Float]) {
            self.init(name: name, absorption: Absorption(absorption), scattering: .default)
        }

        // As RealityKit's take in sound.
        public static let `default` = Material(name: "Default", absorption: .default, scattering: .default)
        public static let concrete = Material("Concrete", [0.012, 0.012, 0.013, 0.016, 0.024, 0.03, 0.034, 0.047, 0.06, 0.073])
        public static let wood = Material("Wood", [0.241, 0.241, 0.222, 0.166, 0.123, 0.095, 0.082, 0.069, 0.058, 0.047])
        public static let glass = Material("Glass", [0.252, 0.252, 0.222, 0.132, 0.085, 0.057, 0.035, 0.023, 0.012, 0.007])
        public static let metal = Material("Metal", [0.078, 0.078, 0.073, 0.06, 0.083, 0.078, 0.095, 0.09, 0.09, 0.097])
        public static let dryWall = Material("Drywall", [0.317, 0.317, 0.296, 0.126, 0.066, 0.044, 0.072, 0.066, 0.056, 0.046])
        public static let plaster = Material("Plaster", [0.02, 0.02, 0.02, 0.02, 0.023, 0.033, 0.043, 0.053, 0.063, 0.072])
        public static let brick = Material("Brick", [0.02, 0.02, 0.02, 0.02, 0.025, 0.032, 0.04, 0.052, 0.065, 0.077])
        public static let tile = Material("Tile", [0.01, 0.01, 0.01, 0.01, 0.015, 0.015, 0.025, 0.025, 0.025, 0.025])
        public static let curtain = Material("Curtain", [0.03, 0.03, 0.05, 0.19, 0.416, 0.55, 0.61, 0.586, 0.607, 0.591])
        public static let parquet = Material("Parquet", [0.163, 0.163, 0.15, 0.103, 0.08, 0.07, 0.06, 0.072, 0.085, 0.098])
        public static let carpet = Material("Carpet", [0.022, 0.022, 0.028, 0.06, 0.118, 0.28, 0.488, 0.684, 0.882, 1])
        public static let seatingHard = Material("Seating (Hard)", [0.074, 0.074, 0.083, 0.111, 0.171, 0.166, 0.198, 0.172, 0.163, 0.154])
        public static let seatingUpholstered = Material("Seating (Upholstered)", [0.303, 0.303, 0.346, 0.473, 0.62, 0.693, 0.723, 0.728, 0.733, 0.738])
        public static let mattress = Material("Mattress", [0.64, 0.64, 0.64, 1, 1, 1, 0.99, 0.95, 0.93, 0.93])
        public static let marble = Material("Marble", [0.01, 0.01, 0.01, 0.01, 0.01, 0.013, 0.02, 0.02, 0.02, 0.02])
        public static let soil = Material("Soil", [0.236, 0.236, 0.277, 0.575, 0.722, 0.773, 0.747, 0.649, 0.539, 0.442])
        public static let sand = Material("Sand", [0.108, 0.108, 0.163, 0.325, 0.413, 0.5, 0.563, 0.763, 0.962, 1])
        public static let water = Material("Water", [0.01, 0.01, 0.01, 0.01, 0.01, 0.01, 0.02, 0.02, 0.025, 0.028])
        public static let trees = Material("Trees", [0.04, 0.04, 0.04, 0.06, 0.05, 0.08, 0.11, 0.12, 0.14, 0.14])
        public static let gravel = Material("Gravel", [0.31, 0.31, 0.31, 0.46, 0.51, 0.66, 0.75, 0.68, 0.69, 0.69])
        public static let ice = Material("Ice", [0.01, 0.01, 0.01, 0.01, 0.01, 0.02, 0.02, 0.03, 0.03, 0.03])
        public static let snow = Material("Snow", [0.13, 0.13, 0.13, 0.3, 0.59, 0.83, 0.85, 0.87, 0.87, 0.87])
    }
}

/// A decibel level as what samples are multiplied by.
func amplitude(_ level: Audio.Decibel) -> Float {
    level == -.infinity ? 0 : Float(pow(10, level / 20))
}

// MARK: - Reverberation

/// How a place sends sounds back, as RealityKit's `Reverb`.
public struct Reverb: Hashable, Sendable {

    enum Kind: Hashable, Sendable {
        case anechoic
        case preset(Preset)
        case simulated(ReverbMeshResource, [Audio.Material])
    }

    let kind: Kind

    /// Nothing comes back.
    public static let anechoic = Reverb(kind: .anechoic)

    public static func preset(_ preset: Preset) -> Reverb { Reverb(kind: .preset(preset)) }

    /// As a room of a shape would, its surfaces of these materials.
    public static func simulated(mesh: ReverbMeshResource, materials: [Audio.Material] = [.default]) -> Reverb {
        Reverb(kind: .simulated(mesh, materials))
    }

    public struct Preset: Hashable, Sendable {
        let name: String
        let decay: Decay

        private init(_ name: String, _ seconds: Float, _ high: Float, _ level: Float) {
            self.name = name
            decay = Decay(seconds: seconds, highSeconds: high, level: level)
        }

        // How long each lasts isn't Apple's, who gives only the names.
        public static let outside = Preset("outside", 0.3, 0.2, 0.1)
        public static let concertHall = Preset("concertHall", 2.4, 1.4, 0.5)
        public static let veryLargeRoom = Preset("veryLargeRoom", 1.8, 1.1, 0.45)
        public static let largeRoom = Preset("largeRoom", 1.2, 0.8, 0.4)
        public static let largeRoomTreated = Preset("largeRoomTreated", 0.7, 0.35, 0.3)
        public static let mediumRoomDry = Preset("mediumRoomDry", 0.5, 0.3, 0.25)
        public static let mediumRoomTreated = Preset("mediumRoomTreated", 0.4, 0.2, 0.25)
        public static let smallRoomBright = Preset("smallRoomBright", 0.45, 0.4, 0.3)
        public static let smallRoom = Preset("smallRoom", 0.35, 0.25, 0.25)
        public static let verySmallRoomBright = Preset("verySmallRoomBright", 0.25, 0.22, 0.25)

        /// For `ARView.Environment.Reverb`, whose rooms are others.
        static let cathedral = Preset("cathedral", 5, 2.5, 0.6)
    }

    /// How long sounds last, as they fall by 60 decibels, and how high they begin.
    struct Decay: Hashable, Sendable {
        /// At 1 kHz.
        var seconds: Float
        /// At 8 kHz.
        var highSeconds: Float
        var level: Float
    }

    /// Nil for nothing coming back.
    var decay: Decay? {
        switch kind {
        case .anechoic: return nil
        case .preset(let preset): return preset.decay
        case .simulated(let mesh, let materials):
            // Eyring's formula: how long a sound lasts in a room of a volume, whose walls take in so much on average.
            let area = mesh.areas.reduce(0) { $0 + $1.value }
            guard area > 0, mesh.volume > 0 else { return nil }
            func seconds(_ octave: Int) -> Float {
                let absorbed = mesh.areas.reduce(Float(0)) { sum, part in
                    let material = materials.isEmpty ? .default : materials[min(Int(part.key), materials.count - 1)]
                    return sum + part.value * material.absorption.coefficients[octave]
                } / area
                return min(0.161 * mesh.volume / (-area * Float(log(Double(1 - min(max(absorbed, 0.001), 0.999))))), 10)
            }
            let middle = seconds(5), high = seconds(8)
            return Decay(seconds: middle, highSeconds: min(high, middle), level: min(0.6, 0.2 + middle / 6))
        }
    }
}

/// Gives a scene a reverberation, as RealityKit's `ReverbComponent`. One's heard: the first in the scene.
public struct ReverbComponent: Component, Hashable, Sendable {

    public var reverb: Reverb

    public init(reverb: Reverb) {
        self.reverb = reverb
    }
}

/// The shape of a room for its sound, as RealityKit's `ReverbMeshResource`.
public final class ReverbMeshResource: Resource, Hashable {

    /// The area of each material's triangles, in square metres.
    let areas: [UInt32: Float]
    /// In cubic metres; zero for a shape that's open.
    let volume: Float

    /// Triangles, each with the number of its material.
    public init(positions: [SIMD3<Float>], triangleIndices: [UInt32], materials: [UInt32]) throws {
        guard !triangleIndices.isEmpty, triangleIndices.count % 3 == 0, triangleIndices.allSatisfy({ $0 < positions.count }) else {
            throw RealityKitError.invalidMesh("A reverb mesh needs triangles of its positions")
        }
        guard materials.count == triangleIndices.count / 3 else {
            throw RealityKitError.invalidMesh("A reverb mesh needs a material for each triangle")
        }
        var areas: [UInt32: Float] = [:], volume: Float = 0
        for (triangle, material) in materials.enumerated() {
            let a = positions[Int(triangleIndices[triangle * 3])]
            let b = positions[Int(triangleIndices[triangle * 3 + 1])] - a, c = positions[Int(triangleIndices[triangle * 3 + 2])] - a
            let cross = b.cross(c)
            areas[material, default: 0] += cross.length / 2
            // From a corner of the mesh's own, so a flat one has no volume.
            volume += (a - positions[Int(triangleIndices[0])]).dot(cross) / 6
        }
        self.areas = areas
        self.volume = abs(volume)
    }

    /// A model's shape, each part with its material.
    @MainActor
    public convenience init(from mesh: MeshResource) throws {
        var positions: [SIMD3<Float>] = [], triangles: [UInt32] = [], materials: [UInt32] = []
        for model in mesh.contents.models {
            for part in model.parts {
                let base = UInt32(positions.count)
                positions += part.positions.elements
                let indices = part.triangleIndices?.elements ?? (0..<UInt32(part.positions.count)).map { $0 }
                triangles += indices.map { $0 + base }
                materials += [UInt32](repeating: UInt32(part.materialIndex), count: indices.count / 3)
            }
        }
        try self.init(positions: positions, triangleIndices: triangles, materials: materials)
    }

    public convenience init(from descriptors: [MeshDescriptor]) throws {
        var positions: [SIMD3<Float>] = [], triangles: [UInt32] = [], materials: [UInt32] = []
        for descriptor in descriptors {
            let base = UInt32(positions.count)
            positions += descriptor.positions.elements
            for triangle in try descriptor.triangles() {
                triangles += [triangle.vertices.x, triangle.vertices.y, triangle.vertices.z].map { UInt32($0) + base }
                switch descriptor.materials {
                case .allFaces(let material): materials.append(material)
                case .perFace(let faces): materials.append(faces.indices.contains(triangle.face) ? faces[triangle.face] : 0)
                }
            }
        }
        try self.init(positions: positions, triangleIndices: triangles, materials: materials)
    }

    private init(areas: [UInt32: Float], volume: Float) {
        self.areas = areas
        self.volume = volume
    }

    /// A floor on its own, lying flat.
    public static func plane(width: Float, depth: Float) -> Self {
        Self(areas: [0: width * depth], volume: 0)
    }

    /// A box of one material.
    public static func box(size: SIMD3<Float>) -> Self {
        Self(areas: [0: 2 * (size.x * size.y + size.y * size.z + size.x * size.z)], volume: size.x * size.y * size.z)
    }

    /// A box whose sides each have a material: left, right, down, up, back and front.
    public static func shoebox(size: SIMD3<Float>) -> Self {
        let x = size.y * size.z, y = size.x * size.z, z = size.x * size.y
        return Self(areas: [0: x, 1: x, 2: y, 3: y, 4: z, 5: z], volume: size.x * size.y * size.z)
    }

    public static func == (lhs: ReverbMeshResource, rhs: ReverbMeshResource) -> Bool { lhs === rhs }

    public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
