import Foundation

/// Result of checking the focused element (accessibility, `AXFocusedUIElement`) before pasting.
enum FocusCheck: Equatable {
    /// Editable field: value or selected text can be set, not a password field.
    case editable
    /// An element has focus but reports no settable text (Finder list – or a field in an Electron/web app
    /// that merely does not report it).
    case notEditable
    /// Focused element is a password field (role/subrole `AXSecureTextField`): dictation does not belong there.
    case secure
    /// No focused element readable (error/timeout; some apps report nothing).
    case unavailable
    /// No accessibility access: ⌘V cannot be sent at all.
    case untrusted
}

/// What happens to the text of recordings sent in a batch.
enum BatchDelivery: Equatable {
    /// Paste and delete the files (field confirmed editable).
    case pasteAndRemove
    /// Paste anyway, but keep the files ("Pasted – recordings kept (menu)"):
    /// Electron/web apps (Slack, VS Code, browsers …) often do not report their text fields as editable.
    case pasteAndKeep
    /// Do not paste, only copy ("Copied – press ⌘V"), keep the files.
    case copyAndKeep
}

/// Decides whether text is pasted via ⌘V or only placed on the clipboard ("Copied – press ⌘V").
/// Principle: accessibility can only reliably detect a password field; "not editable"
/// or "unknown" is often wrong for Electron/web apps. So the text is pasted anyway.
enum DeliveryPolicy {
    /// Subrole or role of a password field.
    static let secureTextFieldRole = "AXSecureTextField"

    /// Password field? (Role or subrole `AXSecureTextField`.)
    static func isSecureField(role: String?, subrole: String?) -> Bool {
        role == secureTextFieldRole || subrole == secureTextFieldRole
    }

    /// Live dictation: always paste – except into a detected password field, or without accessibility
    /// access (⌘V would not arrive at all and the clipboard would be restored afterwards).
    static func pastesLive(_ c: FocusCheck) -> Bool {
        switch c {
        case .editable, .notEditable, .unavailable: return true
        case .secure, .untrusted: return false
        }
    }

    /// Saved recordings: always paste (except password field / no access), but delete the files only
    /// if the field is confirmed editable. Otherwise they stay saved.
    static func savedBatch(_ c: FocusCheck) -> BatchDelivery {
        switch c {
        case .editable: return .pasteAndRemove
        case .notEditable, .unavailable: return .pasteAndKeep
        case .secure, .untrusted: return .copyAndKeep
        }
    }
}
