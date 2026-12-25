// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

/// How much a display made for a pane shows on it, as in iPadOS's setting of the same name: the shape
/// stays, and everything is drawn larger or smaller.
public enum DisplayZoom: String, Sendable, Hashable, Codable, CaseIterable {
    case largerText
    case standard
    case moreSpace

    /// Points of the remote display for each one it has at ``standard``.
    var pointFactor: Double {
        switch self {
        case .largerText: 0.75
        case .standard: 1
        case .moreSpace: 4.0 / 3
        }
    }
}
