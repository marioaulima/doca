//
//  FeedbackSettingsView.swift
//  Docky
//
//  Doca takes feedback as public GitHub issues. Docky's version mailed its
//  maintainer a diagnostic bundle; an issue is public, so nothing beyond the
//  version numbers shown here is ever included.
//

import AppKit
import SwiftUI

struct FeedbackSettingsView: View {
    private static let newIssueURL = URL(string: "https://github.com/marioaulima/doca/issues/new")!

    var body: some View {
        Form {
            Section("Feedback") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Found a bug or have an idea? Open an issue on GitHub.")
                        .font(.headline)

                    Text("Issues are public. Only the details below are filled in for you, and you can edit them before sending.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(Self.environmentSummary)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    Button("Open an Issue…") { openIssue() }
                }
                .padding(.vertical, 4)
            }

            Section("About") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Doca is a fork of Docky by Jose Quintero, released under GPL-3.0.")
                        .fixedSize(horizontal: false, vertical: true)
                    Link("Docky on GitHub", destination: URL(string: "https://github.com/josejuanqm/docky")!)
                }
                .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
    }

    private static var environmentSummary: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return "Doca \(version)\nmacOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
    }

    private func openIssue() {
        var components = URLComponents(url: Self.newIssueURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "body", value: "\n\n---\n\(Self.environmentSummary)")
        ]
        NSWorkspace.shared.open(components?.url ?? Self.newIssueURL)
    }
}
