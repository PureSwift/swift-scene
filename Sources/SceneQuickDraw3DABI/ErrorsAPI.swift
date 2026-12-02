// QD3DErrors.h and the Error Manager's half of QD3DExtension.h, over SceneQuickDraw3D's Q3ErrorManager.
//
// The `_Get` and `_Post` calls leave what was last reported alone, since they are the Error Manager's own; the
// others start, as every other call does, by clearing it.

import CQuickDraw3D
import SceneQuickDraw3D

// MARK: - Codes

extension TQ3Error {
    init(_ error: Q3Error?) { self.init(rawValue: error?.rawValue ?? 0) }
}

extension TQ3Warning {
    init(_ warning: Q3Warning?) { self.init(rawValue: warning?.rawValue ?? 0) }
}

extension TQ3Notice {
    init(_ notice: Q3Notice?) { self.init(rawValue: notice?.rawValue ?? 0) }
}

/// Writes the first code reported to `first`, if the caller gave somewhere for it, and returns the latest; each is
/// the code's None when nothing was posted.
private func report<Code, C>(_ report: Q3ErrorManager.Report<Code>?, first: UnsafeMutablePointer<C>?,
                             _ convert: (Code?) -> C) -> C {
    first?.pointee = convert(report?.first)
    return convert(report?.latest)
}

// MARK: - Handlers

/// The application's method, and the reference it gave with it, which the method is called with.
@c @implementation
public func Q3Error_Register(_ errorPost: TQ3ErrorMethod?, _ reference: TQ3Int32) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    guard let errorPost else {
        Q3ErrorManager.setErrorHandler(nil)
        return kQ3Success
    }
    nonisolated(unsafe) let method = errorPost
    Q3ErrorManager.setErrorHandler { (first: Q3Error, latest: Q3Error) in method(TQ3Error(first), TQ3Error(latest), reference) }
    return kQ3Success
}

@c @implementation
public func Q3Warning_Register(_ warningPost: TQ3WarningMethod?, _ reference: TQ3Int32) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    guard let warningPost else {
        Q3ErrorManager.setWarningHandler(nil)
        return kQ3Success
    }
    nonisolated(unsafe) let method = warningPost
    Q3ErrorManager.setWarningHandler { (first: Q3Warning, latest: Q3Warning) in method(TQ3Warning(first), TQ3Warning(latest), reference) }
    return kQ3Success
}

@c @implementation
public func Q3Notice_Register(_ noticePost: TQ3NoticeMethod?, _ reference: TQ3Int32) -> TQ3Status {
    Q3ErrorManager.bottleneck()
    guard let noticePost else {
        Q3ErrorManager.setNoticeHandler(nil)
        return kQ3Success
    }
    nonisolated(unsafe) let method = noticePost
    Q3ErrorManager.setNoticeHandler { (first: Q3Notice, latest: Q3Notice) in method(TQ3Notice(first), TQ3Notice(latest), reference) }
    return kQ3Success
}

// MARK: - Reporting

@c @implementation
public func Q3Error_Get(_ firstError: UnsafeMutablePointer<TQ3Error>?) -> TQ3Error {
    report(Q3ErrorManager.error(), first: firstError, TQ3Error.init)
}

@c @implementation
public func Q3Warning_Get(_ firstWarning: UnsafeMutablePointer<TQ3Warning>?) -> TQ3Warning {
    report(Q3ErrorManager.warning(), first: firstWarning, TQ3Warning.init)
}

@c @implementation
public func Q3Notice_Get(_ firstNotice: UnsafeMutablePointer<TQ3Notice>?) -> TQ3Notice {
    report(Q3ErrorManager.notice(), first: firstNotice, TQ3Notice.init)
}

/// The `OSErr`s posted with `kQ3ErrorMacintoshError`, or `noErr`.
@c @implementation
public func Q3MacintoshError_Get(_ firstMacErr: UnsafeMutablePointer<OSErr>?) -> OSErr {
    report(Q3ErrorManager.platformError(), first: firstMacErr) { OSErr(truncatingIfNeeded: $0 ?? 0) }
}

/// Whether the error is fatal by itself, or the latest was posted as fatal. A code QuickDraw 3D doesn't have isn't.
@c @implementation
public func Q3Error_IsFatalError(_ error: TQ3Error) -> TQ3Boolean {
    Q3ErrorManager.bottleneck()
    guard let error = Q3Error(rawValue: error.rawValue) else { return kQ3False }
    return TQ3Boolean(Q3ErrorManager.isFatal(error))
}

// MARK: - Posting

/// A code QuickDraw 3D doesn't have is an invalid parameter.
@c @implementation
public func Q3XError_Post(_ error: TQ3Error) {
    Q3ErrorManager.post(Q3Error(rawValue: error.rawValue) ?? .invalidParameter)
}

/// A code QuickDraw 3D doesn't have is dropped.
@c @implementation
public func Q3XWarning_Post(_ warning: TQ3Warning) {
    guard let warning = Q3Warning(rawValue: warning.rawValue) else { return }
    Q3ErrorManager.post(warning)
}

/// A code QuickDraw 3D doesn't have is dropped.
@c @implementation
public func Q3XNotice_Post(_ notice: TQ3Notice) {
    guard let notice = Q3Notice(rawValue: notice.rawValue) else { return }
    Q3ErrorManager.post(notice)
}

/// Kept for `Q3MacintoshError_Get`, and posted with `kQ3ErrorMacintoshError`.
@c @implementation
public func Q3XMacintoshError_Post(_ macOSErr: OSErr) {
    Q3ErrorManager.post(platformError: Int32(macOSErr), as: .macintoshError)
}
