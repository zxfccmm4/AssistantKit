//
//  IOSComposerTextView.swift
//  AssistantUI
//
//  Native UIKit multiline composer editor for iOS & iPadOS:
//  - Synchronizes SwiftUI focus state strictly with real UIKit first-responder
//    callbacks (`textViewDidBeginEditing` / `textViewDidEndEditing`) so the
//    software keyboard and focus UI never fall out of sync during iOS 26/27
//    `.tabViewBottomAccessory` and `.safeAreaInset` transitions.
//  - Triggers `becomeFirstResponder()` reliably inside `didMoveToWindow()` when
//    `autoFocusOnAppear` is requested, with generation-guarded retries while
//    UIKit finishes tab-bar / safe-area transitions.
//  - Owns its own inner edge insets so the entire upper composer area is a
//    direct UIKit touch target with native cursor, selection, and paste menus.
//  - Auto-sizes smoothly from 1 line up to `maxLines` via `sizeThatFits`,
//    supports hardware `⌘ + Return` submit, and routes pasted images / oversized
//    text into composer attachments.
//

#if os(iOS)
import AssistantKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
internal final class IOSComposerEditorController {
    private weak var textView: IOSComposerUITextView?
    private weak var coordinator: IOSComposerTextView.Coordinator?

    func attach(textView: IOSComposerUITextView, coordinator: IOSComposerTextView.Coordinator) {
        self.textView = textView
        self.coordinator = coordinator
    }

    var hasLiveNonWhitespaceText: Bool {
        guard let text = textView?.text else { return false }
        return !text.allSatisfy(\.isWhitespace)
    }

    func focus() {
        textView?.requestFocusWhenReady()
    }

    func dismissKeyboard() {
        textView?.cancelPendingFocusAndResign()
    }

    func flushPendingSync() {
        coordinator?.flushPendingSync()
    }

    func commitAndReadText() -> String? {
        guard let textView else { return nil }
        if textView.markedTextRange != nil {
            textView.unmarkText()
        }
        let current = textView.text ?? ""
        coordinator?.markTextSynchronized(current)
        return current
    }

    func clearText() {
        guard let textView else { return }
        coordinator?.cancelPendingSync()
        if textView.markedTextRange != nil {
            textView.unmarkText()
        }
        textView.text = ""
        textView.markTextChanged()
        textView.updatePlaceholderVisibility()
        textView.invalidateHeightIfNeeded(maxLines: coordinator?.parent.maxLines ?? 7, notifyHeightChange: true, animated: true)
        coordinator?.markTextCleared()
    }
}

internal final class IOSComposerUITextView: UITextView {
    private struct HeightCacheKey: Equatable {
        let revision: UInt64
        let widthHalfPoints: Int
        let font: UIFont?
        let topInsetHalfPoints: Int
        let leftInsetHalfPoints: Int
        let bottomInsetHalfPoints: Int
        let rightInsetHalfPoints: Int
        let maxLines: Int
    }

    let placeholderLabel = UILabel()
    var pendingAutoFocus = false
    var pasteLargeTextAsAttachment = true
    var largeTextPasteThreshold = 2000
    var onPasteImageData: ((Data) -> Void)?
    var onPasteLargeText: ((String) -> Void)?
    var onCommandReturn: (() -> Void)?
    var onHeightChanged: ((CGFloat, Bool) -> Void)?

    private var focusAttemptGeneration = 0
    private var textRevision: UInt64 = 0
    private var heightCacheKey: HeightCacheKey?
    var lastMeasuredHeight: CGFloat = 0
    private var lastNotifiedHeight: CGFloat?
    private var placeholderLeadingConstraint: NSLayoutConstraint?
    private var placeholderTrailingConstraint: NSLayoutConstraint?
    private var placeholderTopConstraint: NSLayoutConstraint?

    private static let cachedKeyCommands: [UIKeyCommand] = {
        let submit = UIKeyCommand(
            input: "\r",
            modifierFlags: .command,
            action: #selector(handleCommandReturn)
        )
        submit.wantsPriorityOverSystemBehavior = true
        return [submit]
    }()

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        configure()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func configure() {
        backgroundColor = .clear
        isOpaque = false
        isEditable = true
        isSelectable = true
        isUserInteractionEnabled = true
        textContainerInset = UIEdgeInsets(top: 12, left: 14, bottom: 4, right: 14)
        textContainer.lineFragmentPadding = 0
        isScrollEnabled = true
        alwaysBounceVertical = false
        showsHorizontalScrollIndicator = false
        adjustsFontForContentSizeCategory = true
        keyboardDismissMode = .interactive

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTextStorageDidProcessEditing(_:)),
            name: NSTextStorage.didProcessEditingNotification,
            object: textStorage
        )

        // Higher-contrast placeholder so it stays legible over translucent
        // iOS 26 Liquid Glass sheets and composers.
        placeholderLabel.textColor = UIColor.label.withAlphaComponent(0.62)
        placeholderLabel.numberOfLines = 1
        placeholderLabel.lineBreakMode = .byTruncatingTail
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        placeholderLabel.isUserInteractionEnabled = false
        addSubview(placeholderLabel)

        let leading = placeholderLabel.leadingAnchor.constraint(
            equalTo: frameLayoutGuide.leadingAnchor,
            constant: textContainerInset.left
        )
        let trailing = placeholderLabel.trailingAnchor.constraint(
            lessThanOrEqualTo: frameLayoutGuide.trailingAnchor,
            constant: -textContainerInset.right
        )
        let top = placeholderLabel.topAnchor.constraint(
            equalTo: frameLayoutGuide.topAnchor,
            constant: textContainerInset.top
        )
        placeholderLeadingConstraint = leading
        placeholderTrailingConstraint = trailing
        placeholderTopConstraint = top
        NSLayoutConstraint.activate([leading, trailing, top])
    }

    @objc private func handleTextStorageDidProcessEditing(_ notification: Notification) {
        guard let storage = notification.object as? NSTextStorage,
              storage.editedMask.contains(.editedCharacters)
        else { return }
        markTextChanged()
    }

    func markTextChanged() {
        textRevision &+= 1
        heightCacheKey = nil
    }

    func resetLastNotifiedHeight() {
        lastNotifiedHeight = nil
    }

    func applyContentInsets(_ insets: UIEdgeInsets) {
        guard textContainerInset != insets else { return }
        textContainerInset = insets
        placeholderLeadingConstraint?.constant = insets.left
        placeholderTrailingConstraint?.constant = -insets.right
        placeholderTopConstraint?.constant = insets.top
        heightCacheKey = nil
        lastMeasuredHeight = 0
        invalidateIntrinsicContentSize()
    }

    func updatePlaceholderVisibility() {
        let shouldHide = !(text ?? "").isEmpty || markedTextRange != nil
        if placeholderLabel.isHidden != shouldHide {
            placeholderLabel.isHidden = shouldHide
        }
    }

    func measuredHeight(forWidth width: CGFloat, maxLines: Int) -> CGFloat {
        let safeWidth = max(120, width)
        let safeMaxLines = max(1, maxLines)
        let insets = textContainerInset
        let key = HeightCacheKey(
            revision: textRevision,
            widthHalfPoints: Int((safeWidth * 2).rounded()),
            font: font,
            topInsetHalfPoints: Int((insets.top * 2).rounded()),
            leftInsetHalfPoints: Int((insets.left * 2).rounded()),
            bottomInsetHalfPoints: Int((insets.bottom * 2).rounded()),
            rightInsetHalfPoints: Int((insets.right * 2).rounded()),
            maxLines: safeMaxLines
        )
        if heightCacheKey == key {
            return lastMeasuredHeight
        }
        let lineHeight = font?.lineHeight ?? 20
        let minHeight = ceil(lineHeight + insets.top + insets.bottom)
        let maxHeight = ceil(lineHeight * CGFloat(safeMaxLines) + insets.top + insets.bottom)
        let fitting = sizeThatFits(CGSize(width: safeWidth, height: .greatestFiniteMagnitude)).height
        let clamped = min(maxHeight, max(minHeight, ceil(fitting)))
        heightCacheKey = key
        lastMeasuredHeight = clamped
        return clamped
    }

    func invalidateHeightIfNeeded(
        maxLines: Int,
        notifyHeightChange: Bool = false,
        animated: Bool = false
    ) {
        guard bounds.width > 1 else {
            invalidateIntrinsicContentSize()
            return
        }
        let previous = lastMeasuredHeight
        let next = measuredHeight(forWidth: bounds.width, maxLines: maxLines)
        if abs(next - previous) > 0.5 {
            invalidateIntrinsicContentSize()
        }
        if notifyHeightChange {
            if let last = lastNotifiedHeight {
                if abs(next - last) > 0.5 {
                    lastNotifiedHeight = next
                    onHeightChanged?(next, animated)
                }
            } else {
                lastNotifiedHeight = next
                onHeightChanged?(next, false)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let needsIndicator = contentSize.height > bounds.height + 1
        if showsVerticalScrollIndicator != needsIndicator {
            showsVerticalScrollIndicator = needsIndicator
        }
    }

    func requestFocusWhenReady() {
        focusAttemptGeneration &+= 1
        let generation = focusAttemptGeneration
        if window == nil {
            pendingAutoFocus = true
            return
        }
        pendingAutoFocus = false
        DispatchQueue.main.async { [weak self] in
            self?.attemptBecomeFirstResponder(generation: generation, retryCount: 4)
        }
    }

    func cancelPendingFocusAndResign() {
        focusAttemptGeneration &+= 1
        pendingAutoFocus = false
        if isFirstResponder {
            resignFirstResponder()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, pendingAutoFocus else { return }
        pendingAutoFocus = false
        focusAttemptGeneration &+= 1
        let generation = focusAttemptGeneration
        DispatchQueue.main.async { [weak self] in
            self?.attemptBecomeFirstResponder(generation: generation, retryCount: 4)
        }
    }

    private func attemptBecomeFirstResponder(generation: Int, retryCount: Int) {
        guard generation == focusAttemptGeneration, window != nil, !isFirstResponder else { return }
        if becomeFirstResponder() {
            return
        }
        guard retryCount > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) { [weak self] in
            self?.attemptBecomeFirstResponder(generation: generation, retryCount: retryCount - 1)
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        Self.cachedKeyCommands
    }

    @objc private func handleCommandReturn() {
        onCommandReturn?()
    }

    override func paste(_ sender: Any?) {
        let pb = UIPasteboard.general
        if !pb.hasStrings, pb.hasImages {
            let preferredTypes = [
                UTType.png.identifier,
                UTType.jpeg.identifier,
                UTType.heic.identifier,
                UTType.webP.identifier,
                UTType.gif.identifier,
                UTType.image.identifier,
            ]
            for typeID in preferredTypes {
                if let raw = pb.data(forPasteboardType: typeID), !raw.isEmpty {
                    onPasteImageData?(raw)
                    return
                }
            }
            if let image = pb.image, let cgImage = image.cgImage {
                Task { @MainActor [weak self] in
                    let data = await Task.detached(priority: .userInitiated) {
                        AssistantImageProcessor.process(cgImage: cgImage)?.data
                    }.value
                    guard let data else { return }
                    self?.onPasteImageData?(data)
                }
                return
            }
        }
        if pasteLargeTextAsAttachment,
           let pasted = pb.string,
           pasted.count >= largeTextPasteThreshold
        {
            onPasteLargeText?(pasted)
            return
        }
        super.paste(sender)
    }
}

internal struct IOSComposerTextView: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let compact: Bool
    let hasAttachments: Bool
    let maxLines: Int
    let accentColor: Color
    let conversationID: UUID
    let focusRequestToken: Int
    let autoFocusOnAppear: Bool
    let pasteLargeTextAsAttachment: Bool
    let largeTextPasteThreshold: Int
    let controller: IOSComposerEditorController
    let onFocusChanged: (Bool) -> Void
    var onHasLiveTextChanged: ((Bool) -> Void)?
    var onHeightChanged: ((CGFloat, Bool) -> Void)?
    var onFlushDraftForConversation: ((UUID, String) -> Void)?
    let onPasteImageData: (Data) -> Void
    let onPasteLargeText: (String) -> Void
    let onSubmit: () -> Void

    private var desiredInsets: UIEdgeInsets {
        let horizontal: CGFloat = compact ? 11 : 14
        let top: CGFloat = hasAttachments ? (compact ? 4 : 6) : (compact ? 10 : 12)
        return UIEdgeInsets(top: top, left: horizontal, bottom: 4, right: horizontal)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> IOSComposerUITextView {
        let tv = IOSComposerUITextView()
        let font = UIFont.preferredFont(forTextStyle: compact ? .subheadline : .body)
        tv.font = font
        tv.textColor = .label
        tv.tintColor = UIColor(accentColor)
        tv.placeholderLabel.font = font
        tv.placeholderLabel.text = placeholder
        tv.applyContentInsets(desiredInsets)
        tv.text = text
        tv.markTextChanged()
        tv.updatePlaceholderVisibility()
        tv.delegate = context.coordinator
        tv.pasteLargeTextAsAttachment = pasteLargeTextAsAttachment
        tv.largeTextPasteThreshold = largeTextPasteThreshold
        tv.onPasteImageData = onPasteImageData
        tv.onPasteLargeText = onPasteLargeText
        tv.onCommandReturn = onSubmit
        tv.onHeightChanged = { [weak coordinator = context.coordinator] height, animated in
            coordinator?.handleHeightChanged(height, animated: animated)
        }
        tv.pendingAutoFocus = autoFocusOnAppear

        context.coordinator.textView = tv
        controller.attach(textView: tv, coordinator: context.coordinator)
        context.coordinator.lastFocusRequestToken = focusRequestToken
        context.coordinator.lastConversationID = conversationID
        context.coordinator.lastSyncedText = text
        context.coordinator.lastHasLiveText = !text.allSatisfy(\.isWhitespace)
        context.coordinator.lastCompact = compact
        context.coordinator.lastAccentColor = accentColor

        DispatchQueue.main.async { [weak tv, maxLines] in
            tv?.invalidateHeightIfNeeded(maxLines: maxLines, notifyHeightChange: true, animated: false)
        }
        return tv
    }

    static func dismantleUIView(_ uiView: IOSComposerUITextView, coordinator: Coordinator) {
        if coordinator.hasPendingSync, let oldID = coordinator.lastConversationID {
            let liveText = uiView.text ?? ""
            coordinator.cancelPendingSync()
            if let flush = coordinator.parent.onFlushDraftForConversation {
                DispatchQueue.main.async {
                    flush(oldID, liveText)
                }
            }
        } else {
            coordinator.cancelPendingSync()
        }
    }

    func updateUIView(_ uiView: IOSComposerUITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.textView = uiView
        controller.attach(textView: uiView, coordinator: coordinator)
        var shouldPrimeHeight = false
        var shouldAnimateHeight = false

        if coordinator.lastCompact != compact {
            coordinator.lastCompact = compact
            let font = UIFont.preferredFont(forTextStyle: compact ? .subheadline : .body)
            if uiView.font != font {
                uiView.font = font
                uiView.placeholderLabel.font = font
                uiView.markTextChanged()
                uiView.invalidateIntrinsicContentSize()
                shouldPrimeHeight = true
            }
        }
        if uiView.placeholderLabel.text != placeholder {
            uiView.placeholderLabel.text = placeholder
        }
        let prevInsets = uiView.textContainerInset
        uiView.applyContentInsets(desiredInsets)
        if prevInsets != desiredInsets {
            shouldPrimeHeight = true
        }
        if coordinator.lastAccentColor != accentColor {
            coordinator.lastAccentColor = accentColor
            uiView.tintColor = UIColor(accentColor)
        }
        uiView.pasteLargeTextAsAttachment = pasteLargeTextAsAttachment
        uiView.largeTextPasteThreshold = largeTextPasteThreshold
        uiView.onPasteImageData = onPasteImageData
        uiView.onPasteLargeText = onPasteLargeText
        uiView.onCommandReturn = onSubmit
        uiView.onHeightChanged = { [weak coordinator] height, animated in
            coordinator?.handleHeightChanged(height, animated: animated)
        }

        let previousConversationID = coordinator.lastConversationID
        let conversationChanged = previousConversationID != conversationID
        if conversationChanged {
            if coordinator.hasPendingSync, let oldID = previousConversationID {
                let pendingText = uiView.text ?? ""
                coordinator.cancelPendingSync()
                if let flush = onFlushDraftForConversation {
                    DispatchQueue.main.async {
                        flush(oldID, pendingText)
                    }
                }
            }
            coordinator.lastConversationID = conversationID
            uiView.resetLastNotifiedHeight()
            shouldPrimeHeight = true
        }

        // Never overwrite active IME marked text during unrelated SwiftUI updates.
        let needsTextSync: Bool
        if conversationChanged {
            needsTextSync = uiView.markedTextRange != nil || (uiView.text ?? "") != text
        } else if text == coordinator.lastSyncedText {
            needsTextSync = false
        } else {
            needsTextSync = uiView.markedTextRange == nil && (uiView.text ?? "") != text
        }

        if needsTextSync {
            coordinator.cancelPendingSync()
            if uiView.markedTextRange != nil {
                uiView.unmarkText()
            }
            uiView.text = text
            uiView.markTextChanged()
            uiView.updatePlaceholderVisibility()
            uiView.invalidateIntrinsicContentSize()
            coordinator.lastHasLiveText = !text.allSatisfy(\.isWhitespace)
            shouldPrimeHeight = true
            shouldAnimateHeight = !conversationChanged
        }
        if conversationChanged || text != coordinator.lastSyncedText {
            coordinator.lastSyncedText = text
        }

        if shouldPrimeHeight {
            let animate = shouldAnimateHeight
            DispatchQueue.main.async { [weak uiView, maxLines] in
                uiView?.invalidateHeightIfNeeded(maxLines: maxLines, notifyHeightChange: true, animated: animate)
            }
        }

        if coordinator.lastFocusRequestToken != focusRequestToken {
            coordinator.lastFocusRequestToken = focusRequestToken
            uiView.requestFocusWhenReady()
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: IOSComposerUITextView,
        context _: Context
    ) -> CGSize? {
        let width = max(120, proposal.width ?? uiView.bounds.width)
        let clamped = uiView.measuredHeight(forWidth: width, maxLines: maxLines)
        return CGSize(width: width, height: clamped)
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        static let syncDebounceNanoseconds: UInt64 = 220_000_000

        var parent: IOSComposerTextView
        weak var textView: IOSComposerUITextView?
        var lastFocusRequestToken = 0
        var lastConversationID: UUID?
        var lastSyncedText = ""
        var lastHasLiveText = false
        var lastCompact: Bool?
        var lastAccentColor: Color?
        private(set) var hasPendingSync = false
        private var pendingSyncTask: Task<Void, Never>?

        init(parent: IOSComposerTextView) {
            self.parent = parent
        }

        func cancelPendingSync() {
            pendingSyncTask?.cancel()
            pendingSyncTask = nil
            hasPendingSync = false
        }

        func markTextSynchronized(_ text: String) {
            cancelPendingSync()
            lastSyncedText = text
            lastHasLiveText = !text.allSatisfy(\.isWhitespace)
        }

        func markTextCleared() {
            cancelPendingSync()
            lastSyncedText = ""
            lastHasLiveText = false
        }

        func flushPendingSync() {
            guard hasPendingSync, let textView else {
                cancelPendingSync()
                return
            }
            cancelPendingSync()
            let current = textView.text ?? ""
            lastSyncedText = current
            if let flush = parent.onFlushDraftForConversation, let cid = lastConversationID {
                flush(cid, current)
            }
            if parent.text != current {
                parent.text = current
            }
        }

        private func scheduleCoalescedSync() {
            hasPendingSync = true
            pendingSyncTask?.cancel()
            let delay = Self.syncDebounceNanoseconds
            pendingSyncTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled, let self else { return }
                self.flushPendingSync()
            }
        }

        func handleHeightChanged(_ height: CGFloat, animated: Bool) {
            parent.onHeightChanged?(height, animated)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            (textView as? IOSComposerUITextView)?.updatePlaceholderVisibility()
            let callback = parent.onFocusChanged
            DispatchQueue.main.async {
                callback(true)
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            (textView as? IOSComposerUITextView)?.updatePlaceholderVisibility()
            flushPendingSync()
            let callback = parent.onFocusChanged
            DispatchQueue.main.async {
                callback(false)
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            let composer = textView as? IOSComposerUITextView
            composer?.updatePlaceholderVisibility()
            let current = textView.text ?? ""
            let hasLive = !current.allSatisfy(\.isWhitespace)
            if hasLive != lastHasLiveText {
                lastHasLiveText = hasLive
                parent.onHasLiveTextChanged?(hasLive)
            }
            composer?.invalidateHeightIfNeeded(
                maxLines: parent.maxLines,
                notifyHeightChange: true,
                animated: true
            )
            scheduleCoalescedSync()
        }
    }
}
#endif
