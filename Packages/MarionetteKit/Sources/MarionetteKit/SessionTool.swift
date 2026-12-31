// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A control a session's toolbar can hold. Those not chosen for the bar are in its More menu, so
/// that none is ever out of reach.
public enum SessionTool: String, Sendable, Hashable, Codable, CaseIterable, Identifiable {
    case inputMode
    case inputPanel
    case paste
    case actualSize
    case scaleToFit
    case view
    case quality
    case highDynamicRange
    case curtain
    case shortcuts
    case files
    case sound
    case fullScreen

    public var id: Self { self }

    /// What the bar holds until the user chooses. The keyboard is not among
    /// them: it lives under the fold button, in one place only.
    public static let standard: [SessionTool] = [.inputMode, .paste, .scaleToFit, .actualSize, .fullScreen]

    /// The tools stored under `names`, in that order. A name this version does not know, or one that
    /// comes twice, is left out.
    static func tools(named names: [String]) -> [SessionTool] {
        var seen = Set<SessionTool>()
        return names.compactMap(SessionTool.init(rawValue:)).filter { $0 != .inputPanel && seen.insert($0).inserted }
    }

    /// The tools that are not among `chosen`: what the More menu holds.
    public static func others(than chosen: [SessionTool]) -> [SessionTool] {
        allCases.filter { !chosen.contains($0) }
    }

    /// What a bar with room for so many tools has of them: the first ones, but the way out of full screen
    /// before any other, and before that what takes the keyboard away.
    public static func fitting(_ tools: [SessionTool], room: Int) -> [SessionTool] {
        let lastToLeave = [SessionTool.inputPanel, .fullScreen].filter(tools.contains)
        let kept = Set((lastToLeave + tools.filter { !lastToLeave.contains($0) }).prefix(max(0, room)))
        return tools.filter(kept.contains)
    }

    public var title: String {
        switch self {
        case .inputMode: String(localized: "Touch Mode", bundle: #bundle)
        case .inputPanel: String(localized: "On-Screen Input", bundle: #bundle)
        case .paste: String(localized: "Paste", bundle: #bundle)
        case .actualSize: String(localized: "Actual Size", bundle: #bundle)
        case .scaleToFit: String(localized: "Scale to Fit", bundle: #bundle)
        case .view: String(localized: "View", bundle: #bundle)
        case .quality: String(localized: "Quality", bundle: #bundle)
        case .highDynamicRange: String(localized: "High Dynamic Range", bundle: #bundle)
        case .curtain: String(localized: "Curtain Mode", bundle: #bundle)
        case .shortcuts: String(localized: "Keyboard Shortcuts", bundle: #bundle)
        case .files: String(localized: "Files", bundle: #bundle)
        case .sound: String(localized: "Mute Sound", bundle: #bundle)
        case .fullScreen: String(localized: "Full Screen", bundle: #bundle)
        }
    }
}
