import Foundation
import Carbon.HIToolbox

@MainActor
final class GlobalHotkeyService {
    var onStartPause: (() -> Void)?
    var onReset: (() -> Void)?
    var onSkip: (() -> Void)?

    nonisolated(unsafe) private var eventHandlerRef: EventHandlerRef?
    nonisolated(unsafe) private var startPauseRef: EventHotKeyRef?
    nonisolated(unsafe) private var resetRef: EventHotKeyRef?
    nonisolated(unsafe) private var skipRef: EventHotKeyRef?
    private var isRegistered = false
    private let defaults: UserDefaults

    private static let signature: OSType = 0x46424152 // 'FBAR'

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            reregister()
        } else {
            unregister()
        }
    }

    func reregister() {
        unregister()
        register()
    }

    func register() {
        guard !isRegistered else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let userData, let eventRef else { return OSStatus(eventNotHandledErr) }
                let service = Unmanaged<GlobalHotkeyService>.fromOpaque(userData).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr else { return err }
                let id = hotKeyID.id
                MainActor.assumeIsolated {
                    guard service.isRegistered else { return }
                    service.handleHotKey(id: id)
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )

        guard status == noErr else {
            LoggingService.logError(.unknown("Failed to install global hotkey handler: \(status)"), context: "GlobalHotkeyService")
            return
        }

        let startPause = HotkeyBinding.load(forKey: UserDefaultsKeys.hotkeyStartPause, default: .defaultStartPause, from: defaults)
        let reset = HotkeyBinding.load(forKey: UserDefaultsKeys.hotkeyReset, default: .defaultReset, from: defaults)
        let skip = HotkeyBinding.load(forKey: UserDefaultsKeys.hotkeySkip, default: .defaultSkip, from: defaults)

        RegisterEventHotKey(
            startPause.keyCode,
            startPause.carbonModifiers,
            EventHotKeyID(signature: Self.signature, id: 1),
            GetApplicationEventTarget(),
            0,
            &startPauseRef
        )
        RegisterEventHotKey(
            reset.keyCode,
            reset.carbonModifiers,
            EventHotKeyID(signature: Self.signature, id: 2),
            GetApplicationEventTarget(),
            0,
            &resetRef
        )
        RegisterEventHotKey(
            skip.keyCode,
            skip.carbonModifiers,
            EventHotKeyID(signature: Self.signature, id: 3),
            GetApplicationEventTarget(),
            0,
            &skipRef
        )

        isRegistered = true
        LoggingService.logInfo("Global hotkeys registered (\(startPause.displayString) / \(reset.displayString) / \(skip.displayString))", category: .timer)
    }

    func unregister() {
        if let startPauseRef { UnregisterEventHotKey(startPauseRef) }
        if let resetRef { UnregisterEventHotKey(resetRef) }
        if let skipRef { UnregisterEventHotKey(skipRef) }
        startPauseRef = nil
        resetRef = nil
        skipRef = nil

        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
        eventHandlerRef = nil
        isRegistered = false
    }

    private func handleHotKey(id: UInt32) {
        switch id {
        case 1: onStartPause?()
        case 2: onReset?()
        case 3: onSkip?()
        default: break
        }
    }

    deinit {
        if let startPauseRef { UnregisterEventHotKey(startPauseRef) }
        if let resetRef { UnregisterEventHotKey(resetRef) }
        if let skipRef { UnregisterEventHotKey(skipRef) }
        if let eventHandlerRef { RemoveEventHandler(eventHandlerRef) }
    }
}
