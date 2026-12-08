import Foundation
import AppKit
import CoreAudio
import CoreGraphics

protocol CallSuppressionChecking: Sendable {
    func isCallOrScreenShareActive() -> Bool
}

final class CallSuppressionService: CallSuppressionChecking {
    private static let conferencingBundleIDs: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "com.tinyspeck.slackmacgap",
        "com.hnc.Discord",
        "com.apple.FaceTime",
        "com.cisco.webexmeetingsapp",
        "com.loom.desktop",
        "com.skype.skype",
        "app.tuple.app",
        "com.around.Around",
    ]

    private static let screenShareProcessNames: Set<String> = [
        "ScreensharingAgent",
        "CptHost", // Zoom screen share host
    ]

    func isCallOrScreenShareActive() -> Bool {
        isMicrophoneInputActive() || isScreenSharingActive()
    }

    private func isMicrophoneInputActive() -> Bool {
        let inputDevices = allAudioInputDevices()
        guard !inputDevices.isEmpty else { return false }

        let conferencingRunning = isConferencingAppRunning()
        for deviceID in inputDevices {
            guard isDeviceRunningSomewhere(deviceID: deviceID) else { continue }
            if !isVirtualOrAggregateDevice(deviceID: deviceID) {
                return true
            }
            // Virtual/aggregate devices (Krisp, OBS, BlackHole, Loopback) count as an active call
            // when a conferencing app is also running.
            if conferencingRunning {
                return true
            }
        }
        return false
    }

    private func allAudioInputDevices() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        ) == noErr, dataSize > 0 else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: kAudioObjectUnknown, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize,
            &devices
        ) == noErr else {
            return []
        }

        return devices.filter { hasInputStreams(deviceID: $0) }
    }

    private func hasInputStreams(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize)
        return status == noErr && dataSize > 0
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

    private func isConferencingAppRunning() -> Bool {
        let running = NSWorkspace.shared.runningApplications
        return running.contains { app in
            guard let id = app.bundleIdentifier else { return false }
            return Self.conferencingBundleIDs.contains(id)
        }
    }

    private func isScreenSharingActive() -> Bool {
        let running = NSWorkspace.shared.runningApplications
        if running.contains(where: { app in
            guard let name = app.localizedName else { return false }
            return Self.screenShareProcessNames.contains(name)
        }) {
            return true
        }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfo = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        for info in windowInfo {
            let owner = (info[kCGWindowOwnerName as String] as? String) ?? ""
            if Self.screenShareProcessNames.contains(owner) {
                return true
            }
        }
        return false
    }
}
