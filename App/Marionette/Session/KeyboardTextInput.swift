// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: GPL-3.0-or-later

import MarionetteKit
import UIKit

/// The remote display as the system keyboard sees it: a text view whose text is the session's
/// ``KeyboardDocument``. With `UIKeyInput` alone the keyboard deletes one character however long
/// Delete is held.
///
/// The text has no place on screen, so everything about where it is drawn is empty.
extension InputCaptureView: UITextInput {
    private var document: KeyboardDocument { session?.keyboardDocument ?? KeyboardDocument() }

    private func edit(_ change: (inout KeyboardDocument) -> KeyboardDocument.Edit) {
        session?.editWithKeyboard(change)
    }

    // MARK: Editing

    var hasText: Bool { true }

    func insertText(_ text: String) {
        guard !isRepeatOfHardwareKey(text) else { return }
        edit { $0.insert(text) }
    }

    func deleteBackward() {
        edit { $0.deleteBackward() }
    }

    func replace(_ range: UITextRange, withText text: String) {
        guard let range = range as? DocumentRange else { return }
        edit { $0.replace(range.bounds, with: text, mayBeRefilled: text.isEmpty) }
    }

    func text(in range: UITextRange) -> String? {
        (range as? DocumentRange).map { document.text(in: $0.bounds) }
    }

    var selectedTextRange: UITextRange? {
        get { DocumentRange(document.selection) }
        set {
            guard let range = newValue as? DocumentRange else { return }
            edit {
                $0.select(range.bounds)
                return KeyboardDocument.Edit()
            }
            // The keyboard deletes what it selected at once. A selection made by dragging on the
            // space bar shows nowhere, and the next key must not replace it.
            DispatchQueue.main.async { [weak self] in
                self?.edit {
                    $0.deselect()
                    return KeyboardDocument.Edit()
                }
            }
        }
    }

    var markedTextRange: UITextRange? { document.markedRange.map(DocumentRange.init) }

    var markedTextStyle: [NSAttributedString.Key: Any]? {
        get { nil }
        set {}
    }

    func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        edit { $0.setMarkedText(markedText ?? "") }
    }

    func unmarkText() {
        edit { $0.unmarkText() }
    }

    /// While dictation listens, the keyboard would type ten spaces to keep its place. They would go
    /// to the remote computer, so it is given a place that holds nothing.
    var insertDictationResultPlaceholder: Any { NSObject() }

    func frame(forDictationResultPlaceholder placeholder: Any) -> CGRect { caretRect(for: endOfDocument) }

    func removeDictationResultPlaceholder(_ placeholder: Any, willInsertResult: Bool) {}

    /// The session started the document over: a click or another key took the insertion point away.
    func documentWasReset() {
        // On a later turn: it can happen while the keyboard is in the middle of a call.
        DispatchQueue.main.async { [weak self] in
            guard let self, let inputDelegate else { return }
            inputDelegate.textWillChange(self)
            inputDelegate.selectionWillChange(self)
            inputDelegate.selectionDidChange(self)
            inputDelegate.textDidChange(self)
        }
    }

    // MARK: Positions

    var beginningOfDocument: UITextPosition { DocumentPosition(0) }
    var endOfDocument: UITextPosition { DocumentPosition(document.count) }

    func textRange(from: UITextPosition, to: UITextPosition) -> UITextRange? {
        guard let from = from as? DocumentPosition, let to = to as? DocumentPosition else { return nil }
        return DocumentRange(min(from.index, to.index)..<max(from.index, to.index))
    }

    func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
        guard let position = position as? DocumentPosition else { return nil }
        let index = position.index + offset
        return (0...document.count).contains(index) ? DocumentPosition(index) : nil
    }

    func position(from position: UITextPosition, in direction: UITextLayoutDirection, offset: Int) -> UITextPosition? {
        self.position(from: position, offset: direction == .left || direction == .up ? -offset : offset)
    }

    func compare(_ position: UITextPosition, to other: UITextPosition) -> ComparisonResult {
        let distance = offset(from: position, to: other)
        return distance > 0 ? .orderedAscending : distance < 0 ? .orderedDescending : .orderedSame
    }

    func offset(from: UITextPosition, to: UITextPosition) -> Int {
        guard let from = from as? DocumentPosition, let to = to as? DocumentPosition else { return 0 }
        return to.index - from.index
    }

    func position(within range: UITextRange, farthestIn direction: UITextLayoutDirection) -> UITextPosition? {
        direction == .left || direction == .up ? range.start : range.end
    }

    // MARK: Where the text would be

    func characterRange(byExtending position: UITextPosition, in direction: UITextLayoutDirection) -> UITextRange? { nil }
    func baseWritingDirection(for position: UITextPosition, in direction: UITextStorageDirection) -> NSWritingDirection { .natural }
    func setBaseWritingDirection(_ writingDirection: NSWritingDirection, for range: UITextRange) {}
    func firstRect(for range: UITextRange) -> CGRect { .zero }
    func caretRect(for position: UITextPosition) -> CGRect { .zero }
    func selectionRects(for range: UITextRange) -> [UITextSelectionRect] { [] }
    func closestPosition(to point: CGPoint) -> UITextPosition? { endOfDocument }
    func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? { range.end }
    func characterRange(at point: CGPoint) -> UITextRange? { nil }
}

/// iPadOS turns what an Apple Pencil draws over a text view into typing. Over the remote display the
/// Pencil is a pointer.
extension InputCaptureView: UIScribbleInteractionDelegate {
    func scribbleInteraction(_ interaction: UIScribbleInteraction, shouldBeginAt location: CGPoint) -> Bool { false }
}

private final class DocumentPosition: UITextPosition {
    let index: Int

    init(_ index: Int) {
        self.index = index
    }
}

private final class DocumentRange: UITextRange {
    let bounds: Range<Int>

    init(_ bounds: Range<Int>) {
        self.bounds = bounds
    }

    override var start: UITextPosition { DocumentPosition(bounds.lowerBound) }
    override var end: UITextPosition { DocumentPosition(bounds.upperBound) }
    override var isEmpty: Bool { bounds.isEmpty }
}
