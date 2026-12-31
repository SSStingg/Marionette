// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import MarionetteKit
import SwiftUI

/// Chooses and orders what a session's toolbar holds. The rest is in its More menu.
struct ToolbarSettingsView: View {
    @Binding var tools: [SessionTool]

    var body: some View {
        List {
            Section {
                ForEach(tools) { tool in
                    Label(tool.title, systemImage: tool.systemImage)
                        .accessibilityIdentifier("toolbar-tool-\(tool.rawValue)")
                }
                .onMove { tools.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { tools.remove(atOffsets: $0) }
            }
            let others = SessionTool.others(than: tools).filter { $0 != .inputPanel }
            if !others.isEmpty {
                Section("More Controls") {
                    // Not the ids of the rows above: a row that only moved up would get no handle there.
                    ForEach(others, id: \.rawValue) { tool in
                        Button {
                            withAnimation { tools.append(tool) }
                        } label: {
                            HStack(spacing: 16) {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.white, .green)
                                    .imageScale(.large)
                                Label(tool.title, systemImage: tool.systemImage)
                            }
                        }
                        .tint(.primary)
                        .accessibilityLabel("Add \(tool.title)")
                        .accessibilityIdentifier("add-tool-\(tool.rawValue)")
                    }
                }
            }
            Section {
                Button("Reset to Default") { withAnimation { tools = SessionTool.standard } }
                    .disabled(tools == SessionTool.standard)
                    .accessibilityIdentifier("reset-toolbar")
            }
        }
        // The list is there to be edited: no Edit button to find first.
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Toolbar")
        .navigationBarTitleDisplayMode(.inline)
    }
}
