// QD3D.h's system functions: starting and stopping QuickDraw 3D, and its version.

import CQuickDraw3D
import SceneQuickDraw3D
import Synchronization

/// How many `Q3Initialize` calls no `Q3Exit` has matched yet. QuickDraw 3D is ready while it's above zero.
private let initializations = Mutex(0)

/// Succeeds every time, and counts the call, so that each needs its own `Q3Exit`.
@c @implementation
public func Q3Initialize() -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let first = initializations.withLock { count -> Bool in
        count += 1
        return count == 1
    }
    // The first call starts the extensions registered while QuickDraw 3D wasn't running.
    if first {
        for library in sharedLibraries.withLock({ $0 }) { _ = library.register() }
    }
    return kQ3Success
}

/// Fails, with nothing posted, when every `Q3Initialize` has been matched already, as Quesa's does. The last lets
/// go of what drew pixmap draw contexts.
@c @implementation
public func Q3Exit() -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let remaining = initializations.withLock { count -> Int? in
        guard count > 0 else { return nil }
        count -= 1
        return count
    }
    guard let remaining else { return kQ3Failure }
    if remaining == 0 { Rasterizer.stop() }
    return kQ3Success
}

@c @implementation
public func Q3IsInitialized() -> TQ3Boolean {
    Q3ErrorManager.bottleneck()
    return TQ3Boolean(initializations.withLock { $0 > 0 })
}

/// 1.6, the QuickDraw 3D whose API this is.
@c @implementation
public func Q3GetVersion(_ majorRevision: UnsafeMutablePointer<TQ3Uns32>, _ minorRevision: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    majorRevision.pointee = 1
    minorRevision.pointee = 6
    return kQ3Success
}

/// QuickDraw 3D 1.6's own release, 0x01608000: `'vers'` resource order, a final release (0x80) of 1.6.0.
@c @implementation
public func Q3GetReleaseVersion(_ releaseRevision: UnsafeMutablePointer<TQ3Uns32>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    releaseRevision.pointee = 0x0160_8000
    return kQ3Success
}

// MARK: - Extensions

/// An extension a program registered: the function that registers its classes, and the number it's known by.
private struct SharedLibrary: @unchecked Sendable {
    let register: TQ3XSharedLibraryRegister
    let id: TQ3Uns32
}

private let sharedLibraries = Mutex<[SharedLibrary]>([])

/// Keeps the extension's register function, which runs at once while QuickDraw 3D is running, and again each time
/// it starts.
@c @implementation
public func Q3XSharedLibrary_Register(_ sharedLibraryInfo: UnsafeMutablePointer<TQ3XSharedLibraryInfo>) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    let library = SharedLibrary(register: sharedLibraryInfo.pointee.registerFunction, id: sharedLibraryInfo.pointee.sharedLibrary)
    sharedLibraries.withLock { $0.append(library) }
    return initializations.withLock { $0 } > 0 ? library.register() : kQ3Success
}

/// Forgets the extension registered with that number.
@c @implementation
public func Q3XSharedLibrary_Unregister(_ sharedLibrary: TQ3Uns32) -> TQ3Status {
    attempt { () throws(Q3Error) in
        let removed = sharedLibraries.withLock { libraries -> Bool in
            guard let index = libraries.firstIndex(where: { $0.id == sharedLibrary }) else { return false }
            libraries.remove(at: index)
            return true
        }
        guard removed else { throw .invalidParameter }
    }
}
