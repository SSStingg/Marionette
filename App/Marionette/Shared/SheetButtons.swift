// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The ✓ that finishes a sheet, for `.confirmationAction`. Where the word says what is about to
/// happen (Connect, Trust), the button keeps the word.
struct ConfirmButton: View {
    /// What VoiceOver calls it.
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey = "Done", action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(role: .confirm, action: action)
            .accessibilityLabel(title)
    }
}

/// The ✕ that leaves a sheet and changes nothing, for `.cancellationAction`.
struct CancelButton: View {
    let action: () -> Void

    var body: some View {
        Button(role: .cancel, action: action)
            .accessibilityLabel("Cancel")
    }
}
