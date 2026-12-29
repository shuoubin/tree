import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ShuzhiCore

// MARK: - 1. Knowledge Base & Local RAG Page

struct KnowledgeView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    @State private var selectedSpaceID: UUID?
    @State private var searchQuery = ""
    @State private var showingNewSpaceSheet = false
    @State private var newSpaceName = ""
    @State private var newSpaceSubtitle = ""
    @State private var showingSnippetSheet = false
    @State private var snippetTitle = ""
    @State private var snippetBody = ""
    @State private var expandedDocIDs: Set<UUID> = []
    @State private var statusBanner: String?

    private var activeSpace: KnowledgeSpace? {
        guard let selectedSpaceID else { return nil }
        return store.knowledgeSpaces.first(where: { $0.id == selectedSpaceID })
    }

    private var filteredDocuments: [KnowledgeDocument] {
        guard let selectedSpaceID else { return store.knowledgeDocuments }
        return store.knowledgeDocuments.filter { $0.spaceID == selectedSpaceID }
    }

    private var searchHits: [KnowledgeSearchHit] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return store.searchKnowledge(query: trimmed, spaceID: selectedSpaceID)
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let banner = statusBanner {
                    feedbackBanner(banner)
                }
                spacesSection
                if let space = activeSpace {
                    spacePermissionBar(space)
                }
                searchBarSection
                if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    searchResultsSection
                }
                documentsSection
            }
            .padding(.top, 36)
            .padding(.leading, 30)
            .padding(.trailing, 28)
            .padding(.bottom, 32)
            .frame(maxWidth: 1040, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper)
        .sheet(isPresented: $showingNewSpaceSheet) {
            newSpaceSheet
        }
        .sheet(isPresented: $showingSnippetSheet) {
            newSnippetSheet
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("个人知识库")
                    .font(.app(30, .bold))
                    .foregroundStyle(Palette.ink)
                Text("本机解析 Markdown、PDF 与纯文本，按标题层级切片并受控授权给 Agent 检索。")
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer(minLength: 12)

            Button {
                showingNewSpaceSheet = true
            } label: {
                Label("新建空间", systemImage: "folder.badge.plus")
            }
            .buttonStyle(PillButtonStyle(
                fill: Palette.card,
                foreground: Palette.ink,
                height: 34,
                expand: false,
                fontSize: 12,
                stroke: Palette.line
            ))

            Button {
                showingSnippetSheet = true
            } label: {
                Label("速记入库", systemImage: "doc.badge.plus")
            }
            .buttonStyle(PillButtonStyle(
                fill: Palette.card,
                foreground: Palette.ink,
                height: 34,
                expand: false,
                fontSize: 12,
                stroke: Palette.line
            ))

            Button {
                importFilesViaPanel()
            } label: {
                Label("导入 MD / PDF", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(PillButtonStyle(
                fill: Palette.accent,
                foreground: .white,
                height: 34,
                expand: false,
                fontSize: 12
            ))

            companionToggleButton
        }
    }

    private var spacesSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                spaceCard(
                    title: "全部空间",
                    subtitle: "\(store.knowledgeDocuments.count) 篇文档",
                    icon: "books.vertical.fill",
                    isSelected: selectedSpaceID == nil
                ) {
                    selectedSpaceID = nil
                }

                ForEach(store.knowledgeSpaces) { space in
                    let count = store.knowledgeDocuments.filter { $0.spaceID == space.id }.count
                    spaceCard(
                        title: space.name,
                        subtitle: space.subtitle.isEmpty ? "\(count) 篇文档" : "\(count) 篇 · \(space.subtitle)",
                        icon: space.icon,
                        isSelected: selectedSpaceID == space.id
                    ) {
                        selectedSpaceID = space.id
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func spaceCard(
        title: String,
        subtitle: String,
        icon: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? Palette.accent : Palette.accentSoft)
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white : Palette.accentStrong)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.app(13, .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.app(10.5, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .frame(minWidth: 168, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isSelected ? Palette.accentSoft.opacity(0.75) : Palette.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? Palette.accent.opacity(0.45) : Palette.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func spacePermissionBar(_ space: KnowledgeSpace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.accentStrong)
                Text("「\(space.name)」允许检索的 Agent / Skill：")
                    .font(.app(12, .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("未勾选的技能在对话时无法读取此空间")
                    .font(.app(10.5, .regular))
                    .foregroundStyle(Palette.inkTertiary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(store.agentSkills) { skill in
                        let allowed = space.allowedAgentIDs.contains(skill.name)
                        Button {
                            store.toggleSpaceAgentAccess(spaceID: space.id, agentID: skill.name)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: allowed ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(skill.displayTitle)
                                    .font(.app(11, .semibold))
                            }
                            .foregroundStyle(allowed ? Palette.accentStrong : Palette.inkSecondary)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(
                                Capsule().fill(allowed ? Palette.accentSoft : Palette.cardSoft)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .cardSurface(radius: 16)
    }

    private var searchBarSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.inkSecondary)
            TextField("检索知识切片（支持标题层级、正文关键词匹配）…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.app(13, .regular))
                .foregroundStyle(Palette.ink)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.inkTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.line, lineWidth: 1))
    }

    private var searchResultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本地 RAG 检索命中（\(searchHits.count) 段）")
                    .font(.app(13.5, .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
            }

            if searchHits.isEmpty {
                Text("未找到匹配的文档切片，试试换个关键词或导入新资料。")
                    .font(.app(12, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(radius: 14)
            } else {
                ForEach(searchHits) { hit in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(hit.spaceName)
                                .font(.app(10.5, .bold))
                                .foregroundStyle(Palette.accentStrong)
                                .padding(.horizontal, 8)
                                .frame(height: 20)
                                .background(Capsule().fill(Palette.accentSoft))
                            Text(hit.documentTitle)
                                .font(.app(12.5, .bold))
                                .foregroundStyle(Palette.ink)
                            Text("· \(hit.headingPath)")
                                .font(.app(11, .medium))
                                .foregroundStyle(Palette.inkTertiary)
                                .lineLimit(1)
                            Spacer()
                            Text(String(format: "相关度 %.1f", hit.score))
                                .font(.number(10.5, .semibold))
                                .foregroundStyle(Palette.inkTertiary)
                        }
                        Text(hit.snippet)
                            .font(.app(12, .regular))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(radius: 16)
                }
            }
        }
    }

    private var documentsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(activeSpace.map { "\($0.name) · 文档列表（\(filteredDocuments.count)）" } ?? "全部已入库文档（\(filteredDocuments.count)）")
                    .font(.app(15, .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("原文件目录：\(LocalFileVault.defaultRootDirectory.path)/knowledge")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Palette.inkTertiary)
            }

            if filteredDocuments.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(Palette.accent)
                    Text("这个空间还没有文档")
                        .font(.app(14, .bold))
                        .foregroundStyle(Palette.ink)
                    Text("点击右上角「导入 MD / PDF」或「速记入库」，文档会自动在本机按标题切块并支持陪伴助手引用。")
                        .font(.app(12, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(32)
                .frame(maxWidth: .infinity)
                .cardSurface(radius: 20)
            } else {
                ForEach(filteredDocuments) { doc in
                    documentCard(doc)
                }
            }
        }
    }

    private func documentCard(_ doc: KnowledgeDocument) -> some View {
        let spaceName = store.knowledgeSpaces.first(where: { $0.id == doc.spaceID })?.name ?? "未分类"
        let isExpanded = expandedDocIDs.contains(doc.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Text(doc.fileType.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Palette.accentSoft))

                VStack(alignment: .leading, spacing: 2) {
                    Text(doc.title)
                        .font(.app(14, .bold))
                        .foregroundStyle(Palette.ink)
                    HStack(spacing: 8) {
                        Text(spaceName)
                        Text("·")
                        Text("\(doc.chunks.count) 个语义切片")
                        Text("·")
                        Text(doc.status.label)
                            .foregroundStyle(doc.status == .ready ? Palette.accentStrong : Palette.danger)
                    }
                    .font(.app(11, .medium))
                    .foregroundStyle(Palette.inkSecondary)
                }

                Spacer()

                if !doc.chunks.isEmpty {
                    Button(isExpanded ? "收起切片" : "查看切片") {
                        if isExpanded {
                            expandedDocIDs.remove(doc.id)
                        } else {
                            expandedDocIDs.insert(doc.id)
                        }
                    }
                    .buttonStyle(PillButtonStyle(
                        fill: Palette.cardSoft,
                        foreground: Palette.inkSecondary,
                        height: 28,
                        expand: false,
                        fontSize: 11
                    ))
                }

                Button {
                    store.deleteKnowledgeDocument(doc.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Palette.cardSoft))
                }
                .buttonStyle(.plain)
                .help("删除该文档及其本地切片")
            }

            if let err = doc.errorMessage {
                Text("解析错误：\(err)")
                    .font(.app(11.5, .regular))
                    .foregroundStyle(Palette.danger)
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(doc.chunks.prefix(8)) { chunk in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("#\(chunk.order + 1) · \(chunk.headingPath)")
                                .font(.app(10.5, .bold))
                                .foregroundStyle(Palette.accentStrong)
                            Text(chunk.content)
                                .font(.app(11.5, .regular))
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(4)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.cardSoft))
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 18)
    }

    private var newSpaceSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("新建知识空间")
                .font(.app(17, .bold))
                .foregroundStyle(Palette.ink)

            TextField("空间名称（如：论文精读、个人项目）", text: $newSpaceName)
                .textFieldStyle(.roundedBorder)

            TextField("一句话简介（可选）", text: $newSpaceSubtitle)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button("取消") {
                    showingNewSpaceSheet = false
                }
                Button("创建") {
                    if let created = store.createKnowledgeSpace(name: newSpaceName, subtitle: newSpaceSubtitle) {
                        selectedSpaceID = created.id
                    }
                    newSpaceName = ""
                    newSpaceSubtitle = ""
                    showingNewSpaceSheet = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newSpaceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 380)
    }

    private var newSnippetSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("速记 Markdown 入库")
                .font(.app(17, .bold))
                .foregroundStyle(Palette.ink)

            TextField("文档标题", text: $snippetTitle)
                .textFieldStyle(.roundedBorder)

            TextEditor(text: $snippetBody)
                .font(.system(size: 12.5, design: .monospaced))
                .frame(height: 200)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.line, lineWidth: 1))

            HStack {
                Text("目标空间：\(activeSpace?.name ?? store.knowledgeSpaces.first?.name ?? "默认空间")")
                    .font(.app(11.5, .medium))
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()
                Button("取消") {
                    showingSnippetSheet = false
                }
                Button("解析并入库") {
                    if let targetID = selectedSpaceID ?? store.knowledgeSpaces.first?.id,
                       let doc = store.addKnowledgeMarkdownSnippet(title: snippetTitle, content: snippetBody, spaceID: targetID) {
                        statusBanner = "已入库《\(doc.title)》，共切分 \(doc.chunks.count) 个语义块。"
                    }
                    snippetTitle = ""
                    snippetBody = ""
                    showingSnippetSheet = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(snippetTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || snippetBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 480)
    }

    private var companionToggleButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                commands.companionSidebarOpen.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                Text("陪伴助手")
                    .font(.app(12, .semibold))
            }
            .foregroundStyle(commands.companionSidebarOpen ? Color.white : Palette.accentStrong)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(
                Capsule().fill(commands.companionSidebarOpen ? Palette.accent : Palette.accentSoft)
            )
        }
        .buttonStyle(.plain)
    }

    private func feedbackBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Palette.accentStrong)
            Text(text)
                .font(.app(12, .semibold))
                .foregroundStyle(Palette.ink)
            Spacer()
            Button("知道了") {
                statusBanner = nil
            }
            .buttonStyle(.plain)
            .font(.app(11, .semibold))
            .foregroundStyle(Palette.accentStrong)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.accentSoft))
    }

    private func importFilesViaPanel() {
        guard let targetSpaceID = selectedSpaceID ?? store.knowledgeSpaces.first?.id else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        var types: [UTType] = [.pdf, .plainText, .utf8PlainText]
        if let mdType = UTType(filenameExtension: "md") {
            types.append(mdType)
        }
        panel.allowedContentTypes = types
        panel.prompt = "导入知识库"

        if panel.runModal() == .OK {
            var importedCount = 0
            var totalChunks = 0
            for url in panel.urls {
                let doc = store.importKnowledgeFile(fileURL: url, spaceID: targetSpaceID)
                if doc.status == .ready {
                    importedCount += 1
                    totalChunks += doc.chunks.count
                }
            }
            statusBanner = "成功导入 \(importedCount) 份文档，共生成 \(totalChunks) 个可检索知识块。"
        }
    }
}

// MARK: - 2. Daily News & GitHub Trending Page

struct NewsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    @State private var selectedTopicFilter: String?
    @State private var onlySaved = false
    @State private var selectedGitHubLang = ""
    @State private var showingAddTopicSheet = false
    @State private var newTopicName = ""
    @State private var newTopicRSS = ""
    @State private var toastText: String?

    private let githubLanguages = [
        (label: "全部", value: ""),
        (label: "Swift", value: "swift"),
        (label: "Python", value: "python"),
        (label: "TypeScript", value: "typescript"),
        (label: "Rust", value: "rust"),
        (label: "C++", value: "c++")
    ]

    private var filteredArticles: [NewsArticleItem] {
        let enabledNames = Set(store.feedTopics.filter(\.isEnabled).map(\.name))
        return store.newsArticles.filter { item in
            if onlySaved && !item.isSaved { return false }
            if let selectedTopicFilter {
                return item.topicName == selectedTopicFilter
            }
            return enabledNames.isEmpty || enabledNames.contains(item.topicName) || item.isSaved
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let toastText {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(Palette.accentStrong)
                        Text(toastText)
                            .font(.app(12, .semibold))
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        Button("关闭") { self.toastText = nil }
                            .buttonStyle(.plain)
                            .font(.app(11, .semibold))
                            .foregroundStyle(Palette.accentStrong)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Palette.accentSoft))
                }

                topicBar

                HStack(alignment: .top, spacing: 18) {
                    articlesColumn
                        .frame(maxWidth: .infinity)
                    githubTrendingColumn
                        .frame(width: 292)
                }
            }
            .padding(.top, 36)
            .padding(.leading, 30)
            .padding(.trailing, 28)
            .padding(.bottom, 32)
            .frame(maxWidth: 1100, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper)
        .sheet(isPresented: $showingAddTopicSheet) {
            addTopicSheet
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("每日资讯与开源趋势")
                    .font(.app(30, .bold))
                    .foregroundStyle(Palette.ink)
                Text("按订阅主题聚合 RSS 与 GitHub 热门仓库；一键转存到「备忘」或沉淀进「知识库」。")
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer(minLength: 10)

            Button {
                showingAddTopicSheet = true
            } label: {
                Label("添加订阅源", systemImage: "plus")
            }
            .buttonStyle(PillButtonStyle(
                fill: Palette.card,
                foreground: Palette.ink,
                height: 34,
                expand: false,
                fontSize: 12,
                stroke: Palette.line
            ))

            Button {
                Task {
                    await store.refreshFeedsFromNetwork(
                        githubLanguage: selectedGitHubLang.isEmpty ? nil : selectedGitHubLang
                    )
                    toastText = "已同步最新资讯与 GitHub 热门项目。"
                }
            } label: {
                HStack(spacing: 6) {
                    if store.isRefreshingFeed {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    Text(store.isRefreshingFeed ? "同步中…" : "刷新最新")
                }
            }
            .buttonStyle(PillButtonStyle(
                fill: Palette.accent,
                foreground: .white,
                height: 34,
                expand: false,
                fontSize: 12
            ))
            .disabled(!store.settings.allowWebFeedFetch || store.isRefreshingFeed)
        }
    }

    private var topicBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                filterChip(title: "全部推荐", isSelected: selectedTopicFilter == nil && !onlySaved) {
                    selectedTopicFilter = nil
                    onlySaved = false
                }
                filterChip(title: "已收藏", isSelected: onlySaved) {
                    onlySaved.toggle()
                }
                ForEach(store.feedTopics) { topic in
                    HStack(spacing: 4) {
                        Button {
                            selectedTopicFilter = (selectedTopicFilter == topic.name) ? nil : topic.name
                        } label: {
                            Text(topic.name)
                                .font(.app(11.5, .semibold))
                                .foregroundStyle(selectedTopicFilter == topic.name ? Color.white : (topic.isEnabled ? Palette.ink : Palette.inkTertiary))
                        }
                        .buttonStyle(.plain)

                        Button {
                            store.toggleFeedTopic(topic.id)
                        } label: {
                            Image(systemName: topic.isEnabled ? "checkmark.circle.fill" : "slash.circle")
                                .font(.system(size: 10))
                                .foregroundStyle(selectedTopicFilter == topic.name ? Color.white.opacity(0.9) : Palette.accent)
                        }
                        .buttonStyle(.plain)
                        .help(topic.isEnabled ? "点击暂停该主题" : "点击启用该主题")
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 29)
                    .background(
                        Capsule().fill(selectedTopicFilter == topic.name ? Palette.accent : Palette.card)
                    )
                    .overlay(
                        Capsule().stroke(Palette.line, lineWidth: selectedTopicFilter == topic.name ? 0 : 1)
                    )
                }
            }
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.app(11.5, .semibold))
                .foregroundStyle(isSelected ? Color.white : Palette.inkSecondary)
                .padding(.horizontal, 12)
                .frame(height: 29)
                .background(Capsule().fill(isSelected ? Palette.accent : Palette.card))
                .overlay(Capsule().stroke(Palette.line, lineWidth: isSelected ? 0 : 1))
        }
        .buttonStyle(.plain)
    }

    private var articlesColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("精选资讯流（\(filteredArticles.count)）")
                .font(.app(15, .bold))
                .foregroundStyle(Palette.ink)

            if filteredArticles.isEmpty {
                Text("当前筛选条件下暂无文章，可点击右上角「刷新最新」或启用更多主题。")
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(radius: 18)
            } else {
                ForEach(filteredArticles) { article in
                    articleCard(article)
                }
            }
        }
    }

    private func articleCard(_ article: NewsArticleItem) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(article.topicName)
                    .font(.app(10.5, .bold))
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill(Palette.accentSoft))
                Text("\(article.source) · \(article.publishedLabel)")
                    .font(.app(11, .medium))
                    .foregroundStyle(Palette.inkTertiary)
                Spacer()
                Button {
                    store.toggleArticleSaved(article.id)
                } label: {
                    Image(systemName: article.isSaved ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(article.isSaved ? Palette.amber : Palette.inkTertiary)
                }
                .buttonStyle(.plain)
            }

            Button {
                if let url = URL(string: article.url) {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Text(article.title)
                    .font(.app(15, .bold))
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)

            Text(article.summary)
                .font(.app(12.5, .regular))
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(3)
                .lineLimit(3)

            HStack(spacing: 8) {
                if !article.whyRelevant.isEmpty {
                    Text(article.whyRelevant)
                        .font(.app(10.5, .medium))
                        .foregroundStyle(Palette.inkTertiary)
                        .lineLimit(1)
                }
                Spacer()

                Button {
                    let note = store.saveArticleToNotes(article)
                    toastText = "已转存至备忘《\(note.displayTitle)》"
                } label: {
                    Label("转存备忘", systemImage: "note.text.badge.plus")
                        .font(.app(11, .semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Capsule().fill(Palette.cardSoft))
                }
                .buttonStyle(.plain)

                Button {
                    if let doc = store.saveArticleToKnowledge(article) {
                        toastText = "已收入知识库《\(doc.title)》"
                    }
                } label: {
                    Label("收入知识库", systemImage: "books.vertical")
                        .font(.app(11, .semibold))
                        .foregroundStyle(Palette.accentStrong)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Capsule().fill(Palette.accentSoft))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 18)
    }

    private var githubTrendingColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("GitHub 热门趋势", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.app(15, .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(githubLanguages, id: \.value) { lang in
                        Button {
                            selectedGitHubLang = lang.value
                            if store.settings.allowWebFeedFetch {
                                Task {
                                    await store.refreshFeedsFromNetwork(
                                        githubLanguage: lang.value.isEmpty ? nil : lang.value
                                    )
                                }
                            }
                        } label: {
                            Text(lang.label)
                                .font(.app(10.5, .semibold))
                                .foregroundStyle(selectedGitHubLang == lang.value ? Color.white : Palette.inkSecondary)
                                .padding(.horizontal, 9)
                                .frame(height: 23)
                                .background(Capsule().fill(selectedGitHubLang == lang.value ? Palette.accent : Palette.cardSoft))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(spacing: 10) {
                ForEach(store.githubTrending) { repo in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Button {
                                if let url = URL(string: repo.url) {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                Text(repo.fullName)
                                    .font(.app(12.5, .bold))
                                    .foregroundStyle(Palette.accentStrong)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)

                            Spacer()
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Palette.amber)
                                Text("\(repo.stars)")
                                    .font(.number(11, .semibold))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                        }

                        Text(repo.description)
                            .font(.app(11.5, .regular))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)

                        Text(repo.language)
                            .font(.app(10, .semibold))
                            .foregroundStyle(Palette.inkTertiary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(radius: 15)
                }
            }
        }
    }

    private var addTopicSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("添加资讯主题 / RSS 源")
                .font(.app(17, .bold))
                .foregroundStyle(Palette.ink)
            TextField("主题名称（如：Rust 系统编程）", text: $newTopicName)
                .textFieldStyle(.roundedBorder)
            TextField("RSS / Atom 订阅链接（可选，如 https://hnrss.org/newest?q=Rust）", text: $newTopicRSS)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("取消") { showingAddTopicSheet = false }
                Button("保存订阅") {
                    store.addFeedTopic(name: newTopicName, rssURL: newTopicRSS)
                    newTopicName = ""
                    newTopicRSS = ""
                    showingAddTopicSheet = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newTopicName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 420)
    }
}

// MARK: - 3. Controlled Agents, Skills & Audit Governance Page

struct AgentsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    private static let auditTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                header
                governancePrinciplesBanner
                skillsSection
                candidatesSection
                auditLogSection
            }
            .padding(.top, 36)
            .padding(.leading, 30)
            .padding(.trailing, 28)
            .padding(.bottom, 32)
            .frame(maxWidth: 1040, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("受控 Agent 与 Skill 中心")
                    .font(.app(30, .bold))
                    .foregroundStyle(Palette.ink)
                Text("最小权限裁剪、提案确认后写入、心理高风险硬规则拦截与全链路本地审计。")
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer()

            Button {
                commands.showMain(.settings)
            } label: {
                Label("模型：\(store.settings.activeLLMProvider.shortName)", systemImage: "cpu")
            }
            .buttonStyle(PillButtonStyle(
                fill: Palette.card,
                foreground: Palette.ink,
                height: 34,
                expand: false,
                fontSize: 12,
                stroke: Palette.line
            ))

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    commands.companionSidebarOpen.toggle()
                }
            } label: {
                Label(commands.companionSidebarOpen ? "收起陪伴助手" : "打开陪伴助手", systemImage: "sparkles")
            }
            .buttonStyle(PillButtonStyle(
                fill: Palette.accent,
                foreground: .white,
                height: 34,
                expand: false,
                fontSize: 12
            ))
        }
    }

    private var governancePrinciplesBanner: some View {
        HStack(spacing: 16) {
            principleBadge(icon: "hand.raised.fill", title: "最小数据裁剪", detail: store.settings.allowNotesForAI ? "已开启日记授权（按技能二次过滤）" : "备忘日记全局锁定（AI 默认不可读）")
            principleBadge(icon: "checkmark.seal.fill", title: "提案确认写入", detail: "任何日程/任务改动均需手动点击「采纳」")
            principleBadge(icon: "cross.case.fill", title: "非医疗安全边界", detail: "高风险词本地确定性拦截并展示援助热线")
        }
    }

    private func principleBadge(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.accentStrong)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.accentSoft))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(12.5, .bold))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.app(11, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 16)
    }

    private var skillsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("已注册专家 Agent / Skill（\(store.agentSkills.count)）")
                    .font(.app(15.5, .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("兼容 LifeOS SKILL.md 声明式清单")
                    .font(.app(11, .medium))
                    .foregroundStyle(Palette.inkTertiary)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(store.agentSkills) { skill in
                    skillCard(skill)
                }
            }
        }
    }

    private func skillCard(_ skill: AgentSkillItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(skill.displayTitle)
                    .font(.app(14.5, .bold))
                    .foregroundStyle(Palette.ink)
                Text(skill.permission == "propose" ? "提案模式" : "只读分析")
                    .font(.app(10, .bold))
                    .foregroundStyle(skill.permission == "propose" ? Palette.amber : Palette.accentStrong)
                    .padding(.horizontal, 7)
                    .frame(height: 19)
                    .background(Capsule().fill(skill.permission == "propose" ? Palette.amberSoft : Palette.accentSoft))
                if !skill.isBuiltin {
                    Text("外部 SKILL")
                        .font(.app(9.5, .bold))
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(.horizontal, 6)
                        .frame(height: 19)
                        .background(Capsule().fill(Palette.cardSoft))
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { skill.isEnabled },
                    set: { _ in store.toggleAgentSkill(skill.name) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Palette.accent)
                .controlSize(.small)
            }

            Text(skill.description)
                .font(.app(12, .regular))
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)

            if !skill.triggers.isEmpty {
                Text("触发词：\(skill.triggers.joined(separator: " / "))")
                    .font(.app(10.5, .medium))
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
            }

            Divider().overlay(Palette.line.opacity(0.6))

            VStack(alignment: .leading, spacing: 6) {
                Text("允许读取的数据域（点击切换）：")
                    .font(.app(10.5, .semibold))
                    .foregroundStyle(Palette.inkSecondary)

                HStack(spacing: 6) {
                    ForEach(AgentDataScope.allCases) { scope in
                        let hasScope = skill.allowedScopes.contains(scope)
                        let lockedByGlobal = (scope == .notes && !store.settings.allowNotesForAI)
                        Button {
                            store.toggleSkillDataScope(skillName: skill.name, scope: scope)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: lockedByGlobal ? "lock.fill" : (hasScope ? "checkmark.circle.fill" : "circle"))
                                    .font(.system(size: 9.5))
                                Text(scope.label)
                                    .font(.app(10, .semibold))
                            }
                            .foregroundStyle(hasScope && !lockedByGlobal ? Palette.accentStrong : Palette.inkTertiary)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background(Capsule().fill(hasScope && !lockedByGlobal ? Palette.accentSoft : Palette.cardSoft))
                        }
                        .buttonStyle(.plain)
                        .help(lockedByGlobal ? "需先在「设置 → 隐私」中开启允许 AI 读取备忘与日记" : "切换此技能对\(scope.label)的读取权限")
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .cardSurface(radius: 18)
        .opacity(skill.isEnabled ? 1.0 : 0.68)
    }

    private var candidatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("待审批候选 Skill（人工治理）")
                .font(.app(15.5, .bold))
                .foregroundStyle(Palette.ink)

            ForEach(store.skillCandidates) { cand in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(cand.name)
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(Palette.ink)
                            Text(cand.status == "pending" ? "待审批" : (cand.status == "approved" ? "已批准" : "已拒绝"))
                                .font(.app(10, .bold))
                                .foregroundStyle(cand.status == "approved" ? Palette.accentStrong : Palette.inkSecondary)
                                .padding(.horizontal, 7)
                                .frame(height: 19)
                                .background(Capsule().fill(Palette.cardSoft))
                        }
                        Text(cand.description)
                            .font(.app(12, .regular))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer()
                    if cand.status == "pending" {
                        Button("批准启用") {
                            store.decideSkillCandidate(cand.id, approve: true)
                        }
                        .buttonStyle(PillButtonStyle(
                            fill: Palette.accentSoft,
                            foreground: Palette.accentStrong,
                            height: 28,
                            expand: false,
                            fontSize: 11.5
                        ))

                        Button("拒绝") {
                            store.decideSkillCandidate(cand.id, approve: false)
                        }
                        .buttonStyle(PillButtonStyle(
                            fill: Palette.cardSoft,
                            foreground: Palette.inkSecondary,
                            height: 28,
                            expand: false,
                            fontSize: 11.5
                        ))
                    }
                }
                .padding(14)
                .cardSurface(radius: 16)
            }
        }
    }

    private var auditLogSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本机操作与授权审计日志（最近 \(min(20, store.auditLogs.count)) 条）")
                    .font(.app(15.5, .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("不记录原始密钥 · 全量保存在本机 PostgreSQL")
                    .font(.app(11, .regular))
                    .foregroundStyle(Palette.inkTertiary)
            }

            VStack(spacing: 0) {
                if store.auditLogs.isEmpty {
                    Text("暂无调用审计记录。打开右上角「陪伴助手」体验总结今天或时间块提案后会在此留痕。")
                        .font(.app(12, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(Array(store.auditLogs.prefix(20).enumerated()), id: \.element.id) { index, log in
                        HStack(spacing: 12) {
                            Text(Self.auditTimeFormatter.string(from: log.timestamp))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Palette.inkTertiary)
                                .frame(width: 96, alignment: .leading)
                            Text(log.actor)
                                .font(.app(11.5, .bold))
                                .foregroundStyle(Palette.accentStrong)
                                .frame(width: 115, alignment: .leading)
                            Text(log.action)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Palette.ink)
                                .frame(width: 185, alignment: .leading)
                                .lineLimit(1)
                            Text(log.scopeSummary)
                                .font(.app(11.5, .regular))
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        if index < min(20, store.auditLogs.count) - 1 {
                            Divider().overlay(Palette.line.opacity(0.6))
                        }
                    }
                }
            }
            .cardSurface(radius: 16)
        }
    }
}
