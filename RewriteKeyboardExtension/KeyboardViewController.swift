#if canImport(RewriteKeyboardExtension)
import RewriteKeyboardExtension
#endif
#if canImport(LLMRunner)
import LLMRunner
#endif
#if canImport(UIKit)
// keep UIKit import below
#endif
// LLMRunner may be exposed via module import or bridging header depending on target setup.
import UIKit
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

final class KeyboardViewController: UIInputViewController {

    // MARK: - UI

    private let outputLabel = UILabel()
    private let statusLabel = UILabel()

    private let modeControl: UISegmentedControl = {
        let c = UISegmentedControl(items: ["Fix", "Polish"])
        c.selectedSegmentIndex = 0
        return c
    }()

    private let rewriteButton = UIButton(type: .system)
    private let replaceButton = UIButton(type: .system)
    private let copyButton = UIButton(type: .system)

    // MARK: - State

    private var lastOriginal: String = ""
    private var lastRewritten: String = ""
    private var currentRequestToken = UUID()
    private var isShifted: Bool = false
    private var letterButtons: [UIButton] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()

        let suite = UserDefaults(suiteName: "group.com.ev.sprintkeys")
        let fmEnabled = suite?.bool(forKey: "use_foundation_models") ?? false
        let temp = suite?.object(forKey: "rewrite_temperature") as? NSNumber
        let rewriteTemp = temp?.doubleValue ?? 0.2

        // Show which engine is ready to run in the status area
        if fmEnabled && fmIsAvailable() {
            self.statusLabel.text = String(format: "Apple Intelligence ready (temp: %.2f)", rewriteTemp)
        } else if NSClassFromString("LLMRunner") != nil {
            if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.ev.sprintkeys") {
                let modelURL = groupURL.appendingPathComponent("model.gguf")
                if FileManager.default.fileExists(atPath: modelURL.path) {
                    let threads = UserDefaults(suiteName: "group.com.ev.sprintkeys")?.integer(forKey: "llm_threads") ?? 6
                    llmConfigure(modelPath: modelURL.path, threads: threads)
                    self.statusLabel.text = "Local model ready (\(modelURL.lastPathComponent), threads: \(threads))"
                } else {
                    statusLabel.text = "Model not found. Open the app once to install the model."
                }
            } else {
                statusLabel.text = "App Group unavailable. Check entitlements."
            }
        } else {
            self.statusLabel.text = "LLM unavailable: LLMRunner class not found. Ensure LLMRunner.mm is added to the keyboard target and bridging header is set."
        }
    }

    // MARK: - UI Setup

    private func setupUI() {
        view.backgroundColor = .systemBackground

        outputLabel.numberOfLines = 3
        outputLabel.font = .systemFont(ofSize: 14)
        outputLabel.textColor = .label
        outputLabel.text = "Tap Rewrite to generate output."

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabel
        statusLabel.text = "Ready"

        rewriteButton.setTitle("Rewrite", for: .normal)
        replaceButton.setTitle("Replace", for: .normal)
        copyButton.setTitle("Copy", for: .normal)

        rewriteButton.addTarget(self, action: #selector(didTapRewrite), for: .touchUpInside)
        replaceButton.addTarget(self, action: #selector(didTapReplace), for: .touchUpInside)
        copyButton.addTarget(self, action: #selector(didTapCopy), for: .touchUpInside)

        let keyboardView = makeKeyboardView()

        let buttonRow = UIStackView(arrangedSubviews: [rewriteButton, replaceButton, copyButton])
        buttonRow.axis = .horizontal
        buttonRow.spacing = 10
        buttonRow.distribution = .fillEqually

        let root = UIStackView(arrangedSubviews: [modeControl, outputLabel, keyboardView, buttonRow, statusLabel])
        root.axis = .vertical
        root.spacing = 10
        root.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(root)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 10),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),
        ])

        // Disable actions until we have output
        replaceButton.isEnabled = false
        copyButton.isEnabled = false
    }

    // MARK: - Actions

    @objc private func didTapRewrite() {
        let proxy = textDocumentProxy

        // Get what the user typed before the cursor
        let before = proxy.documentContextBeforeInput ?? ""
        let chunk = lastChunk(from: before, maxChars: 800)

        guard !chunk.isEmpty else {
            statusLabel.text = "Type something first."
            return
        }

        lastOriginal = chunk
        let mode = modeControl.selectedSegmentIndex == 0 ? "Fix" : "Polish"
        statusLabel.text = "Rewriting…"
        replaceButton.isEnabled = false
        copyButton.isEnabled = false

        let requestToken = UUID()
        self.currentRequestToken = requestToken

        let suite = UserDefaults(suiteName: "group.com.ev.sprintkeys")
        let fmEnabled = suite?.bool(forKey: "use_foundation_models") ?? false
        let temp = suite?.object(forKey: "rewrite_temperature") as? NSNumber
        let rewriteTemp = temp?.doubleValue ?? 0.2
        let lang = self.textInputMode?.primaryLanguage?.replacingOccurrences(of: "-", with: "_") ?? "en_US"

        llmRewrite(text: chunk, mode: mode, useFoundationModels: fmEnabled, temperature: rewriteTemp, language: lang) { [weak self, requestToken] (result: String?, error: Error?) in
            guard let self = self else { return }
            DispatchQueue.main.async {
                guard requestToken == self.currentRequestToken else { return }
                if let error = error {
                    self.statusLabel.text = "Error: \(error.localizedDescription)"
                    self.outputLabel.text = ""
                    return
                }
                guard let result = result else {
                    self.statusLabel.text = "No result"
                    self.outputLabel.text = ""
                    return
                }
                self.lastRewritten = result
                self.outputLabel.text = result
                self.statusLabel.text = "Done"
                self.replaceButton.isEnabled = true
                self.copyButton.isEnabled = true
            }
        }
    }

    @objc private func didTapReplace() {
        guard !lastOriginal.isEmpty else { return }
        let proxy = textDocumentProxy

        // Delete exactly the chunk we rewrote
        for _ in 0..<lastOriginal.count {
            proxy.deleteBackward()
        }
        proxy.insertText(lastRewritten)

        statusLabel.text = "Replaced"
    }

    @objc private func didTapCopy() {
        UIPasteboard.general.string = lastRewritten
        statusLabel.text = "Copied"
    }

    // MARK: - Helpers

    private func lastChunk(from beforeInput: String, maxChars: Int) -> String {
        // Take the last N chars and then return the last paragraph-ish section
        let tail = String(beforeInput.suffix(maxChars))

        if let r = tail.range(of: "\n\n", options: .backwards) {
            return String(tail[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let r = tail.range(of: "\n", options: .backwards) {
            return String(tail[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return tail.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizeWhitespace(_ s: String) -> String {
        return s
            .replacingOccurrences(of: #"[\t ]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #" *\n *"#, with: "\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Simple Keyboard

    private func makeKeyboardView() -> UIView {
        letterButtons.removeAll()

        let row1 = UIStackView(); row1.axis = .horizontal; row1.spacing = 4; row1.distribution = .fillEqually
        let row2 = UIStackView(); row2.axis = .horizontal; row2.spacing = 4; row2.distribution = .fillEqually
        let row3 = UIStackView(); row3.axis = .horizontal; row3.spacing = 4; row3.distribution = .fillEqually
        let row4 = UIStackView(); row4.axis = .horizontal; row4.spacing = 6; row4.distribution = .fillEqually

        let letters1 = ["q","w","e","r","t","y","u","i","o","p"]
        let letters2 = ["a","s","d","f","g","h","j","k","l"]
        let letters3 = ["z","x","c","v","b","n","m"]

        for l in letters1 { row1.addArrangedSubview(makeLetterKey(l)) }
        for l in letters2 { row2.addArrangedSubview(makeLetterKey(l)) }

        let shift = makeSystemKey("⇧", action: #selector(shiftTapped))
        row3.addArrangedSubview(shift)
        for l in letters3 { row3.addArrangedSubview(makeLetterKey(l)) }
        let back = makeSystemKey("⌫", action: #selector(backspaceTapped))
        row3.addArrangedSubview(back)

        let next = makeSystemKey("🌐", action: #selector(nextKeyboardTapped))
        let space = makeSystemKey("Space", action: #selector(spaceTapped))
        let `return` = makeSystemKey("Return", action: #selector(returnTapped))
        row4.addArrangedSubview(next)
        row4.addArrangedSubview(space)
        row4.addArrangedSubview(`return`)

        let grid = UIStackView(arrangedSubviews: [row1, row2, row3, row4])
        grid.axis = .vertical
        grid.spacing = 6
        return grid
    }

    private func makeLetterKey(_ s: String) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(s, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 18)
        b.addTarget(self, action: #selector(letterTapped(_:)), for: .touchUpInside)
        b.heightAnchor.constraint(equalToConstant: 36).isActive = true
        letterButtons.append(b)
        return b
    }

    private func makeSystemKey(_ title: String, action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 16)
        b.addTarget(self, action: action, for: .touchUpInside)
        b.heightAnchor.constraint(equalToConstant: 36).isActive = true
        return b
    }

    @objc private func letterTapped(_ sender: UIButton) {
        guard let t = sender.currentTitle else { return }
        let ch = isShifted ? t.uppercased() : t.lowercased()
        textDocumentProxy.insertText(ch)
        if isShifted { isShifted = false; updateShiftTitles() }
    }

    @objc private func spaceTapped() { textDocumentProxy.insertText(" ") }
    @objc private func returnTapped() { textDocumentProxy.insertText("\n") }
    @objc private func backspaceTapped() { textDocumentProxy.deleteBackward() }
    @objc private func nextKeyboardTapped() { advanceToNextInputMode() }

    @objc private func shiftTapped() {
        isShifted.toggle()
        updateShiftTitles()
    }

    private func updateShiftTitles() {
        for b in letterButtons {
            let lower = b.currentTitle?.lowercased() ?? ""
            b.setTitle(isShifted ? lower.uppercased() : lower, for: .normal)
        }
    }
}

#if canImport(FoundationModels)
fileprivate func fmIsAvailable() -> Bool {
    if #available(iOS 26.0, *) {
        let model = SystemLanguageModel.default
        if case .available = model.availability { return true }
        return false
    } else {
        return false
    }
}

fileprivate func fmRewrite(text: String, mode: String, temperature: Double, completion: @escaping (String?, Error?) -> Void) -> Bool {
    if #available(iOS 26.0, *) {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return false }

        let instructions: String
        if mode == "Fix" {
            instructions = """
            You are a writing assistant. Correct spelling and grammar while preserving the original meaning and tone. Make the smallest changes necessary. Output only the corrected text.
            """
        } else {
            instructions = """
            You are a writing assistant. Improve clarity, grammar, and flow while preserving the original meaning. You may lightly rephrase to sound natural and concise. Output only the revised text.
            """
        }

        let session = LanguageModelSession(instructions: instructions)
        Task {
            do {
                let response = try await session.respond(to: text, options: GenerationOptions(temperature: max(0.0, min(2.0, temperature))))
                completion(response.content, nil)
            } catch {
                completion(nil, error)
            }
        }
        return true
    } else {
        return false
    }
}
#else
fileprivate func fmIsAvailable() -> Bool { return false }
fileprivate func fmRewrite(text: String, mode: String, temperature: Double, completion: @escaping (String?, Error?) -> Void) -> Bool { return false }
#endif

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

fileprivate func llmRewrite(text: String, mode: String, useFoundationModels: Bool, temperature: Double, language: String, completion: @escaping (String?, Error?) -> Void) {
    // Try Apple Intelligence (Foundation Models) first if available
    if useFoundationModels, fmRewrite(text: text, mode: mode, temperature: temperature, completion: completion) { return }

    guard let runner = llmRunnerObject() else {
        DispatchQueue.main.async {
            completion(nil, NSError(domain: "LLMRunner", code: -1, userInfo: [NSLocalizedDescriptionKey: "LLMRunner not available"]))
        }
        return
    }
    let sel = NSSelectorFromString("rewriteWithRequest:completion:")
    if runner.responds(to: sel) {
        let request: NSDictionary = ["input": text, "mode": mode, "lang": language, "temp": NSNumber(value: temperature)]
        let block: @convention(block) (NSString?, NSError?) -> Void = { (result, error) in
            completion(result as String?, error)
        }
        let anyBlock: AnyObject = unsafeBitCast(block, to: AnyObject.self)
        _ = runner.perform(sel, with: request, with: anyBlock)
    } else {
        // Fallback echo to keep UI responsive if method is unavailable
        DispatchQueue.global().async { completion("[\(mode)] \(text)", nil) }
    }
}

