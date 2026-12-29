import SwiftUI
import AppKit
import ShuzhiCore

// MARK: - True Typora-style Single-Column Live WYSIWYG Markdown Editor

struct MarkdownNoteEditor: View {
    @Binding var text: String
    var isDisabled: Bool = false

    @AppStorage("shuzhi.markdown.liveMode") private var isLiveMode = true
    @State private var insertionRequest: MarkdownInsertionRequest?

    private var isSourceMode: Bool {
        get { !isLiveMode }
        nonmutating set { isLiveMode = !newValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isDisabled {
                formatToolbar
            }

            TyporaLiveTextViewRepresentable(
                text: $text,
                isSourceMode: isSourceMode,
                isEditable: !isDisabled,
                insertionRequest: $insertionRequest
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Toolbar with clear 2-segment mode indicator (即时预览 | 源码)

    private var formatToolbar: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    Menu {
                        Button("一级标题  #") { requestInsert(.linePrefix("# ")) }
                        Button("二级标题  ##") { requestInsert(.linePrefix("## ")) }
                        Button("三级标题  ###") { requestInsert(.linePrefix("### ")) }
                    } label: {
                        HStack(spacing: 2) {
                            Text("H")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 7.5, weight: .bold))
                        }
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(.horizontal, 6)
                        .frame(height: 24)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("标题")

                    toolbarIconButton("bold", help: "加粗 (**文字**)") {
                        requestInsert(.wrap(prefix: "**", suffix: "**", placeholder: "加粗文字"))
                    }
                    toolbarIconButton("italic", help: "斜体 (*文字*)") {
                        requestInsert(.wrap(prefix: "*", suffix: "*", placeholder: "斜体文字"))
                    }
                    toolbarIconButton("strikethrough", help: "删除线 (~~文字~~)") {
                        requestInsert(.wrap(prefix: "~~", suffix: "~~", placeholder: "删除文字"))
                    }
                    toolbarIconButton("highlighter", help: "高亮 (==文字==)") {
                        requestInsert(.wrap(prefix: "==", suffix: "==", placeholder: "高亮文字"))
                    }
                    toolbarIconButton("chevron.left.forwardslash.chevron.right", help: "行内代码 (`code`)") {
                        requestInsert(.wrap(prefix: "`", suffix: "`", placeholder: "code"))
                    }

                    toolbarDivider

                    toolbarIconButton("list.bullet", help: "无序列表 (- )") {
                        requestInsert(.linePrefix("- "))
                    }
                    toolbarIconButton("list.number", help: "有序列表 (1. )") {
                        requestInsert(.linePrefix("1. "))
                    }
                    toolbarIconButton("checkmark.square", help: "待办任务 (- [ ] )") {
                        requestInsert(.linePrefix("- [ ] "))
                    }

                    toolbarDivider

                    toolbarIconButton("text.quote", help: "引用 (> )") {
                        requestInsert(.linePrefix("> "))
                    }
                    toolbarIconButton("curlybraces", help: "代码块 (```)") {
                        requestInsert(.block("```swift\n\n```", cursorOffsetFromEnd: 4))
                    }
                    toolbarIconButton("minus", help: "分割线 (---)") {
                        requestInsert(.block("---\n", cursorOffsetFromEnd: 0))
                    }
                    toolbarIconButton("link", help: "链接 ([文字](url))") {
                        requestInsert(.wrap(prefix: "[", suffix: "](https://)", placeholder: "链接文字"))
                    }
                }
            }

            Spacer(minLength: 4)

            // Explicit 2-segment mode pill so user always knows which mode is active
            HStack(spacing: 2) {
                modeSegmentButton(title: "即时预览", active: !isSourceMode) {
                    isSourceMode = false
                }
                modeSegmentButton(title: "源码", active: isSourceMode) {
                    isSourceMode = true
                }
            }
            .padding(2)
            .background(Capsule().fill(Palette.card))
            .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
            .background(
                // Hidden shortcut trigger for ⌘/
                Button("") {
                    isSourceMode.toggle()
                }
                .keyboardShortcut("/", modifiers: [.command])
                .opacity(0)
                .frame(width: 0, height: 0)
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Palette.cardSoft.opacity(0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Palette.line.opacity(0.7), lineWidth: 1)
        )
    }

    private func modeSegmentButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.app(11, active ? .bold : .medium))
                .foregroundStyle(active ? Palette.accentStrong : Palette.inkSecondary)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(
                    Capsule().fill(active ? Palette.accentSoft : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Palette.line)
            .frame(width: 1, height: 14)
            .padding(.horizontal, 2)
    }

    private func toolbarIconButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.inkSecondary)
                .frame(width: 25, height: 24)
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func requestInsert(_ kind: MarkdownInsertionRequest.Kind) {
        insertionRequest = MarkdownInsertionRequest(id: UUID(), kind: kind)
    }
}

// MARK: - Insertion command bridge

struct MarkdownInsertionRequest: Equatable {
    enum Kind: Equatable {
        case wrap(prefix: String, suffix: String, placeholder: String)
        case linePrefix(String)
        case block(String, cursorOffsetFromEnd: Int)
    }

    let id: UUID
    let kind: Kind
}

// MARK: - Native NSScrollView + Typora-style Live-Styled NSTextView

private struct TyporaLiveTextViewRepresentable: NSViewRepresentable {
    @Binding var text: String
    var isSourceMode: Bool
    var isEditable: Bool
    @Binding var insertionRequest: MarkdownInsertionRequest?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        let textView = TyporaNSTextView()
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 4
        textView.textContainerInset = NSSize(width: 14, height: 10)

        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.insertionPointColor = NSColor(hex: 0x2F6B4B)

        textView.delegate = context.coordinator
        textView.isSourceMode = isSourceMode
        textView.isEditable = isEditable
        textView.string = text
        textView.onCheckboxToggled = { [weak coordinator = context.coordinator] updated in
            coordinator?.propagateTextChange(updated)
        }
        textView.restyler.restyle(textView: textView)

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? TyporaNSTextView else { return }

        var needsRestyle = false
        if textView.isEditable != isEditable {
            textView.isEditable = isEditable
        }
        if textView.isSourceMode != isSourceMode {
            textView.isSourceMode = isSourceMode
            needsRestyle = true
        }

        if !textView.hasMarkedText() && textView.string != text {
            let previousRanges = textView.selectedRanges
            textView.string = text
            let maxLen = (text as NSString).length
            if let first = previousRanges.first?.rangeValue {
                let loc = min(first.location, maxLen)
                let len = min(first.length, maxLen - loc)
                textView.setSelectedRange(NSRange(location: loc, length: len))
            }
            needsRestyle = true
        }

        if let req = insertionRequest, context.coordinator.lastHandledInsertionID != req.id {
            context.coordinator.lastHandledInsertionID = req.id
            textView.applyInsertion(req.kind)
            let updated = textView.string
            DispatchQueue.main.async {
                if self.text != updated {
                    self.text = updated
                }
                self.insertionRequest = nil
            }
            needsRestyle = true
        }

        if needsRestyle && !textView.hasMarkedText() {
            textView.restyler.restyle(textView: textView)
            textView.needsDisplay = true
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TyporaLiveTextViewRepresentable
        var lastHandledInsertionID: UUID?
        private var lastActiveLineRange = NSRange(location: NSNotFound, length: 0)

        init(_ parent: TyporaLiveTextViewRepresentable) {
            self.parent = parent
        }

        func propagateTextChange(_ updated: String) {
            if parent.text != updated {
                parent.text = updated
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? TyporaNSTextView else { return }
            guard !tv.hasMarkedText() else { return }
            if parent.text != tv.string {
                parent.text = tv.string
            }
            tv.restyler.restyle(textView: tv)
            tv.needsDisplay = true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? TyporaNSTextView else { return }
            guard !tv.hasMarkedText(), !tv.restyler.isApplying else { return }
            let ns = tv.string as NSString
            let sel = tv.selectedRange()
            let safeLoc = min(sel.location, ns.length)
            let lineRange = ns.lineRange(for: NSRange(location: safeLoc, length: 0))
            // Re-evaluate inline/line folding smoothly whenever cursor moves!
            tv.restyler.restyle(textView: tv)
            if lineRange != lastActiveLineRange {
                lastActiveLineRange = lineRange
                tv.needsDisplay = true
            }
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard let tv = textView as? TyporaNSTextView else { return false }
            if commandSelector == #selector(NSResponder.insertNewline(_:)),
               !tv.isSourceMode,
               tv.handleSmartReturn() {
                if parent.text != tv.string {
                    parent.text = tv.string
                }
                tv.restyler.restyle(textView: tv)
                tv.needsDisplay = true
                return true
            }
            return false
        }
    }
}

// MARK: - Custom NSTextView drawing live blocks, checkboxes, bullets, quotes & code cards

private final class TyporaNSTextView: NSTextView {
    var isSourceMode: Bool = false
    let restyler = LiveMarkdownRestyler()
    var onCheckboxToggled: ((String) -> Void)?

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if !hasMarkedText() {
            restyler.restyle(textView: self)
            needsDisplay = true
        }
    }

    // Draw background cards for code blocks & blockquotes BEFORE glyphs render
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)

        let ns = string as NSString
        if ns.length == 0 { return }
        guard !isSourceMode,
              let lm = layoutManager,
              let tc = textContainer else { return }

        let origin = textContainerOrigin
        let fullWidth = max(40, bounds.width - textContainerInset.width * 2)

        // 1. Code block rounded cards + language badge
        for codeSpan in restyler.codeBlockRanges {
            guard let box = boundingRect(forCharacterRange: codeSpan.range, layoutManager: lm, textContainer: tc, origin: origin, fullWidth: fullWidth) else {
                continue
            }
            let cardRect = box.insetBy(dx: -4, dy: -3)
            let fill = isDark ? NSColor(hex: 0x242C26) : NSColor(hex: 0xF1F2E8)
            let stroke = isDark ? NSColor(hex: 0x35423A) : NSColor(hex: 0xDEDFD3)
            let path = NSBezierPath(roundedRect: cardRect, xRadius: 10, yRadius: 10)
            fill.setFill()
            path.fill()
            stroke.setStroke()
            path.lineWidth = 1
            path.stroke()

            if !codeSpan.language.isEmpty {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: 9.5, weight: .bold),
                    .foregroundColor: isDark ? NSColor(hex: 0x7E8F82) : NSColor(hex: 0x8A968D)
                ]
                let label = codeSpan.language.uppercased() as NSString
                let size = label.size(withAttributes: attrs)
                label.draw(
                    at: NSPoint(x: cardRect.maxX - size.width - 10, y: cardRect.minY + 6),
                    withAttributes: attrs
                )
            }
        }

        // 2. Blockquote soft card + forest-green left vertical bar
        for quoteRange in restyler.blockquoteRanges {
            guard let box = boundingRect(forCharacterRange: quoteRange, layoutManager: lm, textContainer: tc, origin: origin, fullWidth: fullWidth) else {
                continue
            }
            let cardRect = box.insetBy(dx: -2, dy: -3)
            let fill = isDark ? NSColor(hex: 0x1C2B22, alpha: 0.85) : NSColor(hex: 0xEDF3EA, alpha: 0.9)
            let barColor = isDark ? NSColor(hex: 0x7CC49A) : NSColor(hex: 0x2F6B4B)

            let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: 9, yRadius: 9)
            fill.setFill()
            bgPath.fill()

            let barRect = NSRect(x: cardRect.minX + 3, y: cardRect.minY + 4, width: 3.5, height: max(8, cardRect.height - 8))
            let barPath = NSBezierPath(roundedRect: barRect, xRadius: 1.75, yRadius: 1.75)
            barColor.setFill()
            barPath.fill()
        }
    }

    // Draw interactive checkboxes, bullets, heading underlines, horizontal rules & empty placeholder
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let ns = string as NSString
        let origin = textContainerOrigin

        if ns.length == 0 {
            let placeholder = "直接在此输入内容，支持 Markdown 实时渲染（如 # 标题、**加粗**、- [ ] 待办、> 引用、```代码）…" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: LiveMarkdownRestyler.roundedFont(size: 14, weight: .regular),
                .foregroundColor: NSColor.placeholderTextColor
            ]
            placeholder.draw(
                in: NSRect(
                    x: origin.x + 4,
                    y: origin.y + 2,
                    width: max(120, bounds.width - origin.x * 2 - 12),
                    height: 80
                ),
                withAttributes: attrs
            )
            return
        }

        guard !isSourceMode,
              let lm = layoutManager,
              let tc = textContainer else { return }

        let fullWidth = max(40, bounds.width - textContainerInset.width * 2)
        let accent = isDark ? NSColor(hex: 0x7CC49A) : NSColor(hex: 0x2F6B4B)
        let lineCol = isDark ? NSColor(hex: 0x2E3832) : NSColor(hex: 0xE3E3D7)

        // 1. Heading subtle bottom underline (H1 / H2)
        for hRange in restyler.underlinedHeadingRanges {
            if let box = boundingRect(forCharacterRange: hRange, layoutManager: lm, textContainer: tc, origin: origin, fullWidth: fullWidth) {
                lineCol.setFill()
                NSRect(x: origin.x + 2, y: box.maxY - 2, width: fullWidth - 4, height: 1).fill()
            }
        }

        // 2. Thematic break (---) when cursor is off that line
        for hrRange in restyler.hiddenRuleRanges {
            if let box = boundingRect(forCharacterRange: hrRange, layoutManager: lm, textContainer: tc, origin: origin, fullWidth: fullWidth) {
                lineCol.setFill()
                NSRect(x: origin.x + 4, y: box.midY, width: fullWidth - 8, height: 1.2).fill()
            }
        }

        // 3. Rendered bullet dots
        for bullet in restyler.renderedBullets {
            if let rect = glyphRect(at: bullet.markerLocation, layoutManager: lm, textContainer: tc, origin: origin) {
                let dotSize: CGFloat = 5.5
                let dotRect = NSRect(
                    x: rect.minX + 3,
                    y: rect.midY - dotSize / 2 + 0.5,
                    width: dotSize,
                    height: dotSize
                )
                accent.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            }
        }

        // 4. Rendered interactive task checkboxes (- [ ] / - [x])
        for task in restyler.renderedTasks {
            if let rect = glyphRect(at: task.markerLocation, layoutManager: lm, textContainer: tc, origin: origin) {
                let boxSize: CGFloat = 15
                let boxRect = NSRect(
                    x: rect.minX + 1,
                    y: rect.midY - boxSize / 2 + 0.5,
                    width: boxSize,
                    height: boxSize
                )
                let rounded = NSBezierPath(roundedRect: boxRect, xRadius: 4, yRadius: 4)
                if task.isChecked {
                    accent.setFill()
                    rounded.fill()

                    let check = NSBezierPath()
                    check.move(to: NSPoint(x: boxRect.minX + 3.6, y: boxRect.midY + 0.2))
                    check.line(to: NSPoint(x: boxRect.minX + 6.4, y: boxRect.maxY - 4.0))
                    check.line(to: NSPoint(x: boxRect.maxX - 3.3, y: boxRect.minY + 4.2))
                    check.lineWidth = 1.8
                    check.lineCapStyle = .round
                    check.lineJoinStyle = .round
                    NSColor.white.setStroke()
                    check.stroke()
                } else {
                    let border = isDark ? NSColor(hex: 0x4E5E53) : NSColor(hex: 0xC4C8B8)
                    border.setStroke()
                    rounded.lineWidth = 1.5
                    rounded.stroke()
                }
            }
        }
    }

    // Intercept clicks on rendered task checkboxes right in live preview!
    override func mouseDown(with event: NSEvent) {
        if isEditable, !isSourceMode,
           let lm = layoutManager,
           let tc = textContainer {
            let point = convert(event.locationInWindow, from: nil)
            let origin = textContainerOrigin

            for task in restyler.renderedTasks {
                if let rect = glyphRect(at: task.markerLocation, layoutManager: lm, textContainer: tc, origin: origin) {
                    let hitRect = NSRect(x: rect.minX - 4, y: rect.midY - 12, width: 26, height: 24)
                    if hitRect.contains(point) {
                        let replacement = task.isChecked ? "[ ]" : "[x]"
                        if shouldChangeText(in: task.bracketRange, replacementString: replacement) {
                            replaceCharacters(in: task.bracketRange, with: replacement)
                            didChangeText()
                            onCheckboxToggled?(string)
                        }
                        return
                    }
                }
            }
        }
        super.mouseDown(with: event)
    }

    private func boundingRect(
        forCharacterRange charRange: NSRange,
        layoutManager lm: NSLayoutManager,
        textContainer tc: NSTextContainer,
        origin: NSPoint,
        fullWidth: CGFloat
    ) -> NSRect? {
        let len = (string as NSString).length
        guard charRange.location != NSNotFound, charRange.location < len else { return nil }
        let clamped = NSIntersectionRange(charRange, NSRange(location: 0, length: len))
        guard clamped.length > 0 else { return nil }
        let glyphRange = lm.glyphRange(forCharacterRange: clamped, actualCharacterRange: nil)
        var rect = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
        rect.origin.x = origin.x
        rect.origin.y += origin.y
        rect.size.width = fullWidth
        return rect
    }

    private func glyphRect(
        at charIndex: Int,
        layoutManager lm: NSLayoutManager,
        textContainer tc: NSTextContainer,
        origin: NSPoint
    ) -> NSRect? {
        let len = (string as NSString).length
        guard charIndex >= 0, charIndex < len else { return nil }
        let glyphIndex = lm.glyphIndexForCharacter(at: charIndex)
        var rect = lm.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: tc)
        rect.origin.x += origin.x
        rect.origin.y += origin.y
        return rect
    }

    // MARK: Smart Return & Toolbar Snippet Insertion

    func handleSmartReturn() -> Bool {
        let ns = string as NSString
        let sel = selectedRange()
        guard sel.length == 0, sel.location <= ns.length else { return false }
        let lineRange = ns.lineRange(for: NSRange(location: sel.location, length: 0))
        // Only auto-continue when cursor is at or after the prefix
        let rawLine = ns.substring(with: lineRange)
        let currentLine = rawLine.trimmingCharacters(in: CharacterSet.newlines)
        let leadingSpaces = String(currentLine.prefix(while: { $0 == " " }))
        let trimmed = String(currentLine.dropFirst(leadingSpaces.count))

        let prefixes = ["- [ ] ", "- [x] ", "- [X] ", "- ", "* ", "+ ", "> "]
        for prefix in prefixes where trimmed.hasPrefix(prefix) {
            let prefixEndInDoc = lineRange.location + (leadingSpaces as NSString).length + (prefix as NSString).length
            guard sel.location >= prefixEndInDoc else { return false }

            let contentAfter = trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            if contentAfter.isEmpty {
                let clearLen = (currentLine as NSString).length
                let replaceRange = NSRange(location: lineRange.location, length: clearLen)
                if shouldChangeText(in: replaceRange, replacementString: "") {
                    replaceCharacters(in: replaceRange, with: "")
                    didChangeText()
                }
                return true
            }
            let nextPrefix = (prefix == "- [x] " || prefix == "- [X] ") ? "- [ ] " : prefix
            let insertion = "\n" + leadingSpaces + nextPrefix
            if shouldChangeText(in: sel, replacementString: insertion) {
                replaceCharacters(in: sel, with: insertion)
                didChangeText()
            }
            return true
        }

        let digits = trimmed.prefix(while: \.isNumber)
        if !digits.isEmpty, let num = Int(digits), trimmed.dropFirst(digits.count).hasPrefix(". ") {
            let prefixLen = (leadingSpaces as NSString).length + digits.count + 2
            guard sel.location >= lineRange.location + prefixLen else { return false }
            let contentAfter = trimmed.dropFirst(digits.count + 2).trimmingCharacters(in: .whitespaces)
            if contentAfter.isEmpty {
                let replaceRange = NSRange(location: lineRange.location, length: (currentLine as NSString).length)
                if shouldChangeText(in: replaceRange, replacementString: "") {
                    replaceCharacters(in: replaceRange, with: "")
                    didChangeText()
                }
                return true
            }
            let insertion = "\n\(leadingSpaces)\(num + 1). "
            if shouldChangeText(in: sel, replacementString: insertion) {
                replaceCharacters(in: sel, with: insertion)
                didChangeText()
            }
            return true
        }

        return false
    }

    func applyInsertion(_ kind: MarkdownInsertionRequest.Kind) {
        window?.makeFirstResponder(self)
        let ns = string as NSString
        let sel = selectedRange()
        let safeLoc = min(sel.location, ns.length)
        let safeLen = min(sel.length, ns.length - safeLoc)
        let safeSel = NSRange(location: safeLoc, length: safeLen)

        switch kind {
        case .wrap(let prefix, let suffix, let placeholder):
            let inner = safeLen > 0 ? ns.substring(with: safeSel) : placeholder
            let replacement = "\(prefix)\(inner)\(suffix)"
            if shouldChangeText(in: safeSel, replacementString: replacement) {
                replaceCharacters(in: safeSel, with: replacement)
                didChangeText()
                let innerStart = safeLoc + (prefix as NSString).length
                let innerLen = (inner as NSString).length
                setSelectedRange(NSRange(location: innerStart, length: innerLen))
            }

        case .linePrefix(let prefix):
            let lineRange = ns.lineRange(for: NSRange(location: safeLoc, length: 0))
            let insertRange = NSRange(location: lineRange.location, length: 0)
            if shouldChangeText(in: insertRange, replacementString: prefix) {
                replaceCharacters(in: insertRange, with: prefix)
                didChangeText()
                setSelectedRange(NSRange(location: safeLoc + (prefix as NSString).length, length: 0))
            }

        case .block(let template, let cursorOffsetFromEnd):
            let needsLeadingNewline = safeLoc > 0 && ns.substring(with: NSRange(location: safeLoc - 1, length: 1)) != "\n"
            let full = (needsLeadingNewline ? "\n" : "") + template
            if shouldChangeText(in: safeSel, replacementString: full) {
                replaceCharacters(in: safeSel, with: full)
                didChangeText()
                let newCursor = max(0, safeLoc + (full as NSString).length - cursorOffsetFromEnd)
                setSelectedRange(NSRange(location: newCursor, length: 0))
            }
        }
    }
}

// MARK: - Live NSTextStorage Restyler (Typora-style syntax folding & typography)

private final class LiveMarkdownRestyler {
    struct CodeBlockSpan {
        let range: NSRange
        let language: String
    }

    struct BulletOverlay {
        let markerLocation: Int
    }

    struct TaskOverlay {
        let markerLocation: Int
        let bracketRange: NSRange
        let isChecked: Bool
    }

    private(set) var isApplying = false
    private(set) var codeBlockRanges: [CodeBlockSpan] = []
    private(set) var blockquoteRanges: [NSRange] = []
    private(set) var underlinedHeadingRanges: [NSRange] = []
    private(set) var hiddenRuleRanges: [NSRange] = []
    private(set) var renderedBullets: [BulletOverlay] = []
    private(set) var renderedTasks: [TaskOverlay] = []

    // Precompiled inline regexes
    private static let boldRegex = try! NSRegularExpression(pattern: #"\*\*(?=\S)(.+?)(?<=\S)\*\*|__(?=\S)(.+?)(?<=\S)__"#)
    private static let italicRegex = try! NSRegularExpression(pattern: #"(?<!\*)\*(?!\*|\s)(.+?)(?<!\s|\*)\*(?!\*)"#)
    private static let strikeRegex = try! NSRegularExpression(pattern: #"~~(?=\S)(.+?)(?<=\S)~~"#)
    private static let highlightRegex = try! NSRegularExpression(pattern: #"==(?=\S)(.+?)(?<=\S)=="#)
    private static let inlineCodeRegex = try! NSRegularExpression(pattern: #"`([^`\n]+)`"#)
    private static let linkRegex = try! NSRegularExpression(pattern: #"\[([^\]]+)\]\(([^)\s]+)\)"#)
    private static let tagRegex = try! NSRegularExpression(pattern: #"(?:^|(?<=[\s,，。；;！!？?]))#([\p{L}\p{N}_-]{1,24})"#)

    static func roundedFont(size: CGFloat, weight: NSFont.Weight, italic: Bool = false) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        var desc = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        if italic {
            desc = desc.withSymbolicTraits(desc.symbolicTraits.union(.italic))
        }
        return NSFont(descriptor: desc, size: size) ?? base
    }

    func restyle(textView: TyporaNSTextView) {
        guard !isApplying, let storage = textView.textStorage else { return }
        isApplying = true
        defer { isApplying = false }

        codeBlockRanges.removeAll(keepingCapacity: true)
        blockquoteRanges.removeAll(keepingCapacity: true)
        underlinedHeadingRanges.removeAll(keepingCapacity: true)
        hiddenRuleRanges.removeAll(keepingCapacity: true)
        renderedBullets.removeAll(keepingCapacity: true)
        renderedTasks.removeAll(keepingCapacity: true)

        let ns = storage.string as NSString
        let totalLen = ns.length
        let baseBodyFont = textView.isSourceMode
            ? NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
            : Self.roundedFont(size: 14.5, weight: .regular)

        let basePara = NSMutableParagraphStyle()
        basePara.lineSpacing = 5
        basePara.paragraphSpacing = 4

        textView.typingAttributes = [
            .font: baseBodyFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: basePara
        ]

        guard totalLen > 0 else { return }

        let isDark = textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let accentColor = isDark ? NSColor(hex: 0x93D6AD) : NSColor(hex: 0x24573C)
        let linkColor = isDark ? NSColor(hex: 0x7CC49A) : NSColor(hex: 0x2F6B4B)
        let codeBgColor = isDark ? NSColor(hex: 0x243B2D) : NSColor(hex: 0xE2ECE0)
        let highlightBgColor = isDark ? NSColor(hex: 0x4A3B22) : NSColor(hex: 0xF7E6BF)
        let syntaxMutedColor = NSColor.tertiaryLabelColor
        let collapsedFont = NSFont.systemFont(ofSize: 0.1)

        let fullRange = NSRange(location: 0, length: totalLen)
        let sel = textView.selectedRange()

        storage.beginEditing()
        storage.setAttributes([
            .font: baseBodyFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: basePara
        ], range: fullRange)

        if textView.isSourceMode {
            storage.endEditing()
            return
        }

        // Walk line by line for block-level Markdown & per-line inline Markdown
        var index = 0
        var insideCodeFence = false
        var currentFenceMarker = ""
        var currentFenceLanguage = ""
        var currentCodeStart = 0

        var activeQuoteStart: Int?
        var activeQuoteEnd: Int = 0

        func flushQuoteIfNeeded() {
            if let qs = activeQuoteStart, activeQuoteEnd > qs {
                blockquoteRanges.append(NSRange(location: qs, length: activeQuoteEnd - qs))
                activeQuoteStart = nil
            }
        }

        while index < totalLen {
            let lineRange = ns.lineRange(for: NSRange(location: index, length: 0))
            var contentLen = lineRange.length
            while contentLen > 0 {
                let ch = ns.character(at: lineRange.location + contentLen - 1)
                if ch == 10 || ch == 13 {
                    contentLen -= 1
                } else {
                    break
                }
            }
            let contentRange = NSRange(location: lineRange.location, length: contentLen)
            let lineStr = ns.substring(with: contentRange)
            let trimmed = lineStr.trimmingCharacters(in: .whitespaces)
            let cursorOnThisLine = Self.selectionTouchesLine(sel, contentRange: contentRange)

            // Check fenced code blocks (``` or ~~~)
            if !insideCodeFence, let fence = Self.matchFenceOpening(trimmed) {
                flushQuoteIfNeeded()
                insideCodeFence = true
                currentFenceMarker = fence.marker
                currentFenceLanguage = fence.language
                currentCodeStart = lineRange.location

                let fenceFont = cursorOnThisLine
                    ? NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
                    : NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
                let fenceColor = cursorOnThisLine ? syntaxMutedColor : syntaxMutedColor.withAlphaComponent(0.35)
                storage.addAttributes([
                    .font: fenceFont,
                    .foregroundColor: fenceColor
                ], range: contentRange)

                index = NSMaxRange(lineRange)
                continue
            } else if insideCodeFence {
                let isClosing = trimmed.hasPrefix(currentFenceMarker)
                    && trimmed.dropFirst(currentFenceMarker.count).trimmingCharacters(in: .whitespaces).isEmpty

                if isClosing {
                    let fenceFont = cursorOnThisLine
                        ? NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
                        : NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
                    let fenceColor = cursorOnThisLine ? syntaxMutedColor : syntaxMutedColor.withAlphaComponent(0.35)
                    storage.addAttributes([
                        .font: fenceFont,
                        .foregroundColor: fenceColor
                    ], range: contentRange)

                    let blockEnd = contentRange.location + contentRange.length
                    codeBlockRanges.append(CodeBlockSpan(
                        range: NSRange(location: currentCodeStart, length: max(1, blockEnd - currentCodeStart)),
                        language: currentFenceLanguage
                    ))
                    insideCodeFence = false
                } else {
                    let codePara = NSMutableParagraphStyle()
                    codePara.lineSpacing = 3.5
                    codePara.headIndent = 6
                    codePara.firstLineHeadIndent = 6
                    storage.addAttributes([
                        .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular),
                        .foregroundColor: NSColor.labelColor,
                        .paragraphStyle: codePara
                    ], range: lineRange)
                }

                index = NSMaxRange(lineRange)
                continue
            }

            // Blockquotes (> ...)
            if lineStr.trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                if activeQuoteStart == nil {
                    activeQuoteStart = contentRange.location
                }
                activeQuoteEnd = contentRange.location + max(1, contentRange.length)

                let quotePara = NSMutableParagraphStyle()
                quotePara.lineSpacing = 5
                quotePara.paragraphSpacing = 4
                quotePara.firstLineHeadIndent = 14
                quotePara.headIndent = 14

                storage.addAttributes([
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: quotePara
                ], range: lineRange)

                if let gtIdx = lineStr.firstIndex(of: ">") {
                    let prefixChars = lineStr.distance(from: lineStr.startIndex, to: gtIdx) + 1
                    let hasSpace = lineStr.dropFirst(prefixChars).first == " "
                    let markerUTF16Len = (String(lineStr.prefix(prefixChars + (hasSpace ? 1 : 0))) as NSString).length
                    let markerRange = NSRange(location: contentRange.location, length: min(markerUTF16Len, contentRange.length))
                    if cursorOnThisLine {
                        storage.addAttribute(.foregroundColor, value: syntaxMutedColor, range: markerRange)
                    } else {
                        Self.collapseSyntax(in: storage, range: markerRange, collapsedFont: collapsedFont)
                    }
                    let bodyStart = NSMaxRange(markerRange)
                    let bodyRange = NSRange(location: bodyStart, length: max(0, NSMaxRange(contentRange) - bodyStart))
                    styleInlineMarkdown(
                        in: storage,
                        ns: ns,
                        lineBodyRange: bodyRange,
                        baseSize: 14,
                        baseWeight: .regular,
                        selection: sel,
                        accentColor: accentColor,
                        linkColor: linkColor,
                        codeBgColor: codeBgColor,
                        highlightBgColor: highlightBgColor,
                        syntaxMutedColor: syntaxMutedColor,
                        collapsedFont: collapsedFont
                    )
                }

                index = NSMaxRange(lineRange)
                continue
            } else {
                flushQuoteIfNeeded()
            }

            // Thematic break (--- / *** / ___)
            if Self.isThematicBreak(trimmed) {
                if cursorOnThisLine {
                    storage.addAttribute(.foregroundColor, value: syntaxMutedColor, range: contentRange)
                } else {
                    storage.addAttribute(.foregroundColor, value: NSColor.clear, range: contentRange)
                    hiddenRuleRanges.append(contentRange)
                }
                index = NSMaxRange(lineRange)
                continue
            }

            // Headings (# .. ######)
            if let heading = Self.matchHeadingPrefix(lineStr) {
                let hSize: CGFloat = {
                    switch heading.level {
                    case 1: return 23
                    case 2: return 19
                    case 3: return 16.5
                    case 4: return 15
                    default: return 14
                    }
                }()
                let hPara = NSMutableParagraphStyle()
                hPara.lineSpacing = 4
                hPara.paragraphSpacingBefore = heading.level == 1 ? 8 : 5
                hPara.paragraphSpacing = heading.level <= 2 ? 8 : 5

                let hFont = Self.roundedFont(size: hSize, weight: .bold)
                storage.addAttributes([
                    .font: hFont,
                    .foregroundColor: heading.level <= 3 ? NSColor.labelColor : accentColor,
                    .paragraphStyle: hPara
                ], range: lineRange)

                let markerRange = NSRange(location: contentRange.location, length: heading.prefixUTF16Length)
                if cursorOnThisLine {
                    storage.addAttributes([
                        .font: Self.roundedFont(size: max(13, hSize - 3), weight: .semibold),
                        .foregroundColor: syntaxMutedColor
                    ], range: markerRange)
                } else {
                    Self.collapseSyntax(in: storage, range: markerRange, collapsedFont: collapsedFont)
                }

                if heading.level <= 2 && contentRange.length > heading.prefixUTF16Length {
                    underlinedHeadingRanges.append(contentRange)
                }

                let bodyStart = NSMaxRange(markerRange)
                let bodyRange = NSRange(location: bodyStart, length: max(0, NSMaxRange(contentRange) - bodyStart))
                styleInlineMarkdown(
                    in: storage,
                    ns: ns,
                    lineBodyRange: bodyRange,
                    baseSize: hSize,
                    baseWeight: .bold,
                    selection: sel,
                    accentColor: accentColor,
                    linkColor: linkColor,
                    codeBgColor: codeBgColor,
                    highlightBgColor: highlightBgColor,
                    syntaxMutedColor: syntaxMutedColor,
                    collapsedFont: collapsedFont
                )

                index = NSMaxRange(lineRange)
                continue
            }

            // Task list item (- [ ] / - [x])
            if let task = Self.matchTaskPrefix(lineStr, lineOffset: contentRange.location) {
                let listPara = NSMutableParagraphStyle()
                listPara.lineSpacing = 5
                listPara.paragraphSpacing = 3
                listPara.headIndent = CGFloat(task.leadingUTF16) * 7 + 24

                storage.addAttribute(.paragraphStyle, value: listPara, range: lineRange)

                let cursorTouchesMarker = Self.selectionTouchesToken(sel, tokenRange: task.markerRange)
                if cursorTouchesMarker {
                    storage.addAttributes([
                        .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold),
                        .foregroundColor: syntaxMutedColor
                    ], range: task.markerRange)
                } else {
                    // Reserve clean monospaced width for the drawn checkbox while hiding raw `- [ ]`
                    storage.addAttributes([
                        .font: NSFont.monospacedSystemFont(ofSize: 7.5, weight: .regular),
                        .foregroundColor: NSColor.clear
                    ], range: task.markerRange)
                    renderedTasks.append(TaskOverlay(
                        markerLocation: task.markerRange.location,
                        bracketRange: task.bracketRange,
                        isChecked: task.isChecked
                    ))
                }

                let bodyStart = NSMaxRange(task.markerRange)
                let bodyRange = NSRange(location: bodyStart, length: max(0, NSMaxRange(contentRange) - bodyStart))
                if task.isChecked {
                    storage.addAttributes([
                        .foregroundColor: NSColor.tertiaryLabelColor,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .strikethroughColor: NSColor.tertiaryLabelColor
                    ], range: bodyRange)
                }
                styleInlineMarkdown(
                    in: storage,
                    ns: ns,
                    lineBodyRange: bodyRange,
                    baseSize: 14.5,
                    baseWeight: .regular,
                    selection: sel,
                    accentColor: accentColor,
                    linkColor: linkColor,
                    codeBgColor: codeBgColor,
                    highlightBgColor: highlightBgColor,
                    syntaxMutedColor: syntaxMutedColor,
                    collapsedFont: collapsedFont
                )

                index = NSMaxRange(lineRange)
                continue
            }

            // Bullet list item (- / * / +)
            if let bullet = Self.matchBulletPrefix(lineStr, lineOffset: contentRange.location) {
                let listPara = NSMutableParagraphStyle()
                listPara.lineSpacing = 5
                listPara.paragraphSpacing = 3
                listPara.headIndent = CGFloat(bullet.leadingUTF16) * 7 + 16

                storage.addAttribute(.paragraphStyle, value: listPara, range: lineRange)

                let cursorTouchesMarker = Self.selectionTouchesToken(sel, tokenRange: bullet.markerRange)
                if cursorTouchesMarker {
                    storage.addAttribute(.foregroundColor, value: accentColor, range: bullet.markerRange)
                } else {
                    storage.addAttributes([
                        .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                        .foregroundColor: NSColor.clear
                    ], range: bullet.markerRange)
                    renderedBullets.append(BulletOverlay(markerLocation: bullet.markerRange.location))
                }

                let bodyStart = NSMaxRange(bullet.markerRange)
                let bodyRange = NSRange(location: bodyStart, length: max(0, NSMaxRange(contentRange) - bodyStart))
                styleInlineMarkdown(
                    in: storage,
                    ns: ns,
                    lineBodyRange: bodyRange,
                    baseSize: 14.5,
                    baseWeight: .regular,
                    selection: sel,
                    accentColor: accentColor,
                    linkColor: linkColor,
                    codeBgColor: codeBgColor,
                    highlightBgColor: highlightBgColor,
                    syntaxMutedColor: syntaxMutedColor,
                    collapsedFont: collapsedFont
                )

                index = NSMaxRange(lineRange)
                continue
            }

            // Ordered list item (1. )
            if let ordered = Self.matchOrderedPrefix(lineStr, lineOffset: contentRange.location) {
                storage.addAttributes([
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .bold),
                    .foregroundColor: accentColor
                ], range: ordered.markerRange)

                let bodyStart = NSMaxRange(ordered.markerRange)
                let bodyRange = NSRange(location: bodyStart, length: max(0, NSMaxRange(contentRange) - bodyStart))
                styleInlineMarkdown(
                    in: storage,
                    ns: ns,
                    lineBodyRange: bodyRange,
                    baseSize: 14.5,
                    baseWeight: .regular,
                    selection: sel,
                    accentColor: accentColor,
                    linkColor: linkColor,
                    codeBgColor: codeBgColor,
                    highlightBgColor: highlightBgColor,
                    syntaxMutedColor: syntaxMutedColor,
                    collapsedFont: collapsedFont
                )

                index = NSMaxRange(lineRange)
                continue
            }

            // Normal paragraph line -> apply inline Markdown folding & styling
            styleInlineMarkdown(
                in: storage,
                ns: ns,
                lineBodyRange: contentRange,
                baseSize: 14.5,
                baseWeight: .regular,
                selection: sel,
                accentColor: accentColor,
                linkColor: linkColor,
                codeBgColor: codeBgColor,
                highlightBgColor: highlightBgColor,
                syntaxMutedColor: syntaxMutedColor,
                collapsedFont: collapsedFont
            )

            index = NSMaxRange(lineRange)
        }

        flushQuoteIfNeeded()
        if insideCodeFence && currentCodeStart < totalLen {
            codeBlockRanges.append(CodeBlockSpan(
                range: NSRange(location: currentCodeStart, length: totalLen - currentCodeStart),
                language: currentFenceLanguage
            ))
        }

        storage.endEditing()
    }

    // MARK: - Inline Span Styling & Delimiter Folding

    private func styleInlineMarkdown(
        in storage: NSTextStorage,
        ns: NSString,
        lineBodyRange: NSRange,
        baseSize: CGFloat,
        baseWeight: NSFont.Weight,
        selection: NSRange,
        accentColor: NSColor,
        linkColor: NSColor,
        codeBgColor: NSColor,
        highlightBgColor: NSColor,
        syntaxMutedColor: NSColor,
        collapsedFont: NSFont
    ) {
        guard lineBodyRange.length > 0 else { return }

        // 1. Inline code (`code`) — track ranges so bold/italic don't parse inside code spans
        var codeSpans: [NSRange] = []
        for match in Self.inlineCodeRegex.matches(in: ns as String, range: lineBodyRange) {
            let full = match.range(at: 0)
            let inner = match.range(at: 1)
            codeSpans.append(full)
            storage.addAttributes([
                .font: NSFont.monospacedSystemFont(ofSize: max(11.5, baseSize - 1.5), weight: .semibold),
                .foregroundColor: accentColor,
                .backgroundColor: codeBgColor
            ], range: inner)

            let openTick = NSRange(location: full.location, length: 1)
            let closeTick = NSRange(location: NSMaxRange(full) - 1, length: 1)
            styleDelimiters([openTick, closeTick], fullToken: full, selection: selection, storage: storage, muted: syntaxMutedColor, collapsed: collapsedFont)
        }

        func overlapsCode(_ r: NSRange) -> Bool {
            codeSpans.contains { NSIntersectionRange($0, r).length > 0 }
        }

        // 2. Bold (**text** or __text__)
        for match in Self.boldRegex.matches(in: ns as String, range: lineBodyRange) {
            let full = match.range(at: 0)
            if overlapsCode(full) { continue }
            let inner = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            guard inner.location != NSNotFound else { continue }
            storage.addAttribute(.font, value: Self.roundedFont(size: baseSize, weight: .bold), range: inner)
            let open = NSRange(location: full.location, length: 2)
            let close = NSRange(location: NSMaxRange(full) - 2, length: 2)
            styleDelimiters([open, close], fullToken: full, selection: selection, storage: storage, muted: syntaxMutedColor, collapsed: collapsedFont)
        }

        // 3. Italic (*text*)
        for match in Self.italicRegex.matches(in: ns as String, range: lineBodyRange) {
            let full = match.range(at: 0)
            if overlapsCode(full) { continue }
            let inner = match.range(at: 1)
            storage.addAttribute(.font, value: Self.roundedFont(size: baseSize, weight: baseWeight, italic: true), range: inner)
            let open = NSRange(location: full.location, length: 1)
            let close = NSRange(location: NSMaxRange(full) - 1, length: 1)
            styleDelimiters([open, close], fullToken: full, selection: selection, storage: storage, muted: syntaxMutedColor, collapsed: collapsedFont)
        }

        // 4. Strikethrough (~~text~~)
        for match in Self.strikeRegex.matches(in: ns as String, range: lineBodyRange) {
            let full = match.range(at: 0)
            if overlapsCode(full) { continue }
            let inner = match.range(at: 1)
            storage.addAttributes([
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .foregroundColor: NSColor.secondaryLabelColor
            ], range: inner)
            let open = NSRange(location: full.location, length: 2)
            let close = NSRange(location: NSMaxRange(full) - 2, length: 2)
            styleDelimiters([open, close], fullToken: full, selection: selection, storage: storage, muted: syntaxMutedColor, collapsed: collapsedFont)
        }

        // 5. Highlight (==text==)
        for match in Self.highlightRegex.matches(in: ns as String, range: lineBodyRange) {
            let full = match.range(at: 0)
            if overlapsCode(full) { continue }
            let inner = match.range(at: 1)
            storage.addAttribute(.backgroundColor, value: highlightBgColor, range: inner)
            let open = NSRange(location: full.location, length: 2)
            let close = NSRange(location: NSMaxRange(full) - 2, length: 2)
            styleDelimiters([open, close], fullToken: full, selection: selection, storage: storage, muted: syntaxMutedColor, collapsed: collapsedFont)
        }

        // 6. Links ([label](url))
        for match in Self.linkRegex.matches(in: ns as String, range: lineBodyRange) {
            let full = match.range(at: 0)
            if overlapsCode(full) { continue }
            let labelRange = match.range(at: 1)
            let urlRange = match.range(at: 2)
            let urlString = ns.substring(with: urlRange)

            var linkAttrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
            if let url = URL(string: urlString) {
                linkAttrs[.link] = url
            }
            storage.addAttributes(linkAttrs, range: labelRange)

            let openBracket = NSRange(location: full.location, length: 1)
            let tailStart = NSMaxRange(labelRange)
            let tailRange = NSRange(location: tailStart, length: NSMaxRange(full) - tailStart)
            styleDelimiters([openBracket, tailRange], fullToken: full, selection: selection, storage: storage, muted: syntaxMutedColor, collapsed: collapsedFont)
        }

        // 7. Inline #tags
        for match in Self.tagRegex.matches(in: ns as String, range: lineBodyRange) {
            let full = match.range(at: 0)
            if overlapsCode(full) { continue }
            storage.addAttributes([
                .foregroundColor: accentColor,
                .font: Self.roundedFont(size: max(12, baseSize - 0.5), weight: .semibold)
            ], range: full)
        }
    }

    private func styleDelimiters(
        _ delimiters: [NSRange],
        fullToken: NSRange,
        selection: NSRange,
        storage: NSTextStorage,
        muted: NSColor,
        collapsed: NSFont
    ) {
        let active = Self.selectionTouchesToken(selection, tokenRange: fullToken)
        for d in delimiters where d.length > 0 {
            if active {
                storage.addAttribute(.foregroundColor, value: muted, range: d)
            } else {
                Self.collapseSyntax(in: storage, range: d, collapsedFont: collapsed)
            }
        }
    }

    private static func collapseSyntax(in storage: NSTextStorage, range: NSRange, collapsedFont: NSFont) {
        guard range.length > 0 else { return }
        storage.addAttributes([
            .font: collapsedFont,
            .foregroundColor: NSColor.clear
        ], range: range)
    }

    private static func selectionTouchesLine(_ sel: NSRange, contentRange: NSRange) -> Bool {
        if sel.length == 0 {
            return sel.location >= contentRange.location && sel.location <= NSMaxRange(contentRange)
        }
        return NSIntersectionRange(sel, contentRange).length > 0
    }

    private static func selectionTouchesToken(_ sel: NSRange, tokenRange: NSRange) -> Bool {
        if sel.length == 0 {
            return sel.location >= tokenRange.location && sel.location <= NSMaxRange(tokenRange)
        }
        return NSIntersectionRange(sel, tokenRange).length > 0
    }

    // MARK: - Fast UTF-16 Line Matchers

    private static func matchFenceOpening(_ trimmed: String) -> (marker: String, language: String)? {
        for ch: Character in ["`", "~"] {
            if trimmed.hasPrefix(String(repeating: ch, count: 3)) {
                let count = trimmed.prefix(while: { $0 == ch }).count
                let marker = String(repeating: ch, count: count)
                let lang = trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces)
                if ch == "`" && lang.contains("`") { continue }
                return (marker, lang)
            }
        }
        return nil
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let compact = trimmed.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first else { return false }
        guard first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func matchHeadingPrefix(_ line: String) -> (level: Int, prefixUTF16Length: Int)? {
        let hashes = line.prefix(while: { $0 == "#" })
        let count = hashes.count
        guard (1...6).contains(count) else { return nil }
        let rest = line.dropFirst(count)
        guard rest.first == " " else { return nil }
        return (count, count + 1)
    }

    private static func matchTaskPrefix(
        _ line: String,
        lineOffset: Int
    ) -> (leadingUTF16: Int, markerRange: NSRange, bracketRange: NSRange, isChecked: Bool)? {
        let leading = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        let leadingLen = (leading as NSString).length
        let rest = String(line.dropFirst(leading.count))
        for bullet in ["- ", "* ", "+ "] where rest.hasPrefix(bullet) {
            let afterBullet = String(rest.dropFirst(2))
            if afterBullet.hasPrefix("[ ] ") {
                let start = lineOffset + leadingLen
                return (
                    leadingLen,
                    NSRange(location: start, length: 6),
                    NSRange(location: start + 2, length: 3),
                    false
                )
            }
            if afterBullet.hasPrefix("[x] ") || afterBullet.hasPrefix("[X] ") {
                let start = lineOffset + leadingLen
                return (
                    leadingLen,
                    NSRange(location: start, length: 6),
                    NSRange(location: start + 2, length: 3),
                    true
                )
            }
        }
        return nil
    }

    private static func matchBulletPrefix(
        _ line: String,
        lineOffset: Int
    ) -> (leadingUTF16: Int, markerRange: NSRange)? {
        let leading = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        let leadingLen = (leading as NSString).length
        let rest = String(line.dropFirst(leading.count))
        for bullet in ["- ", "* ", "+ "] where rest.hasPrefix(bullet) {
            return (leadingLen, NSRange(location: lineOffset + leadingLen, length: 2))
        }
        return nil
    }

    private static func matchOrderedPrefix(
        _ line: String,
        lineOffset: Int
    ) -> (leadingUTF16: Int, markerRange: NSRange)? {
        let leading = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        let leadingLen = (leading as NSString).length
        let rest = String(line.dropFirst(leading.count))
        let digits = rest.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 4 else { return nil }
        guard rest.dropFirst(digits.count).hasPrefix(". ") else { return nil }
        return (leadingLen, NSRange(location: lineOffset + leadingLen, length: digits.count + 2))
    }
}
