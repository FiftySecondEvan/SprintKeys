import Foundation

/// Copies a bundled `model.gguf` into the shared App Group container on first launch.
/// The keyboard extension will load the model from this shared location.
struct ModelInstaller {
    static let appGroupID = "group.com.ev.sprintkeys"

    /// Attempts to copy `model.gguf` from the app bundle into the App Group container
    /// if it is not already present.
    static func installModelIfNeeded() {
        let fm = FileManager.default
        guard let containerURL = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            print("[ModelInstaller] Failed to resolve App Group container. Check entitlements for \(appGroupID)")
            return
        }

        let destinationURL = containerURL.appendingPathComponent("model.gguf")
        if fm.fileExists(atPath: destinationURL.path) {
            // Already installed
            return
        }

        guard let bundledURL = Bundle.main.url(forResource: "model", withExtension: "gguf") else {
            print("[ModelInstaller] Bundled model.gguf not found in app bundle. Add the model to the app target.")
            return
        }

        do {
            // Ensure parent directory exists (usually the container root already exists)
            let parent = destinationURL.deletingLastPathComponent()
            if !fm.fileExists(atPath: parent.path) {
                try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: nil)
            }
            try fm.copyItem(at: bundledURL, to: destinationURL)
            print("[ModelInstaller] Copied model to: \(destinationURL.path)")
        } catch {
            print("[ModelInstaller] Failed to copy model: \(error)")
        }
    }
}
