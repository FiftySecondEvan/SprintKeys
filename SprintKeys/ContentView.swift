#if canImport(LLMRunner)
import LLMRunner
#endif
import UniformTypeIdentifiers
import SwiftUI
import Foundation

struct ContentView: View {
    @StateObject private var modelManager = ModelManager()
    @State private var isShowingFileImporter = false

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Model")) {
                    HStack {
                        Text("State")
                        Spacer()
                        Text(stateText)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Location")
                        Spacer()
                        Text(modelLocationText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                    }
                    TextField("Model URL", text: $modelManager.modelURLString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Button("Choose File") {
                            isShowingFileImporter = true
                        }

                        Button("Download / Install") {
                            Task { await modelManager.installModel() }
                        }
                        .disabled(modelManager.installState == .downloading)

                        Button("Delete") {
                            modelManager.deleteModel()
                        }
                        .tint(.red)
                    }
                    if case .failed(let message) = modelManager.installState {
                        Text(message)
                            .foregroundStyle(.red)
                    }
                }

                Section(header: Text("Performance")) {
                    Stepper(value: $modelManager.threads, in: 1...16) {
                        HStack {
                            Text("Threads")
                            Spacer()
                            Text("\(modelManager.threads)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text("Threads control how many CPU cores the local model uses in parallel. Higher values can reduce latency but use more CPU and heat. Start with 2–4 and adjust for your device.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle(isOn: $modelManager.useFoundationModels) {
                        VStack(alignment: .leading) {
                            Text("Use Apple Intelligence (on-device)")
                            Text("When available on this device, use the system model for stronger rewrites.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Temperature")
                            Spacer()
                            Text(String(format: "%.2f", modelManager.temperature))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $modelManager.temperature, in: 0...1, step: 0.05)
                    }
                    Button("Preload Model") {
                        preloadModel()
                    }
                }

                Section(footer: Text(modelManager.status)) {
                    EmptyView()
                }
            }
            .navigationTitle("SprintKeys Settings")
            .onAppear { modelManager.refreshInstallState() }
            .fileImporter(isPresented: $isShowingFileImporter, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        modelManager.handlePickedFile(url: url)
                    }
                case .failure(let error):
                    modelManager.status = "File pick failed: \(error.localizedDescription)"
                }
            }
        }
    }

    private var stateText: String {
        switch modelManager.installState {
        case .notInstalled: return "Not installed"
        case .downloading: return "Downloading…"
        case .installed: return "Installed"
        case .failed: return "Failed"
        }
    }

    private var modelLocationText: String {
        if let url = modelManager.appGroupModelURL() {
            return url.path
        }
        return "Unavailable"
    }

    private func preloadModel() {
        guard let url = modelManager.appGroupModelURL() else {
            modelManager.status = "Model not installed in App Group. Open the app once to install or choose a file."
            return
        }

        // Use dynamic lookup via LLMBridge so we don't require a Swift module import.
        guard llmRunnerObject() != nil else {
            modelManager.status = "LLM unavailable: LLMRunner class not found. Ensure LLMRunner.mm is added to the SprintKeys target membership."
            return
        }

        llmConfigure(modelPath: url.path, threads: modelManager.threads)
        llmPreload { (success: Bool, error: Error?) in
            if let error = error {
                modelManager.status = "LLM initialization error: \(error.localizedDescription)"
            } else {
                modelManager.status = success ? "LLM ready (warmup ok)" : "LLM preload failed"
            }
        }
    }
}

fileprivate func llmRunnerObject() -> AnyObject? {
    guard let cls = NSClassFromString("LLMRunner") as? NSObject.Type else { return nil }
    let sel = NSSelectorFromString("sharedRunner")
    if cls.responds(to: sel), let unmanaged = cls.perform(sel) {
        return unmanaged.takeUnretainedValue()
    }
    return nil
}

fileprivate func llmConfigure(modelPath: String, threads: Int) {
    guard let runner = llmRunnerObject() else { return }
    let sel = NSSelectorFromString("configureWithModelPath:threads:")
    if runner.responds(to: sel) {
        _ = runner.perform(sel, with: modelPath, with: NSNumber(value: threads))
    }
}

fileprivate func llmPreload(completion: ((Bool, Error?) -> Void)? = nil) {
    guard let runner = llmRunnerObject() else {
        completion?(false, nil)
        return
    }
    let sel = NSSelectorFromString("preloadModelWithCompletion:")
    if runner.responds(to: sel) {
        let block: @convention(block) (Bool, NSError?) -> Void = { (success, error) in
            completion?(success, error)
        }
        let anyBlock: AnyObject = unsafeBitCast(block, to: AnyObject.self)
        _ = runner.perform(sel, with: anyBlock)
    } else {
        completion?(false, nil)
    }
}

#Preview {
    ContentView()
}

