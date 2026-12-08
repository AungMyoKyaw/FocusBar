import Foundation
import CoreGraphics
import IOKit

nonisolated enum SystemIdleTime {
    static func seconds() -> TimeInterval {
        if let hidSeconds = hidIdleSeconds() {
            return hidSeconds
        }
        return cgEventFallbackIdleSeconds()
    }

    static func hidIdleSeconds() -> TimeInterval? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        guard let property = IORegistryEntryCreateCFProperty(
            service,
            "HIDIdleTime" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return nil
        }

        if let nanoseconds = property as? NSNumber {
            return max(0, nanoseconds.doubleValue / 1_000_000_000.0)
        }
        if let data = property as? Data, data.count >= MemoryLayout<UInt64>.size {
            let nanoseconds = data.withUnsafeBytes { $0.load(as: UInt64.self) }
            return max(0, Double(nanoseconds) / 1_000_000_000.0)
        }
        return nil
    }

    static func cgEventFallbackIdleSeconds() -> TimeInterval {
        let eventTypes: [CGEventType] = [
            .keyDown,
            .flagsChanged,
            .mouseMoved,
            .leftMouseDown,
            .rightMouseDown,
            .scrollWheel,
        ]
        var minimumIdle = TimeInterval.greatestFiniteMagnitude
        for type in eventTypes {
            let elapsed = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
            if elapsed >= 0, elapsed < minimumIdle {
                minimumIdle = elapsed
            }
        }
        return minimumIdle == .greatestFiniteMagnitude ? 0 : minimumIdle
    }
}
