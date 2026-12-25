// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

/// The text the system keyboard believes it is editing.
///
/// What is typed goes to another computer, whose text this device cannot see, but the keyboard needs
/// some: it repeats a held Delete only while there is text before the insertion point, and swipe
/// typing, dictation and input methods replace what they put there. The document is stand-in text
/// followed by what the keyboard itself has typed since anything else happened. Whatever the
/// keyboard does to it comes back as an ``Edit`` for the remote computer: Delete presses, then text.
///
/// Positions count UTF-16 code units from the start, as UIKit's own text views do: the keyboard
/// measures the text it is given and expects the same distances here.
public struct KeyboardDocument: Sendable, Hashable {
    /// What a change of the document is at the remote computer.
    public struct Edit: Sendable, Hashable {
        /// Characters to delete before the insertion point.
        public var deletions = 0
        public var insertion = ""

        public init(deletions: Int = 0, insertion: String = "") {
            self.deletions = deletions
            self.insertion = insertion
        }
    }

    /// The length of the stand-in text at first.
    static let standInCount = 200
    /// How much of what was typed is kept.
    static let typedLimit = 4096

    /// The length of the stand-in text. Typed text beyond the limit becomes part of it, so that the
    /// positions the keyboard holds stay right.
    private var standInCount = Self.standInCount
    private var typed = ""
    /// What is at the remote computer: `typed`, but for a deletion that waits.
    private var sent = ""
    /// The keyboard deleted text from before the document started over, and may insert it again.
    private var isRefillLate = false
    /// What an input method is still composing: not sent until it is settled.
    private var marked = ""
    private var selected: Range<Int>?

    public init() {}

    public var count: Int { standInCount + typed.utf16.count + marked.utf16.count }

    /// The selection; an empty one is the insertion point, which is always at the end.
    public var selection: Range<Int> { selected ?? count..<count }

    /// What an input method is still composing.
    public var markedText: String { marked }

    public var markedRange: Range<Int>? { marked.isEmpty ? nil : count - marked.utf16.count..<count }

    /// The text as the keyboard is shown it. The character before a space at the end is a comma:
    /// after a letter and a space, the keyboard makes a full stop of a second space, and two spaces
    /// typed at a computer are two spaces. For the same reason the stand-in text has no letters. It
    /// has no full stops either, which would have dictation begin a sentence.
    public func text(in range: Range<Int>) -> String {
        var shown = (0..<standInCount).map { UInt16(UInt8(ascii: $0.isMultiple(of: 2) ? "," : " ")) } + typed.utf16 + marked.utf16
        if shown.last == 0x20 { shown[shown.count - 2] = 0x2c }
        return String(decoding: shown[clamped(range)], as: UTF16.self)
    }

    /// The keyboard selects what it is about to delete. The insertion point stays at the end: moving
    /// it would move nothing at the remote computer.
    public mutating func select(_ range: Range<Int>) {
        let range = clamped(range)
        selected = range.isEmpty ? nil : range
    }

    /// Nothing came of the selection. It cannot be seen, so nothing typed later may replace it.
    public mutating func deselect() {
        selected = nil
    }

    /// Text in place of the selection, or of what was being composed.
    public mutating func insert(_ text: String) -> Edit {
        let isLate = isRefillLate && text.count > 1
        isRefillLate = false
        if isLate { return Edit() }
        if !marked.isEmpty {
            marked = ""
            selected = nil
        }
        return replace(selection, with: text)
    }

    public mutating func deleteBackward() -> Edit {
        if !marked.isEmpty {
            marked.removeLast()
            return Edit()
        }
        let deleted = typed.isEmpty ? 1 : typed.endTakenByDelete.utf16.count
        return replace(selection.isEmpty ? count - deleted..<count : selection, with: "")
    }

    /// Puts `text` in place of `range`. Whatever follows the first character that changes is deleted
    /// and typed again.
    ///
    /// A range past the end is of text from before the document started over, corrected late. It is
    /// out of reach, and typing the correction would only repeat it.
    ///
    /// - Parameter mayBeRefilled: The keyboard may be about to insert the text again, as it does with
    ///   all it wrote when dictation ends. The deletion waits for that, or for ``takeEdit()``, so that
    ///   a Return in the text is not pressed twice.
    public mutating func replace(_ range: Range<Int>, with text: String, mayBeRefilled: Bool = false) -> Edit {
        guard range.upperBound <= count else {
            isRefillLate = mayBeRefilled
            return Edit()
        }
        marked = ""
        selected = nil
        let range = clamped(range)
        // A deletion that waited was not refilled if another follows it.
        var edit = text.isEmpty && isDeletionWaiting ? takeEdit() : Edit()
        // A keyboard that thinks again about the last word (Arabic and English) deletes it with the
        // space before it, and types both anew. Where that is the end of the stand-in text it is a
        // character of the remote text, which must not become a space.
        let deleted = text.isEmpty ? self.text(in: range) : ""
        let isRevision = range.upperBound == count && range.lowerBound >= standInCount - 1 && deleted.count > 1 && deleted.first == " "
        if isRevision, range.lowerBound < standInCount {
            standInCount -= 1
            typed = " " + typed
            sent = " " + sent
        }
        let start = typedIndex(range.lowerBound)
        let end = max(typedIndex(range.upperBound, roundingUp: true), start)
        typed.replaceSubrange(start..<end, with: text)
        // How much text the remote computer has there is not known: deleting stand-in text is one
        // Delete, however long, and text put in its place is only added.
        if text.isEmpty, range.lowerBound < standInCount, !range.isEmpty {
            defer { sent = typed }
            edit.deletions += sent.deletePresses(downTo: 0).presses + 1
            edit.insertion = typed
            return edit
        }
        if mayBeRefilled || isRevision { return edit }
        let latest = takeEdit()
        return Edit(deletions: edit.deletions + latest.deletions, insertion: latest.insertion)
    }

    var isDeletionWaiting: Bool { typed != sent }

    /// What makes the text at the remote computer the text typed here.
    mutating func takeEdit() -> Edit {
        let same = zip(sent.unicodeScalars, typed.unicodeScalars).prefix { $0 == $1 }.count
        let (presses, kept) = sent.deletePresses(downTo: same)
        let edit = Edit(deletions: presses, insertion: String(typed.unicodeScalars.dropFirst(kept)))
        if typed.count > Self.typedLimit {
            let latest = typed.suffix(Self.typedLimit)
            standInCount += typed.utf16.count - latest.utf16.count
            typed = String(latest)
        }
        sent = typed
        return edit
    }

    public mutating func setMarkedText(_ text: String) -> Edit {
        // Composing over a selection takes it away first.
        let edit = marked.isEmpty && !selection.isEmpty ? replace(selection, with: "") : Edit()
        marked = text
        return edit
    }

    /// What was being composed is settled, and sent.
    public mutating func unmarkText() -> Edit {
        marked.isEmpty ? Edit() : insert(marked)
    }

    private func clamped(_ range: Range<Int>) -> Range<Int> { range.clamped(to: 0..<count) }

    /// The place in the typed text of a position in the document, at the edge of what Delete takes.
    private func typedIndex(_ position: Int, roundingUp: Bool = false) -> String.Index {
        let offset = min(max(position - standInCount, 0), typed.utf16.count)
        let index = typed.utf16.index(typed.startIndex, offsetBy: offset)
        let character = typed.rangeTakenByDelete(containing: index)
        return character.lowerBound == index || !roundingUp ? character.lowerBound : character.upperBound
    }
}

extension String {
    /// What one press of Delete takes from the end, on a Mac: a character with all its accents, or
    /// an emoji whole, but only the last mark in a script that types its marks one by one.
    fileprivate var endTakenByDelete: String {
        guard let last else { return "" }
        return last.isTypedMarkByMark ? String(last.unicodeScalars.last!) : String(last)
    }

    /// The presses of Delete that leave at most `count` scalars, and how many are left then.
    fileprivate func deletePresses(downTo count: Int) -> (presses: Int, left: Int) {
        var text = self
        var presses = 0
        while text.unicodeScalars.count > count {
            text.unicodeScalars.removeLast(text.endTakenByDelete.unicodeScalars.count)
            presses += 1
        }
        return (presses, text.unicodeScalars.count)
    }

    /// The range that Delete takes at once and that `index` is anywhere inside; empty at the end.
    fileprivate func rangeTakenByDelete(containing index: Index) -> Range<Index> {
        guard index < endIndex else { return endIndex..<endIndex }
        let start = indices.last { $0 <= index } ?? startIndex
        guard self[start].isTypedMarkByMark else { return start..<self.index(after: start) }
        let scalar = unicodeScalars.indices.last { $0 <= index } ?? startIndex
        return scalar..<unicodeScalars.index(after: scalar)
    }
}

extension Character {
    /// Whether it belongs to a script whose vowel signs and other marks have keys of their own, as
    /// Hebrew, Arabic, Thai and the scripts of India do. A Mac's text views delete those one by one
    /// (`NSTextView`, macOS 27).
    fileprivate var isTypedMarkByMark: Bool {
        switch unicodeScalars.first!.value {
        case 0xA960...0xA97F: false // Hangul, between scripts that do
        case 0x0590...0x109F, 0x1700...0x1CFF, 0xA800...0xABFF, 0x10A00...0x11FFF: true
        default: false
        }
    }
}
