import Foundation
import PDFKit

// MARK: - Local Asset Storage, Native PDF/Markdown RAG Chunker & RSS/GitHub Feed

public enum LocalFileVault {
    public static let defaultRootDirectory = URL(fileURLWithPath: "/Users/ldh/data/tree_files", isDirectory: true)

    public static func saveNoteAttachment(
        data: Data,
        originalFilename: String,
        rootDirectory: URL = defaultRootDirectory
    ) throws -> NoteAttachment {
        let cleanName = sanitizeFilename(originalFilename.isEmpty ? "image.png" : originalFilename)
        let id = UUID()
        let rel = "attachments/\(id.uuidString)-\(cleanName)"
        let targetURL = rootDirectory.appendingPathComponent(rel)
        try FileManager.default.createDirectory(
            at: targetURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: targetURL, options: .atomic)
        return NoteAttachment(
            id: id,
            filename: cleanName,
            relativePath: rel,
            byteSize: data.count
        )
    }

    public static func resolveURL(relativePath: String, rootDirectory: URL = defaultRootDirectory) -> URL {
        rootDirectory.appendingPathComponent(relativePath)
    }

    public static func deleteRelativeFile(_ relativePath: String, rootDirectory: URL = defaultRootDirectory) {
        let url = resolveURL(relativePath: relativePath, rootDirectory: rootDirectory)
        try? FileManager.default.removeItem(at: url)
    }

    public static func copyKnowledgeSourceFile(
        from sourceURL: URL,
        docID: UUID,
        rootDirectory: URL = defaultRootDirectory
    ) -> String? {
        let cleanName = sanitizeFilename(sourceURL.lastPathComponent)
        let rel = "knowledge/\(docID.uuidString)-\(cleanName)"
        let target = rootDirectory.appendingPathComponent(rel)
        do {
            try FileManager.default.createDirectory(
                at: target.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            try FileManager.default.copyItem(at: sourceURL, to: target)
            return rel
        } catch {
            return nil
        }
    }

    private static func sanitizeFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let filtered = raw.components(separatedBy: invalid).joined(separator: "_")
        return String(filtered.prefix(80))
    }
}

// MARK: - Structure-first Knowledge Chunker & Local Search (LifeOS M05 Hybrid RAG)

public enum KnowledgeRAGService {
    /// Extracts plain/structured text from `.md`, `.txt`, `.json`, `.csv`, or `.pdf` (via native macOS `PDFKit`).
    public static func extractText(from fileURL: URL) throws -> String {
        let ext = fileURL.pathExtension.lowercased()
        if ext == "pdf" {
            guard let pdf = PDFDocument(url: fileURL) else {
                throw NSError(domain: "ShuzhiKnowledge", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法使用 PDFKit 打开该 PDF 文件"])
            }
            var pages: [String] = []
            for pageIndex in 0..<pdf.pageCount {
                if let text = pdf.page(at: pageIndex)?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !text.isEmpty {
                    pages.append("## 第 \(pageIndex + 1) 页\n\(text)")
                }
            }
            if pages.isEmpty {
                throw NSError(domain: "ShuzhiKnowledge", code: 2, userInfo: [NSLocalizedDescriptionKey: "该 PDF 未包含可提取文本层"])
            }
            return pages.joined(separator: "\n\n")
        }

        if let utf8 = try? String(contentsOf: fileURL, encoding: .utf8) {
            return utf8
        }
        return try String(contentsOf: fileURL, encoding: .isoLatin1)
    }

    /// Splits Markdown / plain text along section headings first, then splits oversized
    /// sections into ~450-character semantic paragraphs with zero unnecessary overlap.
    public static func chunkDocument(title: String, content: String, maxCharsPerChunk: Int = 520) -> [KnowledgeChunk] {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var headingStack: [(level: Int, title: String)] = []
        var currentParagraphs: [String] = []
        var chunks: [KnowledgeChunk] = []
        var orderCounter = 0

        func currentHeadingPath() -> String {
            if headingStack.isEmpty { return title }
            return ([title] + headingStack.map(\.title)).joined(separator: " › ")
        }

        func flushSection() {
            let joined = currentParagraphs
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            currentParagraphs.removeAll(keepingCapacity: true)
            guard !joined.isEmpty else { return }

            let path = currentHeadingPath()
            if joined.count <= maxCharsPerChunk {
                chunks.append(KnowledgeChunk(order: orderCounter, headingPath: path, content: joined))
                orderCounter += 1
                return
            }

            // Split long section on paragraph / sentence boundaries
            var buffer = ""
            for line in joined.components(separatedBy: "\n") {
                if !buffer.isEmpty && (buffer.count + line.count + 1) > maxCharsPerChunk {
                    chunks.append(KnowledgeChunk(order: orderCounter, headingPath: path, content: buffer))
                    orderCounter += 1
                    buffer = line
                } else {
                    buffer = buffer.isEmpty ? line : (buffer + "\n" + line)
                }
            }
            if !buffer.isEmpty {
                chunks.append(KnowledgeChunk(order: orderCounter, headingPath: path, content: buffer))
                orderCounter += 1
            }
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let hashes = trimmed.prefix(while: { $0 == "#" })
            if (1...4).contains(hashes.count),
               trimmed.dropFirst(hashes.count).first == " " {
                flushSection()
                let level = hashes.count
                let hTitle = trimmed.dropFirst(level).trimmingCharacters(in: .whitespaces)
                while let last = headingStack.last, last.level >= level {
                    headingStack.removeLast()
                }
                if !hTitle.isEmpty {
                    headingStack.append((level, hTitle))
                }
            } else {
                currentParagraphs.append(rawLine)
            }
        }
        flushSection()
        return chunks
    }

    /// Searches indexed chunks with permission/space filtering and multi-term scoring.
    public static func search(
        query: String,
        spaces: [KnowledgeSpace],
        documents: [KnowledgeDocument],
        filterSpaceID: UUID? = nil,
        agentID: String? = nil,
        limit: Int = 12
    ) -> [KnowledgeSearchHit] {
        let terms = query
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !terms.isEmpty else { return [] }

        let spaceMap = Dictionary(uniqueKeysWithValues: spaces.map { ($0.id, $0) })
        var hits: [KnowledgeSearchHit] = []

        for doc in documents where doc.status == .ready {
            if let filterSpaceID, doc.spaceID != filterSpaceID { continue }
            guard let space = spaceMap[doc.spaceID] else { continue }
            if let agentID, !space.allowedAgentIDs.contains(agentID) {
                continue
            }

            for chunk in doc.chunks {
                let hay = (doc.title + " " + chunk.headingPath + " " + chunk.content).lowercased()
                var score: Double = 0
                for term in terms {
                    if hay.contains(term) {
                        score += 1.0
                        if chunk.headingPath.lowercased().contains(term) {
                            score += 0.6
                        }
                        if doc.title.lowercased().contains(term) {
                            score += 0.5
                        }
                    }
                }
                if score > 0 {
                    hits.append(KnowledgeSearchHit(
                        id: chunk.id,
                        documentID: doc.id,
                        documentTitle: doc.title,
                        spaceName: space.name,
                        headingPath: chunk.headingPath,
                        snippet: makeSnippet(from: chunk.content, terms: terms),
                        score: score
                    ))
                }
            }
        }

        return hits
            .sorted { $0.score > $1.score }
            .prefix(limit)
            .map { $0 }
    }

    private static func makeSnippet(from content: String, terms: [String]) -> String {
        let flat = content.replacingOccurrences(of: "\n", with: " ")
        let lower = flat.lowercased()
        if let firstTerm = terms.first(where: { lower.contains($0) }),
           let range = lower.range(of: firstTerm) {
            let center = lower.distance(from: lower.startIndex, to: range.lowerBound)
            let startOffset = max(0, center - 28)
            let startIdx = flat.index(flat.startIndex, offsetBy: min(startOffset, flat.count))
            let endIdx = flat.index(startIdx, offsetBy: min(120, flat.distance(from: startIdx, to: flat.endIndex)))
            let prefix = startOffset > 0 ? "…" : ""
            return prefix + String(flat[startIdx..<endIdx])
        }
        return String(flat.prefix(120))
    }
}

// MARK: - RSS Feed & GitHub Trending Service (LifeOS M07)

public enum FeedFetchService {
    public static func curatedStarterArticles(at date: Date = Date()) -> [NewsArticleItem] {
        [
            NewsArticleItem(
                title: "构建可控的个人 AI Agent：工具权限网关与 Proposal 确认机制",
                summary: "探讨如何将读操作与写操作分离，使个人助手在给出排期与整理建议时不越权覆盖原始数据。",
                source: "AI Architecture Digest",
                url: "https://modelcontextprotocol.io",
                publishedLabel: "精选",
                topicName: "AI Agent",
                whyRelevant: "AI 推荐：与你正在使用的受控 Agent 提案与知识空间架构一致。",
                fetchedAt: date
            ),
            NewsArticleItem(
                title: "PostgreSQL pg_trgm 与混合检索在本地知识库中的实践",
                summary: "在数万级个人文档分块规模下，使用单机 PostgreSQL 即可兼顾关键词精准召回与极低内存占用。",
                source: "PostgreSQL Weekly",
                url: "https://www.postgresql.org/docs/current/pgtrgm.html",
                publishedLabel: "精选",
                topicName: "C++ & 系统",
                whyRelevant: "AI 推荐：匹配你的本地优先架构与技术学习空间。",
                fetchedAt: date
            ),
            NewsArticleItem(
                title: "城市散步与节律休息：为什么 25–45 分钟专注后离开屏幕更有效",
                summary: "注意力恢复理论（ART）表明，短暂的自然视线切换能显著降低午后精力滑坡。",
                source: "Mind & Focus",
                url: "https://aeon.co",
                publishedLabel: "精选",
                topicName: "心理与专注",
                whyRelevant: "AI 推荐：适合收入「心理成长」或「时间管理」知识空间。",
                fetchedAt: date
            )
        ]
    }

    public static func curatedStarterRepos(at date: Date = Date()) -> [GitHubTrendingRepo] {
        [
            GitHubTrendingRepo(
                fullName: "pgvector/pgvector",
                description: "Open-source vector similarity search for Postgres.",
                language: "C",
                stars: 14800,
                url: "https://github.com/pgvector/pgvector",
                fetchedAt: date
            ),
            GitHubTrendingRepo(
                fullName: "ollama/ollama",
                description: "Get up and running with DeepSeek, Qwen, Llama and other models locally on macOS.",
                language: "Go",
                stars: 118000,
                url: "https://github.com/ollama/ollama",
                fetchedAt: date
            )
        ]
    }

    public static func fetchGitHubTrending(
        language: String? = nil,
        session: URLSession = .shared
    ) async throws -> [GitHubTrendingRepo] {
        let sevenDaysAgo = Calendar(identifier: .gregorian).date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        let since = f.string(from: sevenDaysAgo)

        var query = "created:>\(since)"
        if let language, !language.isEmpty, language != "全部" {
            query += "+language:\(language)"
        }
        guard let encodedQ = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.github.com/search/repositories?q=\(encodedQ)&sort=stars&order=desc&per_page=8") else {
            return []
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Shuzhi-macOS/0.1", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return []
        }

        struct GHResponse: Decodable {
            struct Item: Decodable {
                let full_name: String
                let description: String?
                let language: String?
                let stargazers_count: Int
                let html_url: String
            }
            let items: [Item]
        }

        let decoded = try JSONDecoder().decode(GHResponse.self, from: data)
        let now = Date()
        return decoded.items.map {
            GitHubTrendingRepo(
                fullName: $0.full_name,
                description: $0.description ?? "暂无描述",
                language: $0.language ?? "Other",
                stars: $0.stargazers_count,
                url: $0.html_url,
                fetchedAt: now
            )
        }
    }

    public static func fetchRSSArticles(
        for topics: [FeedTopic],
        session: URLSession = .shared
    ) async -> [NewsArticleItem] {
        var collected: [NewsArticleItem] = []
        for topic in topics where topic.isEnabled {
            guard let rawURL = topic.rssURL, let url = URL(string: rawURL) else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue("Shuzhi-macOS/0.1", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else {
                continue
            }
            let parsed = SimpleRSSParser.parse(data: data, topicName: topic.name)
            collected.append(contentsOf: parsed.prefix(4))
        }
        return collected
    }
}

private final class SimpleRSSParser: NSObject, XMLParserDelegate {
    private let topicName: String
    private var insideItem = false
    private var currentElement = ""
    private var titleBuf = ""
    private var linkBuf = ""
    private var descBuf = ""
    private var dateBuf = ""
    private var items: [NewsArticleItem] = []

    private init(topicName: String) {
        self.topicName = topicName
    }

    static func parse(data: Data, topicName: String) -> [NewsArticleItem] {
        let delegate = SimpleRSSParser(topicName: topicName)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.items
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lower = elementName.lowercased()
        currentElement = lower
        if lower == "item" || lower == "entry" {
            insideItem = true
            titleBuf = ""
            linkBuf = ""
            descBuf = ""
            dateBuf = ""
        } else if insideItem && lower == "link", let href = attributeDict["href"], linkBuf.isEmpty {
            linkBuf = href
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideItem else { return }
        switch currentElement {
        case "title": titleBuf += string
        case "link": linkBuf += string
        case "description", "summary": descBuf += string
        case "pubdate", "published", "updated": dateBuf += string
        default: break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        if lower == "item" || lower == "entry" {
            insideItem = false
            let cleanTitle = titleBuf.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanLink = linkBuf.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanTitle.isEmpty, !cleanLink.isEmpty else { return }
            let cleanDesc = stripHTML(descBuf).trimmingCharacters(in: .whitespacesAndNewlines)
            let host = URL(string: cleanLink)?.host ?? "RSS"
            items.append(NewsArticleItem(
                title: cleanTitle,
                summary: cleanDesc.isEmpty ? "来自 \(host) 的订阅更新。" : String(cleanDesc.prefix(160)),
                source: host,
                url: cleanLink,
                publishedLabel: String(dateBuf.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16)),
                topicName: topicName,
                whyRelevant: "来自你订阅的「\(topicName)」主题源。"
            ))
        }
        currentElement = ""
    }

    private func stripHTML(_ raw: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<[^>]+>") else { return raw }
        return regex.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: " ")
    }
}

// MARK: - SKILL.md Manifest Discovery (compatible with /Users/ldh/project/lifeos/agent/skills/builtin)

public enum SkillManifestLoader {
    public static func discoverExternalSkills(from directories: [URL]) -> [AgentSkillItem] {
        var found: [AgentSkillItem] = []
        let fm = FileManager.default
        for root in directories {
            guard let subdirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
                continue
            }
            for sub in subdirs {
                let skillFile = sub.appendingPathComponent("SKILL.md")
                guard let content = try? String(contentsOf: skillFile, encoding: .utf8),
                      let parsed = parseSkillMarkdown(content) else { continue }
                found.append(parsed)
            }
        }
        return found
    }

    public static func parseSkillMarkdown(_ text: String) -> AgentSkillItem? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n"),
              let endFence = normalized.range(of: "\n---\n", range: normalized.index(normalized.startIndex, offsetBy: 4)..<normalized.endIndex) else {
            return nil
        }
        let frontmatter = String(normalized[normalized.index(normalized.startIndex, offsetBy: 4)..<endFence.lowerBound])
        let body = String(normalized[endFence.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)

        var name = ""
        var description = ""
        var version = "1.0.0"
        var permission = "propose"
        var triggers: [String] = []
        var readingTriggers = false

        for line in frontmatter.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- ") && readingTriggers {
                let val = trimmed.dropFirst(2).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                if !val.isEmpty { triggers.append(val) }
                continue
            }
            if line.first?.isWhitespace != true {
                readingTriggers = false
            }
            if trimmed.hasPrefix("name:") {
                name = trimmed.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            } else if trimmed.hasPrefix("description:") {
                description = trimmed.dropFirst(12).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            } else if trimmed.hasPrefix("version:") {
                version = trimmed.dropFirst(8).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            } else if trimmed.hasPrefix("permission:") {
                permission = trimmed.dropFirst(11).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            } else if trimmed.hasPrefix("triggers:") {
                readingTriggers = true
            }
        }

        guard !name.isEmpty else { return nil }
        let headingTitle = body
            .components(separatedBy: "\n")
            .first(where: { $0.hasPrefix("# ") })
            .map { String($0.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            ?? name

        return AgentSkillItem(
            name: name,
            displayTitle: headingTitle,
            description: description.isEmpty ? headingTitle : description,
            version: version,
            permission: permission,
            triggers: triggers,
            instructions: body,
            isEnabled: true,
            allowedScopes: [.tasks, .metrics],
            isBuiltin: false
        )
    }
}
