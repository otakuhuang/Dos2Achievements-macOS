import AppKit
import Foundation

public enum ProcessGuard {
    public static func isGameRunning(at gameAppURL: URL) -> Bool {
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.larian.dos2").isEmpty == false {
            return true
        }

        let target = gameAppURL.standardizedFileURL
        return NSWorkspace.shared.runningApplications.contains { application in
            application.bundleURL?.standardizedFileURL == target
        }
    }
}
