import CQuickDraw3D
import Synchronization
import Testing
@testable import SceneQuickDraw3D
import SceneQuickDraw3DABI

/// How often the test extension's register function ran.
private let registrations = Mutex(0)

private let registerExtension: TQ3XSharedLibraryRegister = {
    registrations.withLock { $0 += 1 }
    return kQ3Success
}

/// What a renderer or extension asks of shared objects, groups and draw contexts, and the I/O proxy display group.
@Suite struct ExtensionFunctionTests {

    @Test func editsAreTrackedUntilCleared() throws {
        let set = try #require(Q3Set_New())
        defer { _ = Q3Object_Dispose(set) }
        #expect(Q3Shared_GetEditTrackingState(set) == kQ3False)
        #expect(Q3Shared_Edited(set) == kQ3Success && Q3Shared_GetEditTrackingState(set) == kQ3True)
        #expect(Q3Shared_ClearEditTracking(set) == kQ3Success && Q3Shared_GetEditTrackingState(set) == kQ3False)
    }

    @Test func ioProxyGroupsDrawTheirFirstDrawableObject() throws {
        let group = try #require(Q3IOProxyDisplayGroup_New())
        defer { _ = Q3Object_Dispose(group) }
        #expect(Q3Group_GetType(group) == kQ3GroupTypeDisplay)
        #expect(Q3DisplayGroup_GetType(group) == kQ3DisplayGroupTypeIOProxy)

        // The handle is the engine object's address.
        let proxy = try #require(Unmanaged<Q3Object>.fromOpaque(UnsafeRawPointer(group)).takeUnretainedValue()
                                 as? Q3IOProxyDisplayGroup)
        _ = try proxy.add(Q3Box(Q3BoxData()))
        _ = try proxy.add(Q3Box(Q3BoxData()))
        let copy = try #require(try proxy.duplicate() as? Q3IOProxyDisplayGroup)
        #expect(copy.objects.count == 2)

        let read = try Q3Metafile.read(Q3Metafile.write([proxy]))
        #expect((read.first as? Q3IOProxyDisplayGroup)?.objects.count == 2)

        var position: TQ3GroupPosition?
        #expect(Q3Group_GetFirstPosition(group, &position) == kQ3Success)
        let first = try #require(position)
        Q3ErrorManager.withOwnState {
            #expect(Q3XGroup_GetPositionPrivate(group, first) == nil && Q3Error_Get(nil) == kQ3ErrorNone)
        }
    }

    @Test func renderersHaveNickNames() {
        var name = [CChar](repeating: 1, count: Int(kQ3StringMaximumLength))
        #expect(Q3RendererClass_GetNickNameString(kQ3RendererTypeInteractive, &name) == kQ3Success)
        #expect(String(cString: name) == "Interactive")
        #expect(Q3RendererClass_GetNickNameString(kQ3RendererTypeWireFrame, &name) == kQ3Success)
        #expect(String(cString: name) == "WireFrame")
        Q3ErrorManager.withOwnState {
            #expect(Q3RendererClass_GetNickNameString(kQ3GeometryTypeBox, &name) == kQ3Failure && name[0] == 0)
        }
    }

    @Test func drawContextsAreValidatedUntilTheyChange() throws {
        let image = UnsafeMutableRawPointer.allocate(byteCount: 16, alignment: 4)
        defer { image.deallocate() }
        var data = TQ3PixmapDrawContextData(
            drawContextData: TQ3DrawContextData(clearImageMethod: kQ3ClearMethodWithColor,
                                                clearImageColor: TQ3ColorARGB(a: 1, r: 0, g: 0, b: 0),
                                                pane: TQ3Area(), paneState: kQ3False, mask: TQ3Bitmap(),
                                                maskState: kQ3False, doubleBufferState: kQ3True),
            pixmap: TQ3Pixmap(image: image, width: 2, height: 2, rowBytes: 8, pixelSize: 32,
                              pixelType: kQ3PixelTypeARGB32, bitOrder: kQ3EndianBig, byteOrder: kQ3EndianBig))
        let context = try #require(Q3PixmapDrawContext_New(&data))
        defer { _ = Q3Object_Dispose(context) }

        var flags: TQ3XDrawContextValidation = 0
        #expect(Q3XDrawContext_GetValidationFlags(context, &flags) == kQ3Success)
        #expect(flags == TQ3XDrawContextValidation(kQ3XDrawContextValidationAll.rawValue))
        #expect(Q3XDrawContext_ClearValidationFlags(context) == kQ3Success)
        #expect(Q3XDrawContext_GetValidationFlags(context, &flags) == kQ3Success && flags == 0)
        var color = TQ3ColorARGB(a: 1, r: 1, g: 1, b: 1)
        #expect(Q3DrawContext_SetClearImageColor(context, &color) == kQ3Success)
        #expect(Q3XDrawContext_GetValidationFlags(context, &flags) == kQ3Success && flags != 0)
    }

    @Test @MainActor func extensionsRegisterWhileQuickDraw3DRuns() {
        registrations.withLock { $0 = 0 }
        var info = TQ3XSharedLibraryInfo(registerFunction: registerExtension, sharedLibrary: 0x5157)
        #expect(Q3Initialize() == kQ3Success)
        #expect(Q3XSharedLibrary_Register(&info) == kQ3Success)
        #expect(registrations.withLock { $0 } == 1)
        #expect(Q3XSharedLibrary_Unregister(0x5157) == kQ3Success)
        #expect(Q3Exit() == kQ3Success)
        Q3ErrorManager.withOwnState {
            #expect(Q3XSharedLibrary_Unregister(0x5157) == kQ3Failure)
        }
    }
}
