import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ShuzhiCore

// MARK: - True Typora-style Single-Column Live WYSIWYG Markdown Editor

struct MarkdownNoteEditor: View {
    @Binding var text: String
    var isDisabled: Bool = false
    @Binding var externalInsertion: MarkdownInsertionRequest?
    var onSaveInlineImage: ((Data, String) -> String?)?

    @AppStorage("shuzhi.markdown.liveMode") private var isLiveMode = true
    @State private var internalInsertion: MarkdownInsertionRequest?

    init(
        text: Binding<String>,
        isDisabled: Bool = false,
        externalInsertion: Binding<MarkdownInsertionRequest?> = .constant(nil),
        onSaveInlineImage: ((Data, String) -> String?)? = nil
    ) {
        self._text = text
        self.isDisabled = isDisabled
        self._externalInsertion = externalInsertion
        self.onSaveInlineImage = onSaveInlineImage
    }

    private var isSourceMode: Bool {
        get { !isLiveMode }
        nonmutating set { isLiveMode = !newValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !isDisabled {
                formatToolbar
            }

            TyporaLiveTextViewRepresentable(
                text: $text,
                isSourceMode: isSourceMode,
                isEditable: !isDisabled,
                insertionRequest: activeInsertionBinding,
                onSaveInlineImage: onSaveInlineImage
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            // Quiet keyboard shortcut ⌘/ to toggle Live Preview / Source mode (Typora convention)
            Button("") {
                isSourceMode.toggle()
            }
            .keyboardShortcut("/", modifiers: [.command])
            .opacity(0)
            .frame(width: 0, height: 0)
        )
    }

    private var activeInsertionBinding: Binding<MarkdownInsertionRequest?> {
        Binding(
            get: { externalInsertion ?? internalInsertion },
            set: { newVal in
                internalInsertion = newVal
                externalInsertion = newVal
            }
        )
    }

    // MARK: - Whisper-quiet borderless formatting strip (no loud capsule buttons)

    private var formatToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 1) {
                Menu {
                    Button("一级标题  #") { requestInsert(.linePrefix("# ")) }
                    Button("二级标题  ##") { requestInsert(.linePrefix("## ")) }
                    Button("三级标题  ###") { requestInsert(.linePrefix("### ")) }
                } label: {
                    HStack(spacing: 2) {
                        Text("H")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7, weight: .bold))
                    }
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.horizontal, 6)
                    .frame(height: 22)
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
                toolbarIconButton("photo", help: "在光标处插入图片（也支持直接 ⌘V 粘贴截图或拖拽图片）") {
                    pickAndInsertInlineImages()
                }
                toolbarIconButton("link", help: "链接 ([文字](url))") {
                    requestInsert(.wrap(prefix: "[", suffix: "](https://)", placeholder: "链接文字"))
                }
                toolbarIconButton("minus", help: "分割线 (---)") {
                    requestInsert(.block("---\n", cursorOffsetFromEnd: 0))
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Palette.line.opacity(0.65))
            .frame(width: 1, height: 12)
            .padding(.horizontal, 4)
    }

    private func toolbarIconButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        QuietFormatIconButton(icon: icon, help: help, action: action)
    }

    private func requestInsert(_ kind: MarkdownInsertionRequest.Kind) {
        internalInsertion = MarkdownInsertionRequest(id: UUID(), kind: kind)
    }

    private func pickAndInsertInlineImages() {
        guard let onSaveInlineImage else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .webP, .heic, .gif, .tiff]
        panel.prompt = "插入图片"
        guard panel.runModal() == .OK else { return }

        var snippets: [(alt: String, path: String)] = []
        for url in panel.urls {
            if let data = try? Data(contentsOf: url),
               let relPath = onSaveInlineImage(data, url.lastPathComponent) {
                let alt = url.deletingPathExtension().lastPathComponent
                snippets.append((alt: alt, path: relPath))
            }
        }
        if !snippets.isEmpty {
            requestInsert(.inlineImages(snippets))
        }
    }
}

private struct QuietFormatIconButton: View {
    let icon: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(hovering ? Palette.ink : Palette.inkTertiary)
                .frame(width: 24, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(hovering ? Palette.cardSoft : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Insertion command bridge

struct MarkdownInsertionRequest: Equatable {
    struct ImageItem: Equatable {
        let alt: String
        let path: String
    }

    enum Kind: Equatable {
        case wrap(prefix: String, suffix: String, placeholder: String)
        case linePrefix(String)
        case block(String, cursorOffsetFromEnd: Int)
        case inlineImages([ImageItem])

        static func inlineImages(_ pairs: [(alt: String, path: String)]) -> Kind {
            .inlineImages(pairs.map { ImageItem(alt: $0.alt, path: $0.path) })
        }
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
    var onSaveInlineImage: ((Data, String) -> String?)?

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
        textView.textContainerInset = NSSize(width: 10, height: 10)

        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.insertionPointColor = NSColor(hex: 0x2F6B4B)
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])

        textView.delegate = context.coordinator
        textView.isSourceMode = isSourceMode
        textView.isEditable = isEditable
        textView.onSaveInlineImage = onSaveInlineImage
        textView.string = text
        textView.onTextMutatedDirectly = { [weak coordinator = context.coordinator] updated in
            coordinator?.propagateTextChange(updated)
        }
        textView.restyler.restyle(textView: textView)

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? TyporaNSTextView else { return }
        textView.onSaveInlineImage = onSaveInlineImage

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
    var onTextMutatedDirectly: ((String) -> Void)?
    var onSaveInlineImage: ((Data, String) -> String?)?

    private static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "bmp"
    ]

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    override func setFrameSize(_ newSize: NSSize) {
        var adjusted = newSize
        if !isSourceMode, let bottom = maxRenderedImageBottomY() {
            adjusted.height = max(adjusted.height, bottom + 22)
        }
        super.setFrameSize(adjusted)
    }

    private func maxRenderedImageBottomY() -> CGFloat? {
        guard !restyler.renderedImages.isEmpty,
              let lm = layoutManager else { return nil }
        let origin = textContainerOrigin
        var maxBottom: CGFloat?
        for item in restyler.renderedImages {
            if let rect = imageDrawRect(for: item, layoutManager: lm, origin: origin) {
                maxBottom = max(maxBottom ?? 0, rect.maxY)
            }
        }
        return maxBottom
    }

    fileprivate func imageDrawRect(
        for item: LiveMarkdownRestyler.RenderedImageOverlay,
        layoutManager lm: NSLayoutManager,
        origin: NSPoint
    ) -> NSRect? {
        let len = (string as NSString).length
        guard item.anchorCharIndex >= 0, item.anchorCharIndex < len else { return nil }
        let glyphIndex = lm.glyphIndexForCharacter(at: item.anchorCharIndex)
        let lineFrag = lm.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
        let topOffset: CGFloat = item.isCollapsedStandaloneLine ? 4 : 23
        let y = lineFrag.minY + origin.y + topOffset
        return NSRect(
            x: origin.x + 4,
            y: y,
            width: item.displaySize.width,
            height: item.displaySize.height
        )
    }

    // Intercept ⌘V when clipboard contains an image/screenshot or copied image file
    override func paste(_ sender: Any?) {
        if isEditable, let onSaveInlineImage {
            let pb = NSPasteboard.general

            // 1. Copied image file(s) from Finder
            if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
                let imageURLs = urls.filter { Self.supportedImageExtensions.contains($0.pathExtension.lowercased()) }
                if !imageURLs.isEmpty {
                    var pairs: [(alt: String, path: String)] = []
                    for url in imageURLs {
                        if let data = try? Data(contentsOf: url),
                           let rel = onSaveInlineImage(data, url.lastPathComponent) {
                            pairs.append((alt: url.deletingPathExtension().lastPathComponent, path: rel))
                        }
                    }
                    if !pairs.isEmpty {
                        applyInsertion(.inlineImages(pairs))
                        restyler.restyle(textView: self)
                        needsDisplay = true
                        onTextMutatedDirectly?(string)
                        return
                    }
                }
            }

            // 2. Screenshot / raw image bitmap on pasteboard (when no plain text was copied)
            let hasPlainString = (pb.string(forType: .string)?.isEmpty == false)
            if !hasPlainString,
               let img = NSImage(pasteboard: pb),
               let pngData = Self.pngData(from: img),
               let rel = onSaveInlineImage(pngData, "截图.png") {
                applyInsertion(.inlineImages([(alt: "图片", path: rel)]))
                restyler.restyle(textView: self)
                needsDisplay = true
                onTextMutatedDirectly?(string)
                return
            }
        }
        super.paste(sender)
    }

    // Support dragging image files directly onto a specific spot in the note text
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if isEditable, let onSaveInlineImage {
            let pb = sender.draggingPasteboard
            if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
                let imageURLs = urls.filter { Self.supportedImageExtensions.contains($0.pathExtension.lowercased()) }
                if !imageURLs.isEmpty {
                    let dropPoint = convert(sender.draggingLocation, from: nil)
                    let dropCharIndex = characterIndexForInsertion(at: dropPoint)
                    setSelectedRange(NSRange(location: dropCharIndex, length: 0))

                    var pairs: [(alt: String, path: String)] = []
                    for url in imageURLs {
                        if let data = try? Data(contentsOf: url),
                           let rel = onSaveInlineImage(data, url.lastPathComponent) {
                            pairs.append((alt: url.deletingPathExtension().lastPathComponent, path: rel))
                        }
                    }
                    if !pairs.isEmpty {
                        applyInsertion(.inlineImages(pairs))
                        restyler.restyle(textView: self)
                        needsDisplay = true
                        onTextMutatedDirectly?(string)
                        return true
                    }
                }
            }
        }
        return super.performDragOperation(sender)
    }

    private static func pngData(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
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

        // 5. Rendered inline images right inside the document flow (`![alt](path)`)
        for imgItem in restyler.renderedImages {
            guard let imgRect = imageDrawRect(for: imgItem, layoutManager: lm, origin: origin) else {
                continue
            }
            if !imgRect.intersects(dirtyRect) { continue }

            let cardPath = NSBezierPath(roundedRect: imgRect, xRadius: 10, yRadius: 10)
            NSGraphicsContext.saveGraphicsState()
            (isDark ? NSColor(hex: 0x1E2620) : NSColor(hex: 0xF4F5ED)).setFill()
            cardPath.fill()
            cardPath.addClip()
            imgItem.image.draw(
                in: imgRect,
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0,
                respectFlipped: true,
                hints: [.interpolation: NSImageInterpolation.high]
            )
            NSGraphicsContext.restoreGraphicsState()

            let strokeCol = isDark ? NSColor(hex: 0x35423A) : NSColor(hex: 0xDCDDD0)
            strokeCol.setStroke()
            cardPath.lineWidth = 1
            cardPath.stroke()
        }
    }

    // Intercept clicks on rendered task checkboxes or double-clicks on inline images!
    override func mouseDown(with event: NSEvent) {
        if !isSourceMode,
           let lm = layoutManager,
           let tc = textContainer {
            let point = convert(event.locationInWindow, from: nil)
            let origin = textContainerOrigin

            for imgItem in restyler.renderedImages {
                if let imgRect = imageDrawRect(for: imgItem, layoutManager: lm, origin: origin),
                   imgRect.contains(point) {
                    if event.clickCount >= 2 {
                        NSWorkspace.shared.open(imgItem.fileURL)
                    } else if isEditable {
                        window?.makeFirstResponder(self)
                        setSelectedRange(NSRange(location: imgItem.lineEndLocation, length: 0))
                    }
                    return
                }
            }

            if isEditable {
                for task in restyler.renderedTasks {
                    if let rect = glyphRect(at: task.markerLocation, layoutManager: lm, textContainer: tc, origin: origin) {
                        let hitRect = NSRect(x: rect.minX - 4, y: rect.midY - 12, width: 26, height: 24)
                        if hitRect.contains(point) {
                            let replacement = task.isChecked ? "[ ]" : "[x]"
                            if shouldChangeText(in: task.bracketRange, replacementString: replacement) {
                                replaceCharacters(in: task.bracketRange, with: replacement)
                                didChangeText()
                                onTextMutatedDirectly?(string)
                            }
                            return
                        }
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

        case .inlineImages(let items):
            guard !items.isEmpty else { return }
            let markdownLines = items.map { item -> String in
                let cleanAlt = item.alt
                    .replacingOccurrences(of: "[", with: "")
                    .replacingOccurrences(of: "]", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return "![\(cleanAlt.isEmpty ? "图片" : cleanAlt)](\(item.path))"
            }.joined(separator: "\n")

            let needsLeadingNewline = safeLoc > 0 && ns.substring(with: NSRange(location: safeLoc - 1, length: 1)) != "\n"
            let afterLoc = NSMaxRange(safeSel)
            let hasNewlineRightAfter = afterLoc < ns.length && ns.substring(with: NSRange(location: afterLoc, length: 1)) == "\n"
            let full = (needsLeadingNewline ? "\n" : "") + markdownLines + (hasNewlineRightAfter ? "" : "\n")

            if shouldChangeText(in: safeSel, replacementString: full) {
                replaceCharacters(in: safeSel, with: full)
                didChangeText()
                let endPos = min((string as NSString).length, safeLoc + (full as NSString).length + (hasNewlineRightAfter ? 1 : 0))
                setSelectedRange(NSRange(location: endPos, length: 0))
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

    struct RenderedImageOverlay {
        let anchorCharIndex: Int
        let lineEndLocation: Int
        let image: NSImage
        let displaySize: NSSize
        let fileURL: URL
        let isCollapsedStandaloneLine: Bool
    }

    private static let imageCache = NSCache<NSString, NSImage>()

    private(set) var isApplying = false
    private(set) var codeBlockRanges: [CodeBlockSpan] = []
    private(set) var blockquoteRanges: [NSRange] = []
    private(set) var underlinedHeadingRanges: [NSRange] = []
    private(set) var hiddenRuleRanges: [NSRange] = []
    private(set) var renderedBullets: [BulletOverlay] = []
    private(set) var renderedTasks: [TaskOverlay] = []
    private(set) var renderedImages: [RenderedImageOverlay] = []

    // Precompiled inline regexes
    private static let boldRegex = try! NSRegularExpression(pattern: #"\*\*(?=\S)(.+?)(?<=\S)\*\*|__(?=\S)(.+?)(?<=\S)__"#)
    private static let italicRegex = try! NSRegularExpression(pattern: #"(?<!\*)\*(?!\*|\s)(.+?)(?<!\s|\*)\*(?!\*)"#)
    private static let strikeRegex = try! NSRegularExpression(pattern: #"~~(?=\S)(.+?)(?<=\S)~~"#)
    private static let highlightRegex = try! NSRegularExpression(pattern: #"==(?=\S)(.+?)(?<=\S)=="#)
    private static let inlineCodeRegex = try! NSRegularExpression(pattern: #"`([^`\n]+)`"#)
    private static let imageRegex = try! NSRegularExpression(pattern: #"!\[([^\]]*)\]\(([^)\n]+)\)"#)
    private static let linkRegex = try! NSRegularExpression(pattern: #"(?<!!)\[([^\]]+)\]\(([^)\s]+)\)"#)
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
        renderedImages.removeAll(keepingCapacity: true)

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

            // Normal paragraph line -> check inline image (`![alt](path)`) + inline Markdown
            if styleInlineImageIfPresent(
                in: storage,
                ns: ns,
                lineRange: lineRange,
                contentRange: contentRange,
                trimmedLine: trimmed,
                cursorOnThisLine: cursorOnThisLine,
                textView: textView,
                syntaxMutedColor: syntaxMutedColor,
                collapsedFont: collapsedFont
            ) {
                index = NSMaxRange(lineRange)
                continue
            }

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

    // MARK: - Inline Image Layout & Caching (`![alt](path)`)

    private func styleInlineImageIfPresent(
        in storage: NSTextStorage,
        ns: NSString,
        lineRange: NSRange,
        contentRange: NSRange,
        trimmedLine: String,
        cursorOnThisLine: Bool,
        textView: TyporaNSTextView,
        syntaxMutedColor: NSColor,
        collapsedFont: NSFont
    ) -> Bool {
        guard contentRange.length > 0 else { return false }
        let matches = Self.imageRegex.matches(in: ns as String, range: contentRange)
        guard let first = matches.first else { return false }

        let fullMatchRange = first.range(at: 0)
        let rawPath = ns.substring(with: first.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let resolved = Self.resolveLocalImage(rawPath) else { return false }

        let availW = max(180, min(520, (textView.bounds.width > 100 ? textView.bounds.width : 460) - textView.textContainerInset.width * 2 - 16))
        let natural = resolved.image.size
        let natW = max(1, natural.width)
        let natH = max(1, natural.height)
        let scale = min(1.0, min(availW / natW, 260.0 / natH))
        let displaySize = NSSize(
            width: max(64, round(natW * scale)),
            height: max(44, round(natH * scale))
        )

        let fullMatchString = ns.substring(with: fullMatchRange)
        let isStandalone = (trimmedLine == fullMatchString)
        let collapseEntireLine = isStandalone && !cursorOnThisLine

        let imgPara = NSMutableParagraphStyle()
        imgPara.lineSpacing = 4
        imgPara.paragraphSpacing = displaySize.height + (collapseEntireLine ? 12 : 16)
        storage.addAttribute(.paragraphStyle, value: imgPara, range: lineRange)

        if cursorOnThisLine {
            storage.addAttributes([
                .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular),
                .foregroundColor: syntaxMutedColor
            ], range: fullMatchRange)
        } else {
            Self.collapseSyntax(in: storage, range: fullMatchRange, collapsedFont: collapsedFont)
        }

        renderedImages.append(RenderedImageOverlay(
            anchorCharIndex: contentRange.location,
            lineEndLocation: NSMaxRange(contentRange),
            image: resolved.image,
            displaySize: displaySize,
            fileURL: resolved.url,
            isCollapsedStandaloneLine: collapseEntireLine
        ))
        return isStandalone
    }

    private static func resolveLocalImage(_ rawPath: String) -> (url: URL, image: NSImage)? {
        let clean = rawPath.removingPercentEncoding ?? rawPath
        let url: URL
        if clean.hasPrefix("file://"), let fileURL = URL(string: clean) {
            url = fileURL
        } else if clean.hasPrefix("/") {
            url = URL(fileURLWithPath: clean)
        } else if clean.hasPrefix("~") {
            url = URL(fileURLWithPath: (clean as NSString).expandingTildeInPath)
        } else {
            url = LocalFileVault.resolveURL(relativePath: clean)
        }

        let cacheKey = url.path as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return (url, cached)
        }
        guard FileManager.default.fileExists(atPath: url.path),
              let loaded = NSImage(contentsOf: url),
              loaded.size.width > 0, loaded.size.height > 0 else {
            return nil
        }
        imageCache.setObject(loaded, forKey: cacheKey)
        return (url, loaded)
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
