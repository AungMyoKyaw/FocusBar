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
        Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            try? process.run()
            process.waitUntilExit()
        }
    }
    #endif
}
