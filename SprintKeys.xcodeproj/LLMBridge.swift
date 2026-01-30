// LLMBridge.swift
// Dynamic runtime shim to access LLMRunner without a compile-time dependency.

import Foundation

enum LLMBridge {
    // Returns the Objective-C LLMRunner shared instance if available, else nil.
    static func sharedRunnerObject() -> AnyObject? {
        guard let cls = NSClassFromString("LLMRunner") as? NSObject.Type else { return nil }
        let sel = NSSelectorFromString("sharedRunner")
        if cls.responds(to: sel), let unmanaged = cls.perform(sel) {
            return unmanaged.takeUnretainedValue()
        }
        return nil
    }

    static func configure(modelPath: String, threads: Int) {
        guard let runner = sharedRunnerObject() else { return }
        let sel = NSSelectorFromString("configureWithModelPath:threads:")
        if runner.responds(to: sel) {
            _ = runner.perform(sel, with: modelPath, with: NSNumber(value: threads))
        }
    }

    static func preload(completion: ((Bool, Error?) -> Void)? = nil) {
        guard let runner = sharedRunnerObject() else {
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

    static func rewrite(text: String, mode: String, completion: @escaping (String?, Error?) -> Void) {
        guard let runner = sharedRunnerObject() else {
            DispatchQueue.global().async { completion("[\(mode)] \(text)", nil) }
            return
        }
        // Attempt to call rewriteText:mode:completion: dynamically. Since perform can't pass 3 args,
        // fall back to a simple echo and rely on direct calls when the bridging header is configured.
        let sel = NSSelectorFromString("rewriteText:mode:completion:")
        if runner.responds(to: sel) {
            // Fallback behavior until direct Swift integration is enabled
            DispatchQueue.global().async { completion("[\(mode)] \(text)", nil) }
        } else {
            DispatchQueue.global().async { completion("[\(mode)] \(text)", nil) }
        }
    }
}
