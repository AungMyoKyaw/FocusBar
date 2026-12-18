import Foundation
import AppKit

@MainActor
final class MediaControlService {
    func pauseMediaPlayersIfRunning() {
        #if !MAC_APP_STORE
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if running.contains("com.apple.Music") {
            runAppleScript("if application \"Music\" is running then tell application \"Music\" to pause")
        }
        if running.contains("com.spotify.client") {
            runAppleScript("if application \"Spotify\" is running then tell application \"Spotify\" to pause")
        }
        #endif
    }

    #if !MAC_APP_STORE
    private func runAppleScript(_ script: String) {
        guard let appleScript = NSAppleScript(source: script) else {
            LoggingService.logError(.unknown("Failed to compile media pause AppleScript"), context: "MediaControlService")
            return
        }
        var errorInfo: NSDictionary?
        appleScript.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let message = (errorInfo[NSAppleScript.errorMessage] as? String) ?? "\(errorInfo)"
            LoggingService.logError(.unknown("Media pause AppleEvent failed: \(message)"), context: "MediaControlService")
        }
    }
    #endif
}
