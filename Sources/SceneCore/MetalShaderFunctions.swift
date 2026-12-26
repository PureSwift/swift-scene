#if canImport(Metal)
public import Metal
import os

/// Compiled Metal functions that a shader modifier calls, by the names it calls them.
///
/// A modifier is text, and a compiled function can't be written in it. So a material that has one keeps it here and
/// names it in a `#pragma scene_metal` line, and a backend that draws with Metal links it into the modifier's shader.
public enum MetalShaderFunctions {

    /// A function's place here, which lasts as long as this does.
    public final class Handle: Sendable {
        /// What a modifier calls the function.
        public let id: String

        fileprivate init(id: String) { self.id = id }

        deinit {
            let id = id
            MetalShaderFunctions.state.withLock { $0.functions[id] = nil }
        }
    }

    private struct Entry: @unchecked Sendable {
        let function: any MTLFunction
    }

    private struct State: Sendable {
        var count = 0
        var functions: [String: Entry] = [:]
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())

    /// Keeps a function, to be found by the handle's name.
    public static func add(_ function: any MTLFunction) -> Handle {
        let entry = Entry(function: function)
        return state.withLock { state in
            state.count += 1
            let id = "f\(state.count)"
            state.functions[id] = entry
            return Handle(id: id)
        }
    }

    /// The function a modifier calls by a name, while its handle lasts.
    public static func function(_ id: String) -> (any MTLFunction)? {
        state.withLock { $0.functions[id] }?.function
    }
}
#endif
