import Foundation
import CoreAudio
import CoreGraphics

protocol CallSuppressionChecking: Sendable {
    func isCallOrScreenShareActive() -> Bool
}

final class CallSuppressionService: CallSuppressionChecking {
    func isCallOrScreenShareActive() -> Bool {
        isMicrophoneInputActive() || isScreenSharingActive()
    }

    private func isMicrophoneInputActive() -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var defaultDeviceID: AudioDeviceID = kAudioObjectUnknown
        var dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize,
            &defaultDeviceID
        )
        guard status == noErr, defaultDeviceID != kAudioObjectUnknown else {
            return false
        }

        // Ignore virtual/aggregate loopback devices (e.g., BlackHole, Krisp, OBS virtual audio)
        // that often stay "running" in the background even when no call is active.
        if isVirtualOrAggregateDevice(deviceID: defaultDeviceID) {
            return false
        }

        return isDeviceRunningSomewhere(deviceID: defaultDeviceID)
    }

    private func isVirtualOrAggregateDevice(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transportType: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &transportType)
        guard status == noErr else { return false }
        return transportType == kAudioDeviceTransportTypeVirtual
            || transportType == kAudioDeviceTransportTypeAggregate
    }

    private func isDeviceRunningSomewhere(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var isRunning: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &isRunning)
        return status == noErr && isRunning != 0
    }

    private func isScreenSharingActive() -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfo = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        for info in windowInfo {
            let owner = (info[kCGWindowOwnerName as String] as? String) ?? ""
            if owner == "ScreensharingAgent" {
                return true
            }
        }
        return false
    }
}
