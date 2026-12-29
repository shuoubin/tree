import SwiftUI
import ShuzhiCore

struct AICompanionSidebar: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    @State private var draft = ""
    @State private var expandedCitationMessageIDs: Set<UUID> = []
    @State private var editingProposalMessageID: UUID?
    @State private var editingProposalTitle = ""

    private let quickPrompts = ["总结今天", "安排明天", "找出未完成", "周回顾"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            sidebarHeader
            Divider().overlay(Palette.line.opacity(0.75))

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 11) {
                        if store.companionMessages.isEmpty {
                            introCard
                        } else {
                            ForEach(store.companionMessages) { msg in
                                messageRow(msg)
                                    .id(msg.id)
                            }
                        }

                        if store.isCompanionThinking {
                            HStack(spacing: 7) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("正在按已授权范围整理回答…")
                                    .font(.app(11.5, .medium))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.cardSoft))
                        }
                    }
                    .padding(14)
                }
                .scrollIndicators(.hidden)
                .onChange(of: store.companionMessages.count) { _ in
                    if let lastID = store.companionMessages.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }

            Divider().overlay(Palette.line.opacity(0.75))
            inputArea
        }
        .frame(width: 298)
        .frame(maxHeight: .infinity)
        .background(Palette.card)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Palette.line.opacity(0.8))
                .frame(width: 1)
        }
    }

    private var sidebarHeader: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(Palette.accentSoft)
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.accentStrong)
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text("陪伴助手")
                    .font(.app(14, .bold))
                    .foregroundStyle(Palette.ink)
                Button {
                    commands.showMain(.settings)
                } label: {
                    HStack(spacing: 3) {
                        Text(providerStatusText)
                            .font(.app(10, .semibold))
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundStyle(Palette.accentStrong)
                }
                .buttonStyle(.plain)
                .help("点击前往「设置 → AI 模型」切换 DeepSeek / 通义千问 / 豆包 / Ollama")
            }

            Spacer(minLength: 4)

            if !store.companionMessages.isEmpty {
                Button {
                    store.clearCompanionConversation()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("清空本次对话")
            }

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    commands.companionSidebarOpen = false
                }
            } label: {
                Image(systemName: "sidebar.trailing")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Palette.cardSoft))
            }
            .buttonStyle(.plain)
            .help("收起陪伴助手侧栏")
        }
        .padding(.horizontal, 14)
        .padding(.top, 38)
        .padding(.bottom, 10)
    }

    private var providerStatusText: String {
        let p = store.settings.activeLLMProvider
        if p.requiresAPIKey && !LLMKeychainStore.hasConfiguredKey(for: p) {
            return "\(p.shortName)（未填 Key · 本地回退）"
        }
        return "\(p.shortName) · \(store.activeAIProfile.effectiveModel)"
    }

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("温和观察，受控建议")
                .font(.app(13.5, .bold))
                .foregroundStyle(Palette.ink)
            Text("助手仅读取你在「Agent 中心 / 设置」中显式授权的数据范围。所有时间块与任务建议都需要你点击「采纳」后才会写入计划。")
                .font(.app(11.5, .regular))
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(3)

            Text("可以直接试试：")
                .font(.app(11, .semibold))
                .foregroundStyle(Palette.inkTertiary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(quickPrompts, id: \.self) { item in
                    Button {
                        submit(item)
                    } label: {
                        Text(item)
                            .font(.app(11.5, .semibold))
                            .foregroundStyle(Palette.accentStrong)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(Capsule().fill(Palette.accentSoft))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.cardSoft.opacity(0.65)))
    }

    private func messageRow(_ msg: CompanionChatMessage) -> some View {
        VStack(alignment: msg.role == .user ? .trailing : .leading, spacing: 6) {
            if msg.role == .assistant {
                HStack(spacing: 5) {
                    Text(msg.agentName ?? "陪伴助手")
                        .font(.app(10, .bold))
                        .foregroundStyle(msg.isSafetyNotice ? Palette.danger : Palette.accentStrong)
                    if let badge = msg.providerBadge {
                        Text("· \(badge)")
                            .font(.app(9.5, .medium))
                            .foregroundStyle(Palette.inkTertiary)
                            .lineLimit(1)
                    }
                }
            }

            Text(msg.text)
                .font(.app(12.5, .regular))
                .foregroundStyle(msg.role == .user ? Color.white : Palette.ink)
                .lineSpacing(3.5)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(bubbleFill(for: msg))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(msg.isSafetyNotice ? Palette.danger.opacity(0.3) : Color.clear, lineWidth: 1)
                )

            if !msg.citations.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        if expandedCitationMessageIDs.contains(msg.id) {
                            expandedCitationMessageIDs.remove(msg.id)
                        } else {
                            expandedCitationMessageIDs.insert(msg.id)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "shield.lefthalf.filled")
                                .font(.system(size: 9, weight: .semibold))
                            Text("引用依据：\(msg.citations.map(\.label).joined(separator: "、"))")
                                .font(.app(10, .semibold))
                                .lineLimit(1)
                            Image(systemName: expandedCitationMessageIDs.contains(msg.id) ? "chevron.up" : "chevron.down")
                                .font(.system(size: 7.5, weight: .bold))
                        }
                        .foregroundStyle(Palette.inkSecondary)
                    }
                    .buttonStyle(.plain)

                    if expandedCitationMessageIDs.contains(msg.id) {
                        ForEach(msg.citations) { c in
                            Text("• \(c.label)：\(c.detail)")
                                .font(.app(10, .regular))
                                .foregroundStyle(Palette.inkTertiary)
                        }
                    }
                }
                .padding(.horizontal, 4)
            }

            if let proposal = msg.proposal {
                proposalCard(proposal, messageID: msg.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: msg.role == .user ? .trailing : .leading)
    }

    private func bubbleFill(for msg: CompanionChatMessage) -> Color {
        if msg.role == .user { return Palette.accent }
        if msg.isSafetyNotice { return Palette.dangerSoft }
        return Palette.cardSoft
    }

    private func proposalCard(_ proposal: TaskActionProposal, messageID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("时间块提案")
                    .font(.app(10, .bold))
                    .foregroundStyle(Palette.accentStrong)
                Spacer()
                Text(proposal.timeRangeLabel)
                    .font(.number(10, .bold))
                    .foregroundStyle(Palette.inkSecondary)
            }

            if proposal.status == .pending {
                if editingProposalMessageID == messageID {
                    HStack(spacing: 6) {
                        TextField("任务名称", text: $editingProposalTitle)
                            .textFieldStyle(.plain)
                            .font(.app(12, .medium))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Palette.card))
                        Button("保存采纳") {
                            _ = store.adoptCompanionProposal(messageID: messageID, customTitle: editingProposalTitle)
                            editingProposalMessageID = nil
                        }
                        .buttonStyle(.plain)
                        .font(.app(10.5, .bold))
                        .foregroundStyle(Palette.accentStrong)
                    }
                } else {
                    Text(proposal.title)
                        .font(.app(12, .bold))
                        .foregroundStyle(Palette.ink)
                    Text("\(proposal.estimatedBranches) 枝 × \(proposal.minutesPerBranch) 分钟 · 优先级\(proposal.priority.label)")
                        .font(.app(10, .regular))
                        .foregroundStyle(Palette.inkSecondary)

                    HStack(spacing: 6) {
                        Button {
                            _ = store.adoptCompanionProposal(messageID: messageID)
                        } label: {
                            Label("采纳", systemImage: "checkmark.circle.fill")
                                .font(.app(10.5, .bold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(Capsule().fill(Palette.accent))
                        }
                        .buttonStyle(.plain)

                        Button {
                            editingProposalTitle = proposal.title
                            editingProposalMessageID = messageID
                        } label: {
                            Text("编辑")
                                .font(.app(10.5, .semibold))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(Capsule().fill(Palette.card))
                        }
                        .buttonStyle(.plain)

                        Button {
                            store.ignoreCompanionProposal(messageID: messageID)
                        } label: {
                            Text("忽略")
                                .font(.app(10.5, .medium))
                                .foregroundStyle(Palette.inkTertiary)
                                .padding(.horizontal, 8)
                                .frame(height: 24)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if proposal.status == .adopted {
                Label("已采纳并写入计划：\(proposal.title)", systemImage: "checkmark.seal.fill")
                    .font(.app(10.5, .semibold))
                    .foregroundStyle(Palette.accentStrong)
            } else {
                Text("已忽略该提案，未修改你的计划")
                    .font(.app(10.5, .regular))
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.accentFaint))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Palette.accent.opacity(0.38), style: StrokeStyle(lineWidth: 1, dash: [4, 2]))
        )
    }

    private var inputArea: some View {
        VStack(alignment: .leading, spacing: 7) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(quickPrompts, id: \.self) { p in
                        Button {
                            submit(p)
                        } label: {
                            Text(p)
                                .font(.app(10.5, .semibold))
                                .foregroundStyle(Palette.inkSecondary)
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(Capsule().fill(Palette.cardSoft))
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isCompanionThinking)
                    }
                }
            }

            HStack(spacing: 6) {
                TextField("问问今天、请求拆解任务…", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.ink)
                    .onSubmit {
                        submit(draft)
                    }

                Button {
                    submit(draft)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle().fill(canSend ? Palette.accent : Palette.inkTertiary.opacity(0.4))
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.cardSoft))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Palette.line, lineWidth: 1))

            HStack(spacing: 4) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 8.5))
                Text("非医疗服务 · 对话与提案仅保存在本机")
                    .font(.app(9.5, .regular))
            }
            .foregroundStyle(Palette.inkTertiary)
        }
        .padding(12)
    }

    private var canSend: Bool {
        !store.isCompanionThinking && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !store.isCompanionThinking else { return }
        if raw == draft {
            draft = ""
        }
        Task {
            await store.sendCompanionQuery(q)
        }
    }
}
