// Settings ▸ Command Line & Agents in the Mac App Store edition.
//
// The App Store build leaves out Sources/App/CommandLinePane.swift and
// CommandLineTool.swift (see appstore/project.yml): a sandboxed app can't link
// `repeatcrop` into a PATH folder, ask for administrator rights, run a login shell
// or write the agent skill into ~/.claude or ~/.agents. This pane, with the same
// name, points to the free Homebrew edition for the command line instead.

import AppKit
import SwiftUI

struct CommandLinePane: View {
    static let brewCommand = "brew install --cask repeat-and-crop"
    @State private var copied = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("The `repeatcrop` command and the AI agent skill come with the free Homebrew edition of \(SettingsFile.appName). Install it in Terminal:")
                    HStack {
                        Text(verbatim: Self.brewCommand).font(.callout.monospaced()).textSelection(.enabled)
                        Spacer()
                        Button(copied ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Self.brewCommand, forType: .string)
                            copied = true
                        }
                    }
                    Text("Then add the skill for your agents with `repeatcrop skill install`. [How to set up agents](https://tombigel.github.io/RepeatAndCrop/docs.html#agents)")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } header: {
                Text("Command line and AI agents")
            } footer: {
                Text("Both editions read and write the same .repeatcrop projects.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
