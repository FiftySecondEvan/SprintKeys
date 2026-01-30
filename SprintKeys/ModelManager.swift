import Foundation
import SwiftUI
import Combine

@MainActor
public final class ModelManager: ObservableObject {
    enum InstallState: Equatable {
        case notInstalled
        case downloading
        case installed
        case failed(String)
    }

    @Published var installState: InstallState = .notInstalled
    @Published var modelURLString: String = ""
    @Published var threads: Int = UserDefaults(suiteName: "group.com.ev.sprintkeys")?.integer(forKey: "llm_threads") ?? 4 {
        didSet {
            UserDefaults(suiteName: "group.com.ev.sprintkeys")?.set(threads, forKey: "llm_threads")
        }
    }

    @Published var useFoundationModels: Bool = UserDefaults(suiteName: "group.com.ev.sprintkeys")?.bool(forKey: "use_foundation_models") ?? false {
        didSet {
            UserDefaults(suiteName: "group.com.ev.sprintkeys")?.set(useFoundationModels, forKey: "use_foundation_models")
        }
    }

    @Published var temperature: Double = {
        let suite = UserDefaults(suiteName: "group.com.ev.sprintkeys")
        if let number = suite?.object(forKey: "rewrite_temperature") as? NSNumber {
            return number.doubleValue
        }
        return 0.2
    }() {
        didSet {
            UserDefaults(suiteName: "group.com.ev.sprintkeys")?.set(temperature, forKey: "rewrite_temperature")
        }
    }

    @Published var status: String = ""

    public init() {}

    func refreshInstallState() {
        if let url = appGroupModelURL() {
            installState = .installed
            status = "Model installed at \(url.path)"
        } else {
            installState = .notInstalled
            status = statusText(for: installState)
        }
    }

    func appGroupModelURL() -> URL? {
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.ev.sprintkeys") else {
            return nil
        }
        let destination = groupURL.appendingPathComponent("model.gguf")
        return FileManager.default.fileExists(atPath: destination.path) ? destination : nil
    }

    func installModel() async {
        guard !modelURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            installState = .failed("Invalid URL")
            status = statusText(for: installState)
            return
        }

        installState = .downloading
        status = statusText(for: installState)

        // Simulate a download/install delay
        try? await Task.sleep(nanoseconds: 700_000_000)

        // For this stub, consider any non-empty URL a success
        installState = .installed
        status = statusText(for: installState)
    }

    func deleteModel() {
        installState = .notInstalled
        status = statusText(for: installState)
    }

    private func statusText(for state: InstallState) -> String {
        switch state {
        case .notInstalled:
            return "Model not installed"
        case .downloading:
            return "Downloading model…"
        case .installed:
            return "Model installed"
        case .failed(let message):
            return "Install failed: \(message)"
        }
    }

    func handlePickedFile(url: URL) {
        // Persist the raw URL string for visibility/debugging
        self.modelURLString = url.absoluteString
        guard let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.ev.sprintkeys") else {
            installState = .failed("App Group unavailable. Check entitlements.")
            status = statusText(for: installState)
            return
        }
        let destination = groupURL.appendingPathComponent("model.gguf")

        do {
            // Start install
            installState = .downloading
            status = statusText(for: installState)

            // Ensure the destination does not contain an old model
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }

            // Start accessing security-scoped resource if needed
            var didStartAccessing = url.startAccessingSecurityScopedResource()
            defer { if didStartAccessing { url.stopAccessingSecurityScopedResource() } }

            // Copy the picked file into the App Group
            try FileManager.default.copyItem(at: url, to: destination)

            // Success
            installState = .installed
            status = "Model installed at \(destination.path)"
        } catch {
            installState = .failed("Copy failed: \(error.localizedDescription)")
            status = statusText(for: installState)
        }
    }
}

