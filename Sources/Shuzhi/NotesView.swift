import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ShuzhiCore

// MARK: - Collection filter & display mode

private enum NoteCollectionFilter: Hashable {
    case all
    case pinned
    case kind(NoteKind)
    case folder(UUID)
    case trash
}

private enum NoteBrowserLayout: String {
    case list
    case gallery
}

private struct NoteDateBucket: Identifiable {
    let id: String
    let title: String
    let items: [NoteItem]
}

// MARK: - NotesView (macOS Notes–style 3-pane & Gallery workspace)

struct NotesView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    @AppStorage("shuzhi.notes.layout") private var layoutRaw: String = NoteBrowserLayout.list.rawValue
    @State private var filter: NoteCollectionFilter = .all
    @State private var selectedTag: String?
    @State private var searchText: String = ""
    @State private var showFolderColumn: Bool = true
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var renamingFolder: NoteFolder?
    @State private var renameFolderDraft = ""
    @State private var showEmptyTrashConfirm = false

    private let calendar = Calendar.autoupdatingCurrent

    private var layout: NoteBrowserLayout {
        get { NoteBrowserLayout(rawValue: layoutRaw) ?? .list }
        nonmutating set { layoutRaw = newValue.rawValue }
    }

    private var filteredNotes: [NoteItem] {
        let base: [NoteItem]
        switch filter {
        case .all:
            base = store.activeNotes
        case .pinned:
            base = store.activeNotes.filter(\.isPinned)
        case .kind(let k):
            base = store.activeNotes.filter { $0.kind == k }
        case .folder(let fid):
            base = store.activeNotes.filter { $0.folderID == fid }
        case .trash:
            base = store.trashedNotes
        }

        let tagFiltered: [NoteItem]
        if let tag = selectedTag?.lowercased() {
            tagFiltered = base.filter { note in
                note.extractedTags.contains { $0.lowercased() == tag }
            }
        } else {
            tagFiltered = base
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return tagFiltered }
        return tagFiltered.filter { note in
            note.title.lowercased().contains(query)
                || note.body.lowercased().contains(query)
                || note.kind.title.lowercased().contains(query)
                || (note.mood?.label.lowercased().contains(query) == true)
                || note.checklist.contains(where: { $0.text.lowercased().contains(query) })
        }
    }

    private var selectedNote: NoteItem? {
        if let id = commands.selectedNoteID,
           let match = filteredNotes.first(where: { $0.id == id }) {
            return match
        }
        return filteredNotes.first
    }

    var body: some View {
        GeometryReader { proxy in
            let narrow = proxy.size.width < 680
            let folderVisible = showFolderColumn && !narrow

            VStack(alignment: .leading, spacing: 12) {
                topToolbar(narrow: narrow)

                if layout == .gallery {
                    HStack(alignment: .top, spacing: 12) {
                        if folderVisible {
                            folderSidebar
                                .frame(width: 164)
                        }
                        galleryAndEditorSplit
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        if folderVisible {
                            folderSidebar
                                .frame(width: 164)
                        }
                        noteListColumn
                            .frame(width: narrow ? 206 : 244)
                        editorPane
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.top, 34)
            .padding(.leading, narrow ? 16 : 24)
            .padding(.trailing, narrow ? 16 : 24)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Palette.paper)
        .onAppear {
            syncSelectionIfNeeded()
        }
        .onChange(of: filter) { _ in
            syncSelectionIfNeeded()
        }
        .onChange(of: commands.selectedNoteID) { targetID in
            guard let targetID,
                  let note = store.notes.first(where: { $0.id == targetID }) else { return }
            if note.isTrashed {
                filter = .trash
            } else if !filteredNotes.contains(where: { $0.id == targetID }) {
                filter = .all
                selectedTag = nil
                searchText = ""
            }
        }
        .alert("新建文件夹", isPresented: $showNewFolderAlert) {
            TextField("文件夹名称", text: $newFolderName)
            Button("取消", role: .cancel) {}
            Button("创建") {
                if let created = store.createNoteFolder(name: newFolderName) {
                    filter = .folder(created.id)
                }
                newFolderName = ""
            }
        } message: {
            Text("用来归类不同主题的备忘录、读书笔记或日记。")
        }
        .alert("重命名文件夹", isPresented: Binding(
            get: { renamingFolder != nil },
            set: { if !$0 { renamingFolder = nil } }
        )) {
            TextField("文件夹名称", text: $renameFolderDraft)
            Button("取消", role: .cancel) { renamingFolder = nil }
            Button("保存") {
                if let folder = renamingFolder {
                    store.renameNoteFolder(folder.id, to: renameFolderDraft)
                }
                renamingFolder = nil
            }
        }
        .alert("彻底清空「最近删除」？", isPresented: $showEmptyTrashConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                store.emptyNoteTrash()
                commands.selectedNoteID = nil
            }
        } message: {
            Text("「最近删除」中的 \(store.trashedNotes.count) 篇备忘录将被永久移除，无法恢复。")
        }
    }

    // MARK: Top toolbar

    private func topToolbar(narrow: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if !narrow {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showFolderColumn.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.leading")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(showFolderColumn ? Palette.accentStrong : Palette.inkSecondary)
                        .frame(width: 32, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(showFolderColumn ? Palette.accentSoft : Palette.card)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(Palette.line, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help("显示或隐藏分类侧栏")
            } else {
                compactFilterMenu
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 7) {
                    Text(currentCollectionTitle)
                        .font(.app(narrow ? 21 : 25, .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if let tag = selectedTag {
                        Button {
                            selectedTag = nil
                        } label: {
                            HStack(spacing: 3) {
                                Text("#\(tag)")
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .font(.app(11, .bold))
                            .foregroundStyle(Palette.accentStrong)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(Capsule().fill(Palette.accentSoft))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("\(filteredNotes.count) 篇记录 · 随手记下想法、每日日记与此刻心情")
                    .font(.app(11.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            searchField(width: narrow ? 148 : 196)

            layoutPicker

            Button {
                let diary = store.openOrCreateDiary(for: store.now, includeFocusSummary: true)
                if filter == .trash { filter = .all }
                commands.selectedNoteID = diary.id
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("今日日记")
                        .font(.app(11.5, .semibold))
                }
                .foregroundStyle(Palette.accentStrong)
                .padding(.horizontal, 10)
                .frame(height: 31)
                .background(Capsule().fill(Palette.accentSoft))
                .overlay(Capsule().stroke(Palette.accent.opacity(0.18), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("打开或创建今天的日记（自动附带今日专注小结）")

            Button {
                createNewNoteInCurrentContext()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("新建")
                        .font(.app(12, .semibold))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .frame(height: 31)
                .background(Capsule().fill(Palette.accent))
            }
            .buttonStyle(.plain)
            .help("新建一篇备忘录")
        }
    }

    private var compactFilterMenu: some View {
        Menu {
            Button("全部备忘（\(store.activeNotes.count)）") { filter = .all }
            Button("置顶（\(store.activeNotes.filter(\.isPinned).count)）") { filter = .pinned }
            Divider()
            ForEach(NoteKind.allCases) { kind in
                Button(kind.title) { filter = .kind(kind) }
            }
            if !store.noteFolders.isEmpty {
                Divider()
                ForEach(store.noteFolders) { folder in
                    Button("文件夹 · \(folder.name)") { filter = .folder(folder.id) }
                }
            }
            Divider()
            Button("新建文件夹…") {
                newFolderName = ""
                showNewFolderAlert = true
            }
            if !store.trashedNotes.isEmpty {
                Divider()
                Button("最近删除（\(store.trashedNotes.count)）") { filter = .trash }
            }
        } label: {
            Image(systemName: "folder")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.accentStrong)
                .frame(width: 32, height: 30)
                .background(RoundedRectangle(cornerRadius: 9).fill(Palette.accentSoft))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func searchField(width: CGFloat) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.inkTertiary)
            TextField("搜索标题、内容、#标签…", text: $searchText)
                .textFieldStyle(.plain)
                .font(.app(12, .regular))
                .foregroundStyle(Palette.ink)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.inkTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: width, height: 30)
        .background(Capsule().fill(Palette.card))
        .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
    }

    private var layoutPicker: some View {
        HStack(spacing: 2) {
            layoutIconButton(icon: "list.bullet", mode: .list, help: "列表视图")
            layoutIconButton(icon: "square.grid.2x2", mode: .gallery, help: "画廊卡片视图")
        }
        .padding(2)
        .background(Capsule().fill(Palette.card))
        .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
    }

    private func layoutIconButton(icon: String, mode: NoteBrowserLayout, help: String) -> some View {
        let active = (layout == mode)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                layout = mode
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? Palette.accentStrong : Palette.inkSecondary)
                .frame(width: 28, height: 26)
                .background(Capsule().fill(active ? Palette.accentSoft : Color.clear))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: Left Column — Folders, Smart Categories & #Tags

    private var folderSidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        sectionHeader("智能分类")
                        folderRow(
                            title: "全部备忘",
                            icon: "tray.full.fill",
                            count: store.activeNotes.count,
                            target: .all
                        )
                        if store.activeNotes.contains(where: \.isPinned) || filter == .pinned {
                            folderRow(
                                title: "置顶",
                                icon: "pin.fill",
                                count: store.activeNotes.filter(\.isPinned).count,
                                target: .pinned
                            )
                        }
                        ForEach(NoteKind.allCases) { kind in
                            folderRow(
                                title: kind.title,
                                icon: kind.icon,
                                count: store.activeNotes.filter { $0.kind == kind }.count,
                                target: .kind(kind)
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            sectionHeader("文件夹")
                            Spacer()
                            Button {
                                newFolderName = ""
                                showNewFolderAlert = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Palette.accentStrong)
                                    .frame(width: 18, height: 18)
                                    .background(Circle().fill(Palette.accentSoft))
                            }
                            .buttonStyle(.plain)
                            .help("新建文件夹")
                        }

                        if store.noteFolders.isEmpty {
                            Text("点 ＋ 创建主题文件夹")
                                .font(.app(10.5, .regular))
                                .foregroundStyle(Palette.inkTertiary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(store.noteFolders) { folder in
                                folderRow(
                                    title: folder.name,
                                    icon: "folder.fill",
                                    count: store.activeNotes.filter { $0.folderID == folder.id }.count,
                                    target: .folder(folder.id)
                                )
                                .contextMenu {
                                    Button("重命名…") {
                                        renameFolderDraft = folder.name
                                        renamingFolder = folder
                                    }
                                    Button("删除文件夹", role: .destructive) {
                                        if filter == .folder(folder.id) {
                                            filter = .all
                                        }
                                        store.deleteNoteFolder(folder.id)
                                    }
                                }
                            }
                        }
                    }

                    let tags = store.allNoteTags
                    if !tags.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            sectionHeader("标签")
                            FlowTagCloud(tags: tags, selectedTag: selectedTag) { tapped in
                                if selectedTag?.lowercased() == tapped.lowercased() {
                                    selectedTag = nil
                                } else {
                                    selectedTag = tapped
                                }
                            }
                            .padding(.horizontal, 4)
                        }
                    }

                    if !store.trashedNotes.isEmpty || filter == .trash {
                        Divider().overlay(Palette.line)
                        folderRow(
                            title: "最近删除",
                            icon: "trash",
                            count: store.trashedNotes.count,
                            target: .trash
                        )
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.hidden)

            Button {
                newFolderName = ""
                showNewFolderAlert = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 11, weight: .semibold))
                    Text("新建文件夹")
                        .font(.app(11.5, .semibold))
                }
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
            .buttonStyle(.plain)
        }
        .frame(maxHeight: .infinity)
        .cardSurface(radius: 20)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.app(10.5, .bold))
            .foregroundStyle(Palette.inkTertiary)
            .padding(.horizontal, 8)
            .padding(.bottom, 2)
    }

    private func folderRow(
        title: String,
        icon: String,
        count: Int,
        target: NoteCollectionFilter
    ) -> some View {
        let selected = (filter == target)
        return Button {
            filter = target
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(selected ? Palette.accentStrong : Palette.inkSecondary)
                    .frame(width: 16)
                Text(title)
                    .font(.app(12.5, selected ? .bold : .medium))
                    .foregroundStyle(selected ? Palette.accentStrong : Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("\(count)")
                    .font(.number(10.5, .semibold))
                    .foregroundStyle(selected ? Palette.accentStrong : Palette.inkTertiary)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Palette.accentSoft : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Middle Column — Time-bucketed Note List

    private var noteListColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            if filter == .trash && !store.trashedNotes.isEmpty {
                HStack {
                    Text("最近删除")
                        .font(.app(11, .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    Spacer()
                    Button("全部清空") {
                        showEmptyTrashConfirm = true
                    }
                    .buttonStyle(.plain)
                    .font(.app(11, .bold))
                    .foregroundStyle(Palette.danger)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                Divider().overlay(Palette.line)
            }

            if filteredNotes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: filter == .trash ? "trash" : "note.text")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Palette.accent.opacity(0.65))
                    Text(emptyListTitle)
                        .font(.app(13, .semibold))
                        .foregroundStyle(Palette.ink)
                    Text(emptyListSubtitle)
                        .font(.app(11, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(bucketedNotes) { bucket in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(bucket.title)
                                    .font(.app(10.5, .bold))
                                    .foregroundStyle(Palette.inkTertiary)
                                    .padding(.horizontal, 6)

                                ForEach(bucket.items) { note in
                                    noteListCell(note)
                                }
                            }
                        }
                    }
                    .padding(9)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxHeight: .infinity)
        .cardSurface(radius: 20)
    }

    private func noteListCell(_ note: NoteItem) -> some View {
        let isSelected = (selectedNote?.id == note.id)
        return Button {
            commands.selectedNoteID = note.id
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if note.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Palette.amber)
                    }
                    Text(note.displayTitle)
                        .font(.app(13, .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let mood = note.mood {
                        Text(mood.emoji)
                            .font(.system(size: 12))
                            .help("心情：\(mood.label)")
                    }
                }

                HStack(spacing: 5) {
                    Text(shortDateLabel(note.entryDate))
                        .font(.number(10, .semibold))
                        .foregroundStyle(isSelected ? Palette.accentStrong : Palette.inkSecondary)
                    Text(note.previewSnippet)
                        .font(.app(11, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }

                HStack(spacing: 5) {
                    HStack(spacing: 3) {
                        Image(systemName: note.kind.icon)
                            .font(.system(size: 8.5, weight: .semibold))
                        Text(note.kind.shortTitle)
                            .font(.app(9.5, .semibold))
                    }
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Palette.accentSoft.opacity(0.8)))

                    if let fid = note.folderID,
                       let folder = store.noteFolders.first(where: { $0.id == fid }) {
                        HStack(spacing: 2) {
                            Image(systemName: "folder")
                                .font(.system(size: 8))
                            Text(folder.name)
                                .font(.app(9.5, .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Palette.inkTertiary)
                    }

                    ForEach(note.extractedTags.prefix(2), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.app(9.5, .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(isSelected ? Palette.accentSoft.opacity(0.85) : Palette.cardSoft.opacity(0.45))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(isSelected ? Palette.accent.opacity(0.32) : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            noteContextMenu(for: note)
        }
    }

    // MARK: Gallery Grid + Editor view (macOS Notes Gallery style)

    private var galleryAndEditorSplit: some View {
        VStack(spacing: 12) {
            if filteredNotes.isEmpty {
                noteListColumn
            } else {
                ScrollView(.vertical) {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 185, maximum: 260), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(filteredNotes) { note in
                            galleryCard(note)
                        }
                    }
                    .padding(12)
                }
                .frame(maxHeight: 220)
                .cardSurface(radius: 20)

                editorPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func galleryCard(_ note: NoteItem) -> some View {
        let isSelected = (selectedNote?.id == note.id)
        return Button {
            commands.selectedNoteID = note.id
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    if note.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Palette.amber)
                    }
                    Text(note.displayTitle)
                        .font(.app(13, .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if let mood = note.mood {
                        Text(mood.badgeText)
                            .font(.app(9.5, .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Palette.card))
                    }
                }

                Text(note.previewSnippet)
                    .font(.app(11, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .topLeading)

                HStack(spacing: 6) {
                    Text(shortDateLabel(note.entryDate))
                        .font(.number(9.5, .semibold))
                        .foregroundStyle(Palette.inkTertiary)
                    Spacer()
                    Text(note.kind.shortTitle)
                        .font(.app(9.5, .semibold))
                        .foregroundStyle(Palette.accentStrong)
                }
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? Palette.accentSoft.opacity(0.85) : Palette.cardSoft.opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? Palette.accent : Palette.line.opacity(0.75), lineWidth: isSelected ? 1.4 : 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            noteContextMenu(for: note)
        }
    }

    // MARK: Right Column — Editor Pane

    @ViewBuilder
    private var editorPane: some View {
        if let note = selectedNote {
            NoteEditorCard(note: note)
                .id(note.id)
        } else {
            VStack(spacing: 12) {
                EmptyHint(
                    icon: "square.and.pencil",
                    title: "写下今天的想法、日记或心情",
                    detail: "像 macOS 备忘录一样随时记录灵感、核对清单与 #标签，\n也可以一键把今日完成的树枝专注记录写入日记。"
                )
                .frame(maxHeight: 200)

                HStack(spacing: 10) {
                    Button {
                        createNewNoteInCurrentContext()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "lightbulb.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("新建想法备忘")
                        }
                    }
                    .buttonStyle(PillButtonStyle(
                        fill: Palette.accent,
                        foreground: Color.white,
                        height: 36,
                        expand: false,
                        fontSize: 12.5
                    ))

                    Button {
                        let diary = store.openOrCreateDiary(for: store.now, includeFocusSummary: true)
                        commands.selectedNoteID = diary.id
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "book.closed.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("写今日日记")
                        }
                    }
                    .buttonStyle(PillButtonStyle(
                        fill: Palette.accentSoft,
                        foreground: Palette.accentStrong,
                        height: 36,
                        expand: false,
                        fontSize: 12.5,
                        stroke: Palette.accent.opacity(0.2)
                    ))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .cardSurface(radius: 24)
        }
    }

    // MARK: Context menu & helpers

    @ViewBuilder
    private func noteContextMenu(for note: NoteItem) -> some View {
        if note.isTrashed {
            Button("放回原处") {
                store.restoreNote(note.id)
            }
            Divider()
            Button("永久删除", role: .destructive) {
                store.deleteNotePermanently(note.id)
                syncSelectionIfNeeded()
            }
        } else {
            Button(note.isPinned ? "取消置顶" : "置顶备忘录") {
                store.toggleNotePin(note.id)
            }
            Menu("类型") {
                ForEach(NoteKind.allCases) { kind in
                    Button(kind.title) {
                        store.setNoteKind(note.id, kind: kind)
                    }
                }
            }
            Menu("移动到文件夹") {
                Button("无文件夹") {
                    store.setNoteFolder(note.id, folderID: nil)
                }
                if !store.noteFolders.isEmpty {
                    Divider()
                    ForEach(store.noteFolders) { folder in
                        Button(folder.name) {
                            store.setNoteFolder(note.id, folderID: folder.id)
                        }
                    }
                }
            }
            Divider()
            Button("移到「最近删除」", role: .destructive) {
                store.trashNote(note.id)
                syncSelectionIfNeeded()
            }
        }
    }

    private func createNewNoteInCurrentContext() {
        var defaultKind: NoteKind = .idea
        var defaultFolder: UUID?
        switch filter {
        case .kind(let k):
            defaultKind = k
        case .folder(let fid):
            defaultFolder = fid
        case .trash:
            filter = .all
        default:
            break
        }
        let created = store.createNote(
            kind: defaultKind,
            folderID: defaultFolder,
            entryDate: store.now
        )
        commands.selectedNoteID = created.id
    }

    private func syncSelectionIfNeeded() {
        if let id = commands.selectedNoteID,
           filteredNotes.contains(where: { $0.id == id }) {
            return
        }
        commands.selectedNoteID = filteredNotes.first?.id
    }

    private var currentCollectionTitle: String {
        switch filter {
        case .all: return "备忘录"
        case .pinned: return "置顶备忘"
        case .kind(let k): return k.title
        case .folder(let id):
            return store.noteFolders.first(where: { $0.id == id })?.name ?? "文件夹"
        case .trash: return "最近删除"
        }
    }

    private var emptyListTitle: String {
        if !searchText.isEmpty || selectedTag != nil {
            return "没有匹配的记录"
        }
        if filter == .trash {
            return "最近删除为空"
        }
        return "还没有记录"
    }

    private var emptyListSubtitle: String {
        if !searchText.isEmpty || selectedTag != nil {
            return "试试换个关键词，或清除筛选条件。"
        }
        if filter == .trash {
            return "删除的备忘录会暂存在这里，方便误删时找回。"
        }
        return "点右上角「新建」或「今日日记」开始记录。"
    }

    private var bucketedNotes: [NoteDateBucket] {
        if filter == .trash {
            return [NoteDateBucket(id: "trash", title: "已删除", items: filteredNotes)]
        }

        let pinned = filteredNotes.filter(\.isPinned)
        let unpinned = filteredNotes.filter { !$0.isPinned }

        let todayStart = calendar.startOfDay(for: store.now)
        let yesterdayStart = calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
        let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: todayStart) ?? todayStart
        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: todayStart) ?? todayStart

        var todayItems: [NoteItem] = []
        var yesterdayItems: [NoteItem] = []
        var weekItems: [NoteItem] = []
        var monthItems: [NoteItem] = []
        var olderItems: [NoteItem] = []

        for item in unpinned {
            let ref = item.updatedAt
            if ref >= todayStart {
                todayItems.append(item)
            } else if ref >= yesterdayStart {
                yesterdayItems.append(item)
            } else if ref >= sevenDaysAgo {
                weekItems.append(item)
            } else if ref >= thirtyDaysAgo {
                monthItems.append(item)
            } else {
                olderItems.append(item)
            }
        }

        var buckets: [NoteDateBucket] = []
        if !pinned.isEmpty { buckets.append(NoteDateBucket(id: "pinned", title: "置顶", items: pinned)) }
        if !todayItems.isEmpty { buckets.append(NoteDateBucket(id: "today", title: "今天", items: todayItems)) }
        if !yesterdayItems.isEmpty { buckets.append(NoteDateBucket(id: "yesterday", title: "昨天", items: yesterdayItems)) }
        if !weekItems.isEmpty { buckets.append(NoteDateBucket(id: "7d", title: "过去 7 天", items: weekItems)) }
        if !monthItems.isEmpty { buckets.append(NoteDateBucket(id: "30d", title: "过去 30 天", items: monthItems)) }
        if !olderItems.isEmpty { buckets.append(NoteDateBucket(id: "older", title: "更早", items: olderItems)) }
        return buckets
    }

    private func shortDateLabel(_ date: Date) -> String {
        if calendar.isDateInToday(date) {
            return date.zhTime
        }
        if calendar.isDateInYesterday(date) {
            return "昨天"
        }
        return date.formatted(.dateTime.month(.defaultDigits).day().locale(Locale(identifier: "zh_CN")))
    }
}

// MARK: - Rich Note & Diary Editor Card

private struct NoteEditorCard: View {
    let note: NoteItem
    @EnvironmentObject private var store: AppStore

    @State private var titleDraft: String
    @State private var bodyDraft: String
    @State private var editorInsertion: MarkdownInsertionRequest?
    @AppStorage("shuzhi.markdown.liveMode") private var isLiveMode = true

    init(note: NoteItem) {
        self.note = note
        _titleDraft = State(initialValue: note.title)
        _bodyDraft = State(initialValue: note.body)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            editorTopBar
            moodAndMetaStrip
            Divider().overlay(Palette.line.opacity(0.8))

            VStack(alignment: .leading, spacing: 10) {
                TextField("标题（留空则自动取首行）…", text: $titleDraft)
                    .textFieldStyle(.plain)
                    .font(.app(21, .bold))
                    .foregroundStyle(Palette.ink)
                    .disabled(note.isTrashed)
                    .padding(.horizontal, 6)
                    .onChange(of: titleDraft) { newValue in
                        store.updateNoteTitle(note.id, title: newValue)
                    }

                if !unreferencedAttachments.isEmpty {
                    attachmentGalleryStrip
                }

                if !note.checklist.isEmpty {
                    ScrollView(.vertical) {
                        checklistSection
                    }
                    .frame(maxHeight: 130)
                }

                MarkdownNoteEditor(
                    text: $bodyDraft,
                    isDisabled: note.isTrashed,
                    externalInsertion: $editorInsertion,
                    onSaveInlineImage: { data, filename in
                        try? store.attachImageToNote(note.id, imageData: data, filename: filename)?.relativePath
                    }
                )
                .onChange(of: bodyDraft) { newValue in
                    store.updateNoteBody(note.id, body: newValue)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider().overlay(Palette.line.opacity(0.75))
            editorFooterBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardSurface(radius: 24)
        .onChange(of: note.body) { externalBody in
            if externalBody != bodyDraft {
                bodyDraft = externalBody
            }
        }
        .onChange(of: note.title) { externalTitle in
            if externalTitle != titleDraft {
                titleDraft = externalTitle
            }
        }
    }

    private var editorTopBar: some View {
        HStack(spacing: 8) {
            DatePicker(
                "",
                selection: Binding(
                    get: { note.entryDate },
                    set: { store.setNoteEntryDate(note.id, entryDate: $0) }
                ),
                displayedComponents: [.date]
            )
            .labelsHidden()
            .datePickerStyle(.compact)
            .disabled(note.isTrashed)
            .help("这篇日记/备忘所属日期（也会同步展示在对应日期的日历上）")

            Text("编辑于 \(note.updatedAt.zhTime)")
                .font(.app(10.5, .medium))
                .foregroundStyle(Palette.inkTertiary)
                .lineLimit(1)

            Spacer(minLength: 4)

            if note.isTrashed {
                Button {
                    store.restoreNote(note.id)
                } label: {
                    Label("恢复备忘", systemImage: "arrow.uturn.backward")
                        .font(.app(11.5, .semibold))
                        .foregroundStyle(Palette.accentStrong)
                        .padding(.horizontal, 10)
                        .frame(height: 27)
                        .background(Capsule().fill(Palette.accentSoft))
                }
                .buttonStyle(.plain)

                Button {
                    store.deleteNotePermanently(note.id)
                } label: {
                    Image(systemName: "trash.slash")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.danger)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Palette.dangerSoft))
                }
                .buttonStyle(.plain)
                .help("彻底删除")
            } else {
                Button {
                    pickOrPasteImageAttachment()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("插图")
                            .font(.app(11, .semibold))
                    }
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(Capsule().fill(Palette.cardSoft))
                }
                .buttonStyle(.plain)
                .help("从本机选择图片或粘贴剪贴板截图作为备忘附件")

                Button {
                    _ = store.addNoteChecklistItem(note.id)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checklist")
                            .font(.system(size: 11, weight: .semibold))
                        Text("清单")
                            .font(.app(11, .semibold))
                    }
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(Capsule().fill(Palette.cardSoft))
                }
                .buttonStyle(.plain)
                .help("插入可勾选的待办核对清单")

                Button {
                    insertFocusSummary()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "leaf.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text("插入专注小结")
                            .font(.app(11, .semibold))
                    }
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(Capsule().fill(Palette.accentSoft))
                }
                .buttonStyle(.plain)
                .help("将当天完成的树枝任务与专注分钟数插入正文")

                Button {
                    store.toggleNotePin(note.id)
                } label: {
                    Image(systemName: note.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(note.isPinned ? Palette.amber : Palette.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(note.isPinned ? Palette.amberSoft : Palette.cardSoft))
                }
                .buttonStyle(.plain)
                .help(note.isPinned ? "取消置顶" : "置顶这篇备忘录")

                Button {
                    store.trashNote(note.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Palette.cardSoft))
                }
                .buttonStyle(.plain)
                .help("移到最近删除")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var moodAndMetaStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Menu {
                    ForEach(NoteKind.allCases) { k in
                        Button {
                            store.setNoteKind(note.id, kind: k)
                        } label: {
                            Label(k.title, systemImage: k.icon)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: note.kind.icon)
                            .font(.system(size: 10, weight: .semibold))
                        Text(note.kind.title)
                            .font(.app(11, .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7.5, weight: .bold))
                    }
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(Capsule().fill(Palette.accentSoft))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(note.isTrashed)

                Menu {
                    Button("无文件夹") {
                        store.setNoteFolder(note.id, folderID: nil)
                    }
                    if !store.noteFolders.isEmpty {
                        Divider()
                        ForEach(store.noteFolders) { folder in
                            Button(folder.name) {
                                store.setNoteFolder(note.id, folderID: folder.id)
                            }
                        }
                    }
                } label: {
                    let folderName = note.folderID.flatMap { id in
                        store.noteFolders.first(where: { $0.id == id })?.name
                    } ?? "文件夹"
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(folderName)
                            .font(.app(11, .medium))
                    }
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(Capsule().fill(Palette.cardSoft))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(note.isTrashed)

                Rectangle()
                    .fill(Palette.line)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)

                ForEach(NoteMood.allCases) { mood in
                    let active = (note.mood == mood)
                    Button {
                        store.setNoteMood(note.id, mood: active ? nil : mood)
                    } label: {
                        Text(mood.badgeText)
                            .font(.app(11, active ? .bold : .medium))
                            .foregroundStyle(active ? Palette.accentStrong : Palette.inkSecondary)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(
                                Capsule().fill(active ? Palette.accentSoft : Palette.cardSoft.opacity(0.65))
                            )
                            .overlay(
                                Capsule().stroke(active ? Palette.accent.opacity(0.35) : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(note.isTrashed)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 9)
        }
    }

    private var checklistSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(note.checklist) { item in
                ChecklistItemRow(
                    noteID: note.id,
                    item: item,
                    disabled: note.isTrashed
                )
            }

            if !note.isTrashed {
                Button {
                    _ = store.addNoteChecklistItem(note.id)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 11.5))
                        Text("继续添加清单项")
                            .font(.app(11.5, .semibold))
                    }
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.top, 2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Palette.cardSoft.opacity(0.6))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Palette.line.opacity(0.75), lineWidth: 1)
        )
    }

    private var editorFooterBar: some View {
        HStack(spacing: 8) {
            Text("\(note.characterCount) 字")
                .font(.number(10.5, .medium))
                .foregroundStyle(Palette.inkTertiary)

            if !note.checklist.isEmpty {
                Text("· 清单 \(note.checklist.filter(\.isChecked).count)/\(note.checklist.count)")
                    .font(.app(10.5, .medium))
                    .foregroundStyle(Palette.inkTertiary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(note.extractedTags, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.app(10, .semibold))
                            .foregroundStyle(Palette.accentStrong)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Palette.accentSoft))
                    }
                }
            }

            Spacer(minLength: 4)

            if !note.isTrashed {
                Button {
                    let prefix = bodyDraft.isEmpty || bodyDraft.hasSuffix(" ") || bodyDraft.hasSuffix("\n") ? "#" : " #"
                    bodyDraft += prefix
                    store.updateNoteBody(note.id, body: bodyDraft)
                } label: {
                    Text("# 标签")
                        .font(.app(10.5, .medium))
                        .foregroundStyle(Palette.inkTertiary)
                }
                .buttonStyle(.plain)

                Text("·")
                    .font(.app(10, .regular))
                    .foregroundStyle(Palette.lineStrong)

                // Typora-style understated footer status-bar toggle for Source / Live mode (⌘/)
                Button {
                    isLiveMode.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 9.5, weight: .medium))
                        if !isLiveMode {
                            Text("源码")
                                .font(.app(10, .medium))
                        }
                    }
                    .foregroundStyle(isLiveMode ? Palette.inkTertiary.opacity(0.8) : Palette.inkSecondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isLiveMode ? "切换为 Markdown 源码视图 (⌘/)" : "返回即时预览视图 (⌘/)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func insertFocusSummary() {
        let block = store.focusSummaryText(for: note.entryDate) + "\n"
        editorInsertion = MarkdownInsertionRequest(
            id: UUID(),
            kind: .block(block, cursorOffsetFromEnd: 0)
        )
    }

    private var unreferencedAttachments: [NoteAttachment] {
        note.attachments.filter { !bodyDraft.contains($0.relativePath) }
    }

    private var attachmentGalleryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(unreferencedAttachments) { att in
                    let fileURL = LocalFileVault.resolveURL(relativePath: att.relativePath)
                    ZStack(alignment: .topTrailing) {
                        Button {
                            if !note.isTrashed {
                                editorInsertion = MarkdownInsertionRequest(
                                    id: UUID(),
                                    kind: .inlineImages([(alt: att.filename, path: att.relativePath)])
                                )
                            } else {
                                NSWorkspace.shared.open(fileURL)
                            }
                        } label: {
                            Group {
                                if let nsImage = NSImage(contentsOf: fileURL) {
                                    Image(nsImage: nsImage)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    VStack(spacing: 3) {
                                        Image(systemName: "photo")
                                            .font(.system(size: 14))
                                        Text(att.filename)
                                            .font(.app(9, .regular))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(Palette.inkTertiary)
                                }
                            }
                            .frame(width: 84, height: 62)
                            .background(Palette.cardSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Palette.line, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("点击在当前光标位置插入此图片：\(att.filename)")

                        if !note.isTrashed {
                            Button {
                                store.removeNoteAttachment(note.id, attachmentID: att.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color.white, Color.black.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                            .offset(x: 4, y: -4)
                        }
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    private func pickOrPasteImageAttachment() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg, .webP, .heic, .gif, .tiff]
        panel.prompt = "插入图片"
        if panel.runModal() == .OK {
            var inserted: [(alt: String, path: String)] = []
            for url in panel.urls {
                if let data = try? Data(contentsOf: url),
                   let att = try? store.attachImageToNote(note.id, imageData: data, filename: url.lastPathComponent) {
                    let alt = url.deletingPathExtension().lastPathComponent
                    inserted.append((alt: alt, path: att.relativePath))
                }
            }
            if !inserted.isEmpty {
                editorInsertion = MarkdownInsertionRequest(
                    id: UUID(),
                    kind: .inlineImages(inserted)
                )
            }
        }
    }
}

private struct ChecklistItemRow: View {
    let noteID: UUID
    let item: NoteChecklistItem
    let disabled: Bool

    @EnvironmentObject private var store: AppStore
    @State private var textDraft: String

    init(noteID: UUID, item: NoteChecklistItem, disabled: Bool) {
        self.noteID = noteID
        self.item = item
        self.disabled = disabled
        _textDraft = State(initialValue: item.text)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                store.toggleNoteChecklistItem(noteID, itemID: item.id)
            } label: {
                ZStack {
                    Circle()
                        .stroke(item.isChecked ? Palette.accent : Palette.lineStrong, lineWidth: 1.5)
                    if item.isChecked {
                        Circle().fill(Palette.accent)
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.white)
                    }
                }
                .frame(width: 17, height: 17)
            }
            .buttonStyle(.plain)
            .disabled(disabled)

            TextField("待办事项…", text: $textDraft)
                .textFieldStyle(.plain)
                .font(.app(13, .regular))
                .foregroundStyle(item.isChecked ? Palette.inkTertiary : Palette.ink)
                .strikethrough(item.isChecked, color: Palette.inkTertiary)
                .disabled(disabled)
                .onChange(of: textDraft) { updated in
                    store.updateNoteChecklistItem(noteID, itemID: item.id, text: updated)
                }
                .onSubmit {
                    if !disabled {
                        _ = store.addNoteChecklistItem(noteID)
                    }
                }

            if !disabled {
                Button {
                    store.removeNoteChecklistItem(noteID, itemID: item.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
            }
        }
        .onChange(of: item.text) { external in
            if external != textDraft {
                textDraft = external
            }
        }
    }
}

// MARK: - Compact Tag Cloud

private struct FlowTagCloud: View {
    let tags: [String]
    let selectedTag: String?
    let onTap: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 4)], alignment: .leading, spacing: 4) {
            ForEach(tags, id: \.self) { tag in
                let active = (selectedTag?.lowercased() == tag.lowercased())
                Button {
                    onTap(tag)
                } label: {
                    Text("#\(tag)")
                        .font(.app(10.5, active ? .bold : .semibold))
                        .foregroundStyle(active ? Palette.accentStrong : Palette.inkSecondary)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .frame(maxWidth: .infinity)
                        .background(
                            Capsule().fill(active ? Palette.accentSoft : Palette.cardSoft)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
