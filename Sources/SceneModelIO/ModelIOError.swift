// SceneModelIO: a Swift-first implementation of Model I/O's asset, mesh, material, texture and animation model,
// with Model I/O's conventions (indexed vertices, file texture coordinates, attribute names). Perry's Model I/O
// provider is built on it, so it imports FoundationEssentials at most; see Docs/ModelIOPlan.md.

/// Why a Model I/O operation failed.
public enum ModelIOError: Error, Hashable, Sendable {
    /// The file or data isn't valid for its format.
    case malformed(String)
    /// Model I/O allows it, but it isn't implemented yet.
    case unsupported(String)
    /// A named attribute, object path or resource doesn't exist.
    case notFound(String)
    /// An argument is outside what the operation accepts.
    case invalidArgument(String)
}
