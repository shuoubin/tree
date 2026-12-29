import Foundation

// MARK: - Block AST for Typora-style single-column live preview & editing

public enum MarkdownBlockKind: Equatable, Sendable {
    case heading(level: Int, text: String)
    case codeBlock(language: String, code: String)
    case blockquote(lines: [String])
    case taskItem(indent: Int, isChecked: Bool, text: String)
    case bulletItem(indent: Int, text: String)
    case orderedItem(indent: Int, number: String, text: String)
    case table(headers: [String], rows: [[String]])
    case thematicBreak
    case paragraph(text: String)
    case blank
}

public struct MarkdownBlock: Identifiable, Equatable, Sendable {
    /// Line range `[startLine, endLine)` in the `\n`-split document.
    public let lineRange: Range<Int>
    public let rawText: String
    public let kind: MarkdownBlockKind

    public var id: Int { lineRange.lowerBound }

    public init(lineRange: Range<Int>, rawText: String, kind: MarkdownBlockKind) {
        self.lineRange = lineRange
        self.rawText = rawText
        self.kind = kind
    }
}

public enum MarkdownParser {
    /// Parses a Markdown document into line-mapped blocks so each rendered block
    /// can be clicked to edit in place or toggled (e.g. task checkboxes) without
    /// losing any original whitespace or formatting.
    public static func parse(_ markdown: String) -> [MarkdownBlock] {
        guard !markdown.isEmpty else { return [] }
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // 1. Blank line(s)
            if trimmed.isEmpty {
                var j = i + 1
                while j < lines.count && lines[j].trimmingCharacters(in: .whitespaces).isEmpty {
                    j += 1
                }
                let raw = lines[i..<j].joined(separator: "\n")
                blocks.append(MarkdownBlock(lineRange: i..<j, rawText: raw, kind: .blank))
                i = j
                continue
            }

            // 2. Fenced code block (``` or ~~~)
            if let fence = parseFenceOpening(trimmed) {
                var j = i + 1
                var closed = false
                while j < lines.count {
                    let candidate = lines[j].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix(fence.marker) && candidate.dropFirst(fence.marker.count).trimmingCharacters(in: .whitespaces).isEmpty {
                        closed = true
                        j += 1
                        break
                    }
                    j += 1
                }
                let codeEnd = closed ? (j - 1) : j
                let codeBody = (i + 1 < codeEnd) ? lines[(i + 1)..<codeEnd].joined(separator: "\n") : ""
                let raw = lines[i..<j].joined(separator: "\n")
                blocks.append(MarkdownBlock(
                    lineRange: i..<j,
                    rawText: raw,
                    kind: .codeBlock(language: fence.language, code: codeBody)
                ))
                i = j
                continue
            }

            // 3. Heading (# .. ######)
            if let heading = parseHeading(trimmed) {
                blocks.append(MarkdownBlock(
                    lineRange: i..<(i + 1),
                    rawText: line,
                    kind: .heading(level: heading.level, text: heading.text)
                ))
                i += 1
                continue
            }

            // 4. Thematic break (---, ***, ___)
            if isThematicBreak(trimmed) {
                blocks.append(MarkdownBlock(
                    lineRange: i..<(i + 1),
                    rawText: line,
                    kind: .thematicBreak
                ))
                i += 1
                continue
            }

            // 5. Table (header row | ... | followed by separator | --- |)
            if isTableRow(trimmed),
               i + 1 < lines.count,
               isTableSeparatorRow(lines[i + 1].trimmingCharacters(in: .whitespaces)) {
                let headers = splitTableCells(trimmed)
                var rows: [[String]] = []
                var j = i + 2
                while j < lines.count {
                    let rowTrim = lines[j].trimmingCharacters(in: .whitespaces)
                    guard !rowTrim.isEmpty && isTableRow(rowTrim) else { break }
                    if !isTableSeparatorRow(rowTrim) {
                        rows.append(splitTableCells(rowTrim))
                    }
                    j += 1
                }
                let raw = lines[i..<j].joined(separator: "\n")
                blocks.append(MarkdownBlock(
                    lineRange: i..<j,
                    rawText: raw,
                    kind: .table(headers: headers, rows: rows)
                ))
                i = j
                continue
            }

            // 6. Blockquote (> ...)
            if let firstQuote = parseQuoteLine(trimmed) {
                var quoteLines = [firstQuote]
                var j = i + 1
                while j < lines.count {
                    let nextTrim = lines[j].trimmingCharacters(in: .whitespaces)
                    guard let q = parseQuoteLine(nextTrim) else { break }
                    quoteLines.append(q)
                    j += 1
                }
                let raw = lines[i..<j].joined(separator: "\n")
                blocks.append(MarkdownBlock(
                    lineRange: i..<j,
                    rawText: raw,
                    kind: .blockquote(lines: quoteLines)
                ))
                i = j
                continue
            }

            // 7. Task item (- [ ] / - [x])
            if let task = parseTaskItem(line) {
                blocks.append(MarkdownBlock(
                    lineRange: i..<(i + 1),
                    rawText: line,
                    kind: .taskItem(indent: task.indent, isChecked: task.isChecked, text: task.text)
                ))
                i += 1
                continue
            }

            // 8. Unordered bullet item (- / * / +)
            if let bullet = parseBulletItem(line) {
                blocks.append(MarkdownBlock(
                    lineRange: i..<(i + 1),
                    rawText: line,
                    kind: .bulletItem(indent: bullet.indent, text: bullet.text)
                ))
                i += 1
                continue
            }

            // 9. Ordered list item (1. ...)
            if let ordered = parseOrderedItem(line) {
                blocks.append(MarkdownBlock(
                    lineRange: i..<(i + 1),
                    rawText: line,
                    kind: .orderedItem(indent: ordered.indent, number: ordered.number, text: ordered.text)
                ))
                i += 1
                continue
            }

            // 10. Paragraph (collect contiguous plain lines until a structural block starts)
            var j = i + 1
            while j < lines.count {
                let nextLine = lines[j]
                let nextTrim = nextLine.trimmingCharacters(in: .whitespaces)
                if nextTrim.isEmpty
                    || parseFenceOpening(nextTrim) != nil
                    || parseHeading(nextTrim) != nil
                    || isThematicBreak(nextTrim)
                    || parseQuoteLine(nextTrim) != nil
                    || parseTaskItem(nextLine) != nil
                    || parseBulletItem(nextLine) != nil
                    || parseOrderedItem(nextLine) != nil
                    || (isTableRow(nextTrim) && j + 1 < lines.count && isTableSeparatorRow(lines[j + 1].trimmingCharacters(in: .whitespaces))) {
                    break
                }
                j += 1
            }
            let raw = lines[i..<j].joined(separator: "\n")
            blocks.append(MarkdownBlock(
                lineRange: i..<j,
                rawText: raw,
                kind: .paragraph(text: raw)
            ))
            i = j
        }

        return blocks
    }

    // MARK: - Lossless in-place mutations

    /// Replaces `range` of lines with `replacementText` and returns both the
    /// updated Markdown document and the new line range covering `replacementText`.
    public static func replaceLines(
        in markdown: String,
        range: Range<Int>,
        with replacementText: String
    ) -> (updatedMarkdown: String, newRange: Range<Int>) {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        var lines = normalized.isEmpty ? [""] : normalized.components(separatedBy: "\n")
        let lower = min(max(0, range.lowerBound), lines.count)
        let upper = min(max(lower, range.upperBound), lines.count)
        let replacementLines = replacementText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
        lines.replaceSubrange(lower..<upper, with: replacementLines)
        let newRange = lower..<(lower + replacementLines.count)
        return (lines.joined(separator: "\n"), newRange)
    }

    /// Toggles `- [ ]` ⇄ `- [x]` on a specific line index directly from preview mode.
    public static func toggleTaskCheckbox(in markdown: String, atLine lineIndex: Int) -> String {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        guard lineIndex >= 0, lineIndex < lines.count else { return markdown }
        let line = lines[lineIndex]
        if let uncheckedRange = line.range(of: "[ ]") {
            lines[lineIndex].replaceSubrange(uncheckedRange, with: "[x]")
        } else if let lowerChecked = line.range(of: "[x]") {
            lines[lineIndex].replaceSubrange(lowerChecked, with: "[ ]")
        } else if let upperChecked = line.range(of: "[X]") {
            lines[lineIndex].replaceSubrange(upperChecked, with: "[ ]")
        }
        return lines.joined(separator: "\n")
    }

    /// Strips Markdown syntax markers (`#`, `**`, `` ` ``, `- [ ]`, `[text](url)`)
    /// so note list titles and snippets read cleanly like Typora / Apple Notes.
    public static func plainPreview(from line: String) -> String {
        var s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }

        // Heading prefix
        if let h = parseHeading(s) {
            s = h.text
        } else if let q = parseQuoteLine(s) {
            s = q
        } else if let t = parseTaskItem(s) {
            s = (t.isChecked ? "☑ " : "☐ ") + t.text
        } else if let b = parseBulletItem(s) {
            s = b.text
        } else if let o = parseOrderedItem(s) {
            s = "\(o.number). \(o.text)"
        }

        // Convert Markdown links [label](url) -> label
        if let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]+\)"#) {
            s = linkRegex.stringByReplacingMatches(
                in: s,
                range: NSRange(s.startIndex..., in: s),
                withTemplate: "$1"
            )
        }

        for token in ["**", "__", "~~", "==", "`"] {
            s = s.replacingOccurrences(of: token, with: "")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Line recognizers

    private static func parseFenceOpening(_ trimmed: String) -> (marker: String, language: String)? {
        for ch: Character in ["`", "~"] {
            if trimmed.hasPrefix(String(repeating: ch, count: 3)) {
                let markerCount = trimmed.prefix(while: { $0 == ch }).count
                let marker = String(repeating: ch, count: markerCount)
                let lang = trimmed.dropFirst(markerCount).trimmingCharacters(in: .whitespaces)
                if ch == "`" && lang.contains("`") { continue }
                return (marker, lang)
            }
        }
        return nil
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        let hashes = trimmed.prefix(while: { $0 == "#" })
        let count = hashes.count
        guard (1...6).contains(count) else { return nil }
        let rest = trimmed.dropFirst(count)
        guard rest.isEmpty || rest.first?.isWhitespace == true else { return nil }
        return (count, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let compact = trimmed.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first else { return false }
        guard first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func parseQuoteLine(_ trimmed: String) -> String? {
        guard trimmed.hasPrefix(">") else { return nil }
        let rest = trimmed.dropFirst()
        if rest.first == " " {
            return String(rest.dropFirst())
        }
        return String(rest)
    }

    private static func leadingIndentCount(_ line: String) -> Int {
        var spaces = 0
        for ch in line {
            if ch == " " { spaces += 1 }
            else if ch == "\t" { spaces += 2 }
            else { break }
        }
        return spaces / 2
    }

    private static func parseTaskItem(_ line: String) -> (indent: Int, isChecked: Bool, text: String)? {
        let indent = leadingIndentCount(line)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for bullet in ["- ", "* ", "+ "] {
            guard trimmed.hasPrefix(bullet) else { continue }
            let afterBullet = trimmed.dropFirst(2)
            if afterBullet.hasPrefix("[ ] ") || afterBullet == "[ ]" {
                let text = String(afterBullet.dropFirst(min(4, afterBullet.count)))
                return (indent, false, text)
            }
            if afterBullet.hasPrefix("[x] ") || afterBullet.hasPrefix("[X] ") || afterBullet == "[x]" || afterBullet == "[X]" {
                let text = String(afterBullet.dropFirst(min(4, afterBullet.count)))
                return (indent, true, text)
            }
        }
        return nil
    }

    private static func parseBulletItem(_ line: String) -> (indent: Int, text: String)? {
        let indent = leadingIndentCount(line)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for bullet in ["- ", "* ", "+ "] {
            if trimmed.hasPrefix(bullet) {
                return (indent, String(trimmed.dropFirst(2)))
            }
        }
        return nil
    }

    private static func parseOrderedItem(_ line: String) -> (indent: Int, number: String, text: String)? {
        let indent = leadingIndentCount(line)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let digits = trimmed.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 4 else { return nil }
        let afterDigits = trimmed.dropFirst(digits.count)
        guard afterDigits.hasPrefix(". ") || afterDigits.hasPrefix(") ") else { return nil }
        return (indent, String(digits), String(afterDigits.dropFirst(2)))
    }

    private static func isTableRow(_ trimmed: String) -> Bool {
        trimmed.contains("|") && trimmed.filter({ $0 == "|" }).count >= 2
    }

    private static func isTableSeparatorRow(_ trimmed: String) -> Bool {
        guard isTableRow(trimmed) else { return false }
        let cells = splitTableCells(trimmed)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let clean = cell.trimmingCharacters(in: .whitespaces)
            guard !clean.isEmpty, clean.contains("-") else { return false }
            return clean.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }

    private static func splitTableCells(_ trimmed: String) -> [String] {
        var working = trimmed
        if working.hasPrefix("|") { working.removeFirst() }
        if working.hasSuffix("|") { working.removeLast() }
        return working.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
