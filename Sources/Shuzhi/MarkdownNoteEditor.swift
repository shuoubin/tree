import SwiftUI
import AppKit
import ShuzhiCore

// MARK: - Typora-style Single-Column Live Preview & Direct-Edit Markdown Editor

struct MarkdownNoteEditor: View {
    @Binding var text: String
    var isDisabled: Bool = false

    @AppStorage("shuzhi.markdown.sourceMode") private var isSourceMode = false
    @State private var activeEdit: ActiveBlockEdit?
    @State private var copiedBlockLine: Int?

    private struct ActiveBlockEdit: Equatable {
        let sessionID: UUID
        var lineRange: Range<Int>
        var draft: String
        var isMonospaced: Bool
        var fontSize: CGFloat
        var isBold: Bool
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !isDisabled {
                formatToolbar
            }

            if isSourceMode {
                sourceModeEditor
            } else {
                livePreviewCanvas
            }
        }
        .onChange(of: isSourceMode) { _ in
            activeEdit = nil
        }
    }

    // MARK: - Formatting & Mode Toolbar

    private var formatToolbar: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    Menu {
                        Button("一级标题  #") { applySnippet("# ", suffix: "", newLineIfNeeded: true) }
                        Button("二级标题  ##") { applySnippet("## ", suffix: "", newLineIfNeeded: true) }
                        Button("三级标题  ###") { applySnippet("### ", suffix: "", newLineIfNeeded: true) }
                    } label: {
                        toolbarChipLabel(text: "H", icon: "chevron.down", smallChevron: true)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("插入标题")

                    toolbarIconButton("bold", help: "加粗 (**文字**)") {
                        applySnippet("**", suffix: "**", placeholder: "加粗文字")
                    }
                    toolbarIconButton("italic", help: "斜体 (*文字*)") {
                        applySnippet("*", suffix: "*", placeholder: "斜体文字")
                    }
                    toolbarIconButton("strikethrough", help: "删除线 (~~文字~~)") {
                        applySnippet("~~", suffix: "~~", placeholder: "删除文字")
                    }
                    toolbarIconButton("chevron.left.forwardslash.chevron.right", help: "行内代码 (`code`)") {
                        applySnippet("`", suffix: "`", placeholder: "code")
                    }

                    toolbarDivider

                    toolbarIconButton("list.bullet", help: "无序列表 (- )") {
                        applySnippet("- ", suffix: "", placeholder: "列表项", newLineIfNeeded: true)
                    }
                    toolbarIconButton("list.number", help: "有序列表 (1. )") {
                        applySnippet("1. ", suffix: "", placeholder: "列表项", newLineIfNeeded: true)
                    }
                    toolbarIconButton("checkmark.square", help: "任务列表 (- [ ] )") {
                        applySnippet("- [ ] ", suffix: "", placeholder: "待办事项", newLineIfNeeded: true)
                    }

                    toolbarDivider

                    toolbarIconButton("text.quote", help: "引用块 (> )") {
                        applySnippet("> ", suffix: "", placeholder: "引用内容", newLineIfNeeded: true)
                    }
                    toolbarIconButton("curlybraces", help: "代码块 (```)") {
                        applyBlockTemplate("```swift\n// 在此输入代码\n```")
                    }
                    toolbarIconButton("tablecells", help: "插入 Markdown 表格") {
                        applyBlockTemplate("| 项目 | 内容 |\n| --- | --- |\n| 示例 | 说明 |")
                    }
                    toolbarIconButton("minus", help: "分割线 (---)") {
                        applyBlockTemplate("---")
                    }
                    toolbarIconButton("link", help: "链接 ([名称](url))") {
                        applySnippet("[", suffix: "](https://)", placeholder: "链接名称")
                    }
                }
            }

            Spacer(minLength: 6)

            if activeEdit != nil && !isSourceMode {
                Button {
                    activeEdit = nil
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                        Text("渲染")
                            .font(.app(10.5, .bold))
                    }
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 8)
                    .frame(height: 25)
                    .background(Capsule().fill(Palette.accentSoft))
                }
                .buttonStyle(.plain)
                .help("完成当前段落修改并立即渲染 (Esc)")
            }

            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isSourceMode.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isSourceMode ? "eye" : "doc.plaintext")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(isSourceMode ? "即时预览" : "源码")
                        .font(.app(11, .semibold))
                }
                .foregroundStyle(isSourceMode ? Color.white : Palette.inkSecondary)
                .padding(.horizontal, 9)
                .frame(height: 25)
                .background(
                    Capsule().fill(isSourceMode ? Palette.accent : Palette.card)
                )
                .overlay(
                    Capsule().stroke(isSourceMode ? Color.clear : Palette.line, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("/", modifiers: [.command])
            .help("在「单栏即时预览（点击即可编辑）」与「Markdown 源码」间切换 (⌘/)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Palette.cardSoft.opacity(0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Palette.line.opacity(0.7), lineWidth: 1)
        )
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
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.clear))
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func toolbarChipLabel(text: String, icon: String, smallChevron: Bool) -> some View {
        HStack(spacing: 2) {
            Text(text)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
            Image(systemName: icon)
                .font(.system(size: smallChevron ? 7.5 : 10, weight: .bold))
        }
        .foregroundStyle(Palette.inkSecondary)
        .padding(.horizontal, 6)
        .frame(height: 24)
        .contentShape(RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Mode 1: Typora-style Single-Column Live Preview + Direct Click-to-Edit

    private var livePreviewCanvas: some View {
        let blocks = MarkdownParser.parse(text)

        return VStack(alignment: .leading, spacing: 6) {
            if blocks.isEmpty && activeEdit == nil {
                emptyCanvasPrompt
            } else if let edit = activeEdit {
                let before = blocks.filter { $0.lineRange.upperBound <= edit.lineRange.lowerBound }
                let after = blocks.filter { $0.lineRange.lowerBound >= edit.lineRange.upperBound }

                ForEach(before) { block in
                    renderedBlockView(block)
                }

                inlineEditorCard(edit)

                ForEach(after) { block in
                    renderedBlockView(block)
                }
            } else {
                ForEach(blocks) { block in
                    renderedBlockView(block)
                }
            }

            // Bottom clickable continuation zone (just like clicking the blank space at the bottom of Typora)
            bottomContinuationZone(blocks: blocks)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var emptyCanvasPrompt: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("点击此处直接书写（支持 Markdown 即时渲染）…")
                .font(.app(14, .regular))
                .foregroundStyle(Palette.inkTertiary)
            Text("试试输入 # 标题、**加粗**、- [ ] 待办、> 引用、```代码块 或 #标签")
                .font(.app(12, .regular))
                .foregroundStyle(Palette.inkTertiary.opacity(0.78))
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isDisabled else { return }
            startEditing(lineRange: 0..<1, initialText: text, kind: .paragraph(text: ""))
        }
    }

    private func bottomContinuationZone(blocks: [MarkdownBlock]) -> some View {
        let lineCount = text.isEmpty ? 0 : text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").count

        return HStack(spacing: 5) {
            if !isDisabled && !blocks.isEmpty && activeEdit == nil {
                Image(systemName: "plus")
                    .font(.system(size: 9.5, weight: .semibold))
                Text("点击空白处继续书写…")
                    .font(.app(11.5, .regular))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Palette.inkTertiary.opacity(0.6))
        .padding(.top, 8)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isDisabled else { return }
            if activeEdit != nil {
                // First click outside commits the active block into rendered preview
                activeEdit = nil
            } else {
                // Clicking empty bottom starts appending a new paragraph right at the end
                if text.isEmpty {
                    startEditing(lineRange: 0..<1, initialText: "", kind: .paragraph(text: ""))
                } else if text.hasSuffix("\n") {
                    let idx = max(0, lineCount - 1)
                    startEditing(lineRange: idx..<lineCount, initialText: "", kind: .paragraph(text: ""))
                } else {
                    text += "\n\n"
                    let updatedCount = text.components(separatedBy: "\n").count
                    let idx = max(0, updatedCount - 1)
                    startEditing(lineRange: idx..<updatedCount, initialText: "", kind: .paragraph(text: ""))
                }
            }
        }
    }

    private func inlineEditorCard(_ edit: ActiveBlockEdit) -> some View {
        AutoSizingMarkdownTextView(
            text: Binding(
                get: { activeEdit?.draft ?? edit.draft },
                set: { newDraft in
                    guard var current = activeEdit else { return }
                    guard current.draft != newDraft else { return }
                    let result = MarkdownParser.replaceLines(
                        in: text,
                        range: current.lineRange,
                        with: newDraft
                    )
                    current.draft = newDraft
                    current.lineRange = result.newRange
                    activeEdit = current
                    if text != result.updatedMarkdown {
                        text = result.updatedMarkdown
                    }
                }
            ),
            fontSize: edit.fontSize,
            isBold: edit.isBold,
            isMonospaced: edit.isMonospaced,
            focusToken: edit.sessionID,
            onCommit: {
                activeEdit = nil
            }
        )
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(edit.isMonospaced ? Palette.cardSoft : Palette.accentFaint.opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Palette.accent.opacity(0.38), lineWidth: 1.2)
        )
    }

    // MARK: - Rendered Markdown Block Views

    @ViewBuilder
    private func renderedBlockView(_ block: MarkdownBlock) -> some View {
        switch block.kind {
        case .blank:
            Spacer()
                .frame(height: 6)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    activateBlockForEditing(block)
                }

        case .heading(let level, let headingText):
            headingView(level: level, content: headingText, block: block)

        case .paragraph(let paragraphText):
            inlineMarkdownText(paragraphText, size: 14, weight: .regular, color: Palette.ink)
                .lineSpacing(5)
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    activateBlockForEditing(block)
                }

        case .blockquote(let quoteLines):
            HStack(alignment: .top, spacing: 11) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Palette.accent)
                    .frame(width: 3.5)

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(quoteLines.enumerated()), id: \.offset) { _, line in
                        inlineMarkdownText(line.isEmpty ? " " : line, size: 13.5, weight: .regular, color: Palette.inkSecondary)
                            .lineSpacing(4)
                    }
                }
                .padding(.vertical, 2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Palette.accentFaint.opacity(0.8))
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .onTapGesture {
                activateBlockForEditing(block)
            }

        case .taskItem(let indent, let isChecked, let itemText):
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Button {
                    guard !isDisabled else { return }
                    text = MarkdownParser.toggleTaskCheckbox(in: text, atLine: block.lineRange.lowerBound)
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .stroke(isChecked ? Palette.accent : Palette.lineStrong, lineWidth: 1.5)
                        if isChecked {
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(Palette.accent)
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color.white)
                        }
                    }
                    .frame(width: 16, height: 16)
                    .offset(y: 2)
                }
                .buttonStyle(.plain)

                inlineMarkdownText(
                    itemText.isEmpty ? " " : itemText,
                    size: 14,
                    weight: .regular,
                    color: isChecked ? Palette.inkTertiary : Palette.ink,
                    strikethrough: isChecked
                )
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    activateBlockForEditing(block)
                }
            }
            .padding(.leading, CGFloat(indent) * 18)
            .padding(.vertical, 2)

        case .bulletItem(let indent, let itemText):
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Circle()
                    .fill(Palette.accent)
                    .frame(width: 5.5, height: 5.5)
                    .offset(y: -1)

                inlineMarkdownText(itemText.isEmpty ? " " : itemText, size: 14, weight: .regular, color: Palette.ink)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, CGFloat(indent) * 18 + 4)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .onTapGesture {
                activateBlockForEditing(block)
            }

        case .orderedItem(let indent, let number, let itemText):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("\(number).")
                    .font(.number(13.5, .bold))
                    .foregroundStyle(Palette.accentStrong)

                inlineMarkdownText(itemText.isEmpty ? " " : itemText, size: 14, weight: .regular, color: Palette.ink)
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, CGFloat(indent) * 18 + 2)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .onTapGesture {
                activateBlockForEditing(block)
            }

        case .codeBlock(let language, let code):
            codeBlockView(language: language, code: code, block: block)

        case .table(let headers, let rows):
            tableView(headers: headers, rows: rows, block: block)

        case .thematicBreak:
            HStack(spacing: 10) {
                Rectangle()
                    .fill(Palette.line)
                    .frame(height: 1)
                Image(systemName: "leaf.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Palette.accent.opacity(0.45))
                Rectangle()
                    .fill(Palette.line)
                    .frame(height: 1)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .onTapGesture {
                activateBlockForEditing(block)
            }
        }
    }

    private func headingView(level: Int, content: String, block: MarkdownBlock) -> some View {
        let size: CGFloat = {
            switch level {
            case 1: return 22
            case 2: return 18.5
            case 3: return 16
            case 4: return 14.5
            default: return 13.5
            }
        }()
        let color: Color = level <= 3 ? Palette.ink : Palette.accentStrong

        return VStack(alignment: .leading, spacing: 5) {
            inlineMarkdownText(content.isEmpty ? "标题" : content, size: size, weight: .bold, color: color)
                .frame(maxWidth: .infinity, alignment: .leading)
            if level <= 2 {
                Rectangle()
                    .fill(Palette.line.opacity(0.75))
                    .frame(height: 1)
            }
        }
        .padding(.top, level == 1 ? 8 : 5)
        .padding(.bottom, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            activateBlockForEditing(block)
        }
    }

    private func codeBlockView(language: String, code: String, block: MarkdownBlock) -> some View {
        let copied = (copiedBlockLine == block.lineRange.lowerBound)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(language.isEmpty ? "CODE" : language.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Palette.inkTertiary)

                Spacer()

                if !isDisabled {
                    Button {
                        activateBlockForEditing(block)
                    } label: {
                        Text("编辑")
                            .font(.app(10.5, .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copiedBlockLine = block.lineRange.lowerBound
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if copiedBlockLine == block.lineRange.lowerBound {
                            copiedBlockLine = nil
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(copied ? "已复制" : "复制")
                            .font(.app(10.5, .semibold))
                    }
                    .foregroundStyle(copied ? Palette.accentStrong : Palette.inkSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Palette.line.opacity(0.32))

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code.isEmpty ? " " : code)
                    .font(.system(size: 12.5, weight: .regular, design: .monospaced))
                    .foregroundStyle(Palette.ink)
                    .lineSpacing(3.5)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                activateBlockForEditing(block)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Palette.cardSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Palette.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.vertical, 3)
    }

    private func tableView(headers: [String], rows: [[String]], block: MarkdownBlock) -> some View {
        let colCount = max(headers.count, rows.map(\.count).max() ?? 0)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<colCount, id: \.self) { col in
                    let cell = col < headers.count ? headers[col] : ""
                    inlineMarkdownText(cell, size: 12.5, weight: .bold, color: Palette.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(Palette.cardSoft)

            ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                Divider().overlay(Palette.line)
                HStack(spacing: 0) {
                    ForEach(0..<colCount, id: \.self) { col in
                        let cell = col < row.count ? row[col] : ""
                        inlineMarkdownText(cell, size: 12.5, weight: .regular, color: Palette.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .background(rIdx.isMultiple(of: 2) ? Color.clear : Palette.cardSoft.opacity(0.35))
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .padding(.vertical, 4)
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture {
            activateBlockForEditing(block)
        }
    }

    // MARK: - Inline Markdown Text Renderer

    @ViewBuilder
    private func inlineMarkdownText(
        _ raw: String,
        size: CGFloat,
        weight: Font.Weight,
        color: Color,
        strikethrough: Bool = false
    ) -> some View {
        // Pre-convert ==highlight== into bold/styled representation supported by AttributedString
        let prepared = preprocessHighlights(raw)
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = buildInlineAttributedString(from: prepared, options: options, size: size, strikethrough: strikethrough) {
            Text(attributed)
                .font(.app(size, weight))
                .foregroundStyle(color)
        } else {
            Text(raw)
                .font(.app(size, weight))
                .strikethrough(strikethrough, color: Palette.inkTertiary)
                .foregroundStyle(color)
        }
    }

    private func buildInlineAttributedString(
        from prepared: String,
        options: AttributedString.MarkdownParsingOptions,
        size: CGFloat,
        strikethrough: Bool
    ) -> AttributedString? {
        guard var attributed = try? AttributedString(markdown: prepared, options: options) else {
            return nil
        }
        for run in attributed.runs {
            let range = run.range
            if run.inlinePresentationIntent?.contains(.code) == true {
                attributed[range].font = .system(size: max(11, size - 1), weight: .semibold, design: .monospaced)
                attributed[range].foregroundColor = Palette.accentStrong
                attributed[range].backgroundColor = Palette.accentSoft.opacity(0.75)
            } else if run.link != nil {
                attributed[range].foregroundColor = Palette.accent
                attributed[range].underlineStyle = .single
            }
            if strikethrough {
                attributed[range].strikethroughStyle = .single
            }
        }
        return attributed
    }

    private func preprocessHighlights(_ input: String) -> String {
        guard input.contains("==") else { return input }
        guard let regex = try? NSRegularExpression(pattern: #"==([^=\n]+)=="#) else { return input }
        return regex.stringByReplacingMatches(
            in: input,
            range: NSRange(input.startIndex..., in: input),
            withTemplate: "**$1**"
        )
    }

    // MARK: - Mode 2: Full Raw Markdown Source Editor

    private var sourceModeEditor: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("输入 Markdown 源码…（按 ⌘/ 切回单栏即时渲染模式）")
                    .font(.system(size: 13.5, design: .monospaced))
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.top, 10)
                    .padding(.leading, 12)
                    .allowsHitTesting(false)
            }

            TextEditor(text: $text)
                .font(.system(size: 13.5, weight: .regular, design: .monospaced))
                .foregroundStyle(Palette.ink)
                .lineSpacing(5)
                .scrollContentBackground(.hidden)
                .disabled(isDisabled)
                .padding(8)
                .frame(minHeight: 300)
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Palette.cardSoft.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Palette.line, lineWidth: 1)
        )
    }

    // MARK: - Editing & Toolbar Actions

    private func activateBlockForEditing(_ block: MarkdownBlock) {
        guard !isDisabled else { return }
        startEditing(lineRange: block.lineRange, initialText: block.rawText, kind: block.kind)
    }

    private func startEditing(lineRange: Range<Int>, initialText: String, kind: MarkdownBlockKind) {
        let style = styleForKind(kind)
        activeEdit = ActiveBlockEdit(
            sessionID: UUID(),
            lineRange: lineRange,
            draft: initialText,
            isMonospaced: style.mono,
            fontSize: style.size,
            isBold: style.bold
        )
    }

    private func styleForKind(_ kind: MarkdownBlockKind) -> (size: CGFloat, bold: Bool, mono: Bool) {
        switch kind {
        case .heading(let level, _):
            let s: CGFloat = level == 1 ? 20 : (level == 2 ? 17.5 : 15.5)
            return (s, true, false)
        case .codeBlock, .table:
            return (12.5, false, true)
        default:
            return (14, false, false)
        }
    }

    private func applySnippet(
        _ prefix: String,
        suffix: String,
        placeholder: String = "",
        newLineIfNeeded: Bool = false
    ) {
        let piece = "\(prefix)\(placeholder)\(suffix)"
        if var edit = activeEdit, !isSourceMode {
            let needsBreak = newLineIfNeeded && !edit.draft.isEmpty && !edit.draft.hasSuffix("\n")
            let updatedDraft = edit.draft + (needsBreak ? "\n" : "") + piece
            let result = MarkdownParser.replaceLines(in: text, range: edit.lineRange, with: updatedDraft)
            edit.draft = updatedDraft
            edit.lineRange = result.newRange
            activeEdit = edit
            text = result.updatedMarkdown
        } else {
            let needsBreak = newLineIfNeeded && !text.isEmpty && !text.hasSuffix("\n")
            text += (needsBreak ? "\n" : "") + piece
            if !isSourceMode {
                let lines = text.components(separatedBy: "\n")
                let idx = max(0, lines.count - 1)
                startEditing(lineRange: idx..<lines.count, initialText: lines[idx], kind: .paragraph(text: lines[idx]))
            }
        }
    }

    private func applyBlockTemplate(_ template: String) {
        if !text.isEmpty && !text.hasSuffix("\n") {
            text += "\n\n" + template
        } else if !text.isEmpty && !text.hasSuffix("\n\n") {
            text += "\n" + template
        } else {
            text += template
        }
        activeEdit = nil
    }
}

// MARK: - Auto-sizing AppKit NSTextView for In-Place Block Editing

/// Native NSTextView without an inner scrollbar that expands automatically with
/// its lines, supports Chinese IME cleanly, continues Markdown lists on Return,
/// and exits back to rendered preview on Escape.
private struct AutoSizingMarkdownTextView: NSViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat
    var isBold: Bool
    var isMonospaced: Bool
    var focusToken: UUID
    var onCommit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> MarkdownBlockContainerView {
        let container = MarkdownBlockContainerView()
        let textView = container.textView
        textView.delegate = context.coordinator
        textView.onEscape = onCommit
        applyAppearance(to: textView)
        textView.string = text
        container.recalculateHeight()

        context.coordinator.lastFocusToken = focusToken
        DispatchQueue.main.async {
            guard let window = textView.window else { return }
            window.makeFirstResponder(textView)
            let end = (textView.string as NSString).length
            textView.setSelectedRange(NSRange(location: end, length: 0))
        }
        return container
    }

    func updateNSView(_ nsView: MarkdownBlockContainerView, context: Context) {
        context.coordinator.parent = self
        let textView = nsView.textView
        textView.onEscape = onCommit
        applyAppearance(to: textView)

        if !textView.hasMarkedText() && textView.string != text {
            let selected = textView.selectedRange()
            textView.string = text
            let len = (text as NSString).length
            textView.setSelectedRange(NSRange(location: min(selected.location, len), length: 0))
            nsView.recalculateHeight()
        }

        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async {
                guard let window = textView.window else { return }
                window.makeFirstResponder(textView)
                let end = (textView.string as NSString).length
                textView.setSelectedRange(NSRange(location: end, length: 0))
            }
        }
    }

    private func applyAppearance(to textView: NSTextView) {
        let weight: NSFont.Weight = isBold ? .bold : .regular
        let font: NSFont
        if isMonospaced {
            font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: weight)
        } else if let desc = NSFont.systemFont(ofSize: fontSize, weight: weight).fontDescriptor.withDesign(.rounded),
                  let rounded = NSFont(descriptor: desc, size: fontSize) {
            font = rounded
        } else {
            font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        }
        textView.font = font
        textView.textColor = .labelColor
        textView.insertionPointColor = NSColor(hex: 0x2F6B4B)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: AutoSizingMarkdownTextView
        var lastFocusToken: UUID?

        init(_ parent: AutoSizingMarkdownTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? SmartMarkdownNSTextView else { return }
            (tv.superview as? MarkdownBlockContainerView)?.recalculateHeight()
            guard !tv.hasMarkedText() else { return }
            if parent.text != tv.string {
                parent.text = tv.string
            }
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCommit()
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)),
               !parent.isMonospaced,
               let smart = textView as? SmartMarkdownNSTextView,
               smart.handleSmartMarkdownReturn() {
                (smart.superview as? MarkdownBlockContainerView)?.recalculateHeight()
                if parent.text != smart.string {
                    parent.text = smart.string
                }
                return true
            }
            return false
        }
    }
}

private final class SmartMarkdownNSTextView: NSTextView {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    /// Typora-like smart Return: continues `- [ ] `, `- `, `* `, `> `, or `1. `
    /// on the next line, or clears an empty list prefix if Return is pressed twice.
    func handleSmartMarkdownReturn() -> Bool {
        let ns = string as NSString
        let sel = selectedRange()
        guard sel.length == 0 else { return false }
        let lineRange = ns.lineRange(for: NSRange(location: sel.location, length: 0))
        let currentLine = ns.substring(with: lineRange).replacingOccurrences(of: "\n", with: "")
        let leadingSpaces = String(currentLine.prefix(while: { $0 == " " }))
        let trimmed = String(currentLine.dropFirst(leadingSpaces.count))

        let prefixes = ["- [ ] ", "- [x] ", "- [X] ", "- ", "* ", "+ ", "> "]
        for prefix in prefixes where trimmed.hasPrefix(prefix) {
            let contentAfter = trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            if contentAfter.isEmpty {
                // Empty list item + Return -> exit list cleanly
                let replaceRange = NSRange(location: lineRange.location, length: (currentLine as NSString).length)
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

        // Ordered list: 1. -> 2.
        let digits = trimmed.prefix(while: \.isNumber)
        if !digits.isEmpty, let num = Int(digits), trimmed.dropFirst(digits.count).hasPrefix(". ") {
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
}

private final class MarkdownBlockContainerView: NSView {
    let textView: SmartMarkdownNSTextView
    private var currentHeight: CGFloat = 28

    override init(frame frameRect: NSRect) {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let textContainer = NSTextContainer(size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        textContainer.lineFragmentPadding = 2
        layoutManager.addTextContainer(textContainer)

        textView = SmartMarkdownNSTextView(frame: .zero, textContainer: textContainer)
        super.init(frame: frameRect)

        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 0, height: 2)

        addSubview(textView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        if textView.frame.width != bounds.width {
            textView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, currentHeight))
            recalculateHeight()
        }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: max(26, currentHeight))
    }

    func recalculateHeight() {
        guard let lm = textView.layoutManager, let tc = textView.textContainer else { return }
        lm.ensureLayout(for: tc)
        var used = lm.usedRect(for: tc).height + textView.textContainerInset.height * 2 + 4
        if textView.string.hasSuffix("\n") || textView.string.isEmpty {
            let lineH = (textView.font.map { lm.defaultLineHeight(for: $0) }) ?? 20
            if textView.string.hasSuffix("\n") {
                used += lineH
            }
            used = max(used, lineH + 6)
        }
        let rounded = ceil(max(26, used))
        textView.frame.size = NSSize(width: max(100, bounds.width), height: rounded)
        if abs(rounded - currentHeight) > 0.5 {
            currentHeight = rounded
            invalidateIntrinsicContentSize()
        }
    }
}
