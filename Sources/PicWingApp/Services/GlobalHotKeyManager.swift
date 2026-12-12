import PicWingCore
import Carbon
import Foundation

enum GlobalHotKeyError: Error, LocalizedError {
    case installFailed(OSStatus)
    case registrationFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .installFailed(let status): return L("全局快捷键事件监听注册失败（%@）", status)
        case .registrationFailed(let status): return L("全局快捷键注册失败（%@）", status)
        }
    }
}

protocol HotKeyRegistering {
    func register(action: @escaping @Sendable () -> Void) throws
    func unregister()
}

final class GlobalHotKeyManager: HotKeyRegistering {
    static let defaultKeyCode = UInt32(kVK_ANSI_U)
    static let defaultModifiers = UInt32(cmdKey | shiftKey)

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var action: (@Sendable () -> Void)?

    func register(action: @escaping @Sendable () -> Void) throws {
        unregister()
        self.action = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetEventDispatcherTarget(),
            picWingHotKeyEventHandler,
            1,
            &eventType,
            selfPointer,
            &eventHandlerRef
        )
        guard installStatus == noErr else {
            throw GlobalHotKeyError.installFailed(installStatus)
        }

        let hotKeyID = EventHotKeyID(signature: 0x50494357, id: 1)
        let registrationStatus = RegisterEventHotKey(
            Self.defaultKeyCode,
            Self.defaultModifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &hotKeyRef
        )
        guard registrationStatus == noErr else {
            unregister()
            throw GlobalHotKeyError.registrationFailed(registrationStatus)
        }
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
        action = nil
    }

    fileprivate func trigger() {
        action?()
    }

    deinit {
        unregister()
    }
}

private func picWingHotKeyEventHandler(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else { return noErr }
    let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
    manager.trigger()
    return noErr
}
