//
//  SprintKeysApp.swift
//  SprintKeys
//
//  Created by Evan Gresser on 1/25/26.
//

import SwiftUI
import Foundation

@main
struct SprintKeysApp: App {
    var body: some Scene {
        WindowGroup {
            EmptyView()
                .onAppear {
                    installModelIfNeeded()
                }
            ContentView()
        }
    }
}
private func installModelIfNeeded() {
    let fm = FileManager.default
    let appGroupID = "group.com.ev.sprintkeys"
    guard let containerURL = fm.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
        print("[Installer] Failed to resolve App Group container. Check entitlements for \(appGroupID)")
        return
    }

    let destinationURL = containerURL.appendingPathComponent("model.gguf")
    if fm.fileExists(atPath: destinationURL.path) {
        return
    }

    guard let bundledURL = Bundle.main.url(forResource: "model", withExtension: "gguf") else {
        print("[Installer] Bundled model.gguf not found in app bundle. Add the model to the app target.")
        return
    }

    do {
        let parent = destinationURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: nil)
        }
        try fm.copyItem(at: bundledURL, to: destinationURL)
        print("[Installer] Copied model to: \(destinationURL.path)")
    } catch {
        print("[Installer] Failed to copy model: \(error)")
    }
}

