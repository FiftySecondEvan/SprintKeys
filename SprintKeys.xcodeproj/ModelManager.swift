// ModelManager.swift
// Manages downloading and installing the model into the shared App Group container.

import Foundation
import Combine

@MainActor
final class ModelManager: ObservableObject {
    enum InstallState: Equatable {
        case notInstalled
        case downloading
        case installed
        case failed(String)
    }

    @Published var installState: InstallState = .notInstalled
    @Published var status: String = ""
    @Published var modelURLString: String = ""
    @Published var threads: Int = 6 {
        didSet { saveThreads() }
    }

    private let appGroupID = "group.com.ev.sprintkeys"
    private let modelFileName = "model.gguf"
    private let defaultsKeyThreads = "llm_threads"

    init() {
        // Default URL placeholder; replace with your hosted model.
        self.modelURLString = "https://example.com/path/to/your-model.gguf"
        self.threads = loadThreads()
        refreshInstallState()
    }

    func refreshInstallState() {
        if let url = appGroupModelURL(), FileManager.default.fileExists(atPath: url.path) {
            installState = .installed
            status = "Model installed at \(url.lastPathComponent)"
        } else {
            installState = .notInstalled
            status = "Model not installed"
        }
    }

    func appGroupContainerURL() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    func appGroupModelURL() -> URL? {
        appGroupContainerURL()?.appendingPathComponent(modelFileName)
    }

    func installModel() async {
        guard let remoteURL = URL(string: modelURLString) else {
            installState = .failed("Invalid URL")
            status = "Invalid URL"
            return
        }
        guard let destURL = appGroupModelURL() else {
            installState = .failed("App Group unavailable")
            status = "App Group unavailable"
            return
        }

        installState = .downloading
        status = "Downloading…"

        do {
            let (tempURL, _) = try await URLSession.shared.download(from: remoteURL)
            // Ensure container exists
            let container = destURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
            // Remove existing file if present
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: destURL)
            installState = .installed
            status = "Model installed"
        } catch {
            installState = .failed(error.localizedDescription)
            status = "Download failed: \(error.localizedDescription)"
        }
    }

    func deleteModel() {
        guard let destURL = appGroupModelURL() else { return }
        do {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            installState = .notInstalled
            status = "Model deleted"
        } catch {
            installState = .failed(error.localizedDescription)
            status = "Delete failed: \(error.localizedDescription)"
        }
    }

    private func loadThreads() -> Int {
        if let suite = UserDefaults(suiteName: appGroupID) {
            let t = suite.integer(forKey: defaultsKeyThreads)
            return max(1, t == 0 ? 6 : t)
        }
        let t = UserDefaults.standard.integer(forKey: defaultsKeyThreads)
        return max(1, t == 0 ? 6 : t)
    }

    private func saveThreads() {
        if let suite = UserDefaults(suiteName: appGroupID) {
            suite.set(threads, forKey: defaultsKeyThreads)
        }
        UserDefaults.standard.set(threads, forKey: defaultsKeyThreads)
    }
}
