import Foundation
import Combine

final class ContentViewModel: ObservableObject {
    enum InstallState: Equatable {
        case notInstalled
        case downloading
        case installed
        case failed(String)
    }
    
    @Published var installState: InstallState = .notInstalled
    @Published var status: String = ""
    @Published var threads: Int = 6 {
        didSet {
            let defaults = UserDefaults(suiteName: "group.com.ev.sprintkeys")
            defaults?.set(threads, forKey: "llm_threads")
        }
    }
    @Published var modelURLString: String = ""
    
    private let appGroupID = "group.com.ev.sprintkeys"
    private let modelFileName = "model.gguf"
    
    func refreshInstallState() {
        guard let modelURL = appGroupModelURL() else {
            DispatchQueue.main.async {
                self.installState = .notInstalled
                self.status = "Model not installed."
            }
            return
        }
        let exists = FileManager.default.fileExists(atPath: modelURL.path)
        DispatchQueue.main.async {
            if exists {
                self.installState = .installed
                self.status = "Model installed."
            } else {
                self.installState = .notInstalled
                self.status = "Model not installed."
            }
        }
    }
    
    func installModel() async {
        DispatchQueue.main.async {
            self.installState = .downloading
            self.status = "Installing model..."
        }
        
        guard let sourceURL = URL(string: modelURLString),
              sourceURL.isFileURL else {
            DispatchQueue.main.async {
                self.installState = .failed("Invalid model URL.")
                self.status = "Invalid model URL."
            }
            return
        }
        
        guard let destURL = appGroupModelURL(forCreate: true) else {
            DispatchQueue.main.async {
                self.installState = .failed("Failed to access app group directory.")
                self.status = "Failed to access app group directory."
            }
            return
        }
        
        do {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            DispatchQueue.main.async {
                self.installState = .installed
                self.status = "Model installed successfully."
            }
        } catch {
            DispatchQueue.main.async {
                self.installState = .failed("Install failed: \(error.localizedDescription)")
                self.status = "Install failed: \(error.localizedDescription)"
            }
        }
    }
    
    func deleteModel() {
        guard let modelURL = appGroupModelURL() else {
            DispatchQueue.main.async {
                self.installState = .notInstalled
                self.status = "Model not installed."
            }
            return
        }
        do {
            if FileManager.default.fileExists(atPath: modelURL.path) {
                try FileManager.default.removeItem(at: modelURL)
            }
            DispatchQueue.main.async {
                self.installState = .notInstalled
                self.status = "Model deleted."
            }
        } catch {
            DispatchQueue.main.async {
                self.installState = .failed("Delete failed: \(error.localizedDescription)")
                self.status = "Delete failed: \(error.localizedDescription)"
            }
        }
    }
    
    func appGroupModelURL(forCreate: Bool = false) -> URL? {
        guard let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            return nil
        }
        let url = containerURL.appendingPathComponent(modelFileName)
        if forCreate {
            // Ensure the directory exists if asked for create
            let dir = containerURL
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
            } catch {
                return nil
            }
        }
        return url
    }
}
