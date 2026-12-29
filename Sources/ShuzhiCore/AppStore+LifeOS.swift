import Foundation

extension AppStore {
    // MARK: - Default seeding & external SKILL.md discovery

    internal func bootstrapLifeOSDefaultsIfNeeded(at date: Date) {
        if knowledgeSpaces.isEmpty {
            knowledgeSpaces = KnowledgeSpace.defaultSpaces(at: date)
        }
        if feedTopics.isEmpty {
            feedTopics = FeedTopic.defaultTopics()
        }
        if newsArticles.isEmpty {
            newsArticles = FeedFetchService.curatedStarterArticles(at: date)
        }
        if githubTrending.isEmpty {
            githubTrending = FeedFetchService.curatedStarterRepos(at: date)
        }
        if agentSkills.isEmpty {
            agentSkills = AgentSkillItem.defaultSkills()
        }
        if skillCandidates.isEmpty {
            skillCandidates = SkillCandidateItem.defaultCandidates()
        }
        mergeDiscoveredExternalSkills()
    }

    public func mergeDiscoveredExternalSkills(additionalDirs: [URL] = []) {
        var dirs = additionalDirs
        let lifeosBuiltin = URL(fileURLWithPath: "/Users/ldh/project/lifeos/agent/skills/builtin", isDirectory: true)
        if FileManager.default.fileExists(atPath: lifeosBuiltin.path) {
            dirs.append(lifeosBuiltin)
        }
        let discovered = SkillManifestLoader.discoverExternalSkills(from: dirs)
        for item in discovered {
            if !agentSkills.contains(where: { $0.name == item.name }) {
                agentSkills.append(item)
            }
        }
    }

    // MARK: - Task Priority

    public func setTaskPriority(_ id: UUID, priority: TaskPriority) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].priority = priority
        saveNow()
    }

    // MARK: - Daily Metrics (1-5 Self-Rating)

    public func dailyMetric(on date: Date) -> DailyMetricEntry {
        let key = DailyMetricEntry.key(for: date, calendar: calendar)
        return dailyMetrics.first(where: { $0.dateKey == key }) ?? DailyMetricEntry(dateKey: key, updatedAt: date)
    }

    public func setDailyMetricScore(
        _ kind: DailyMetricKind,
        score: Int?,
        on date: Date? = nil,
        at timestamp: Date = Date()
    ) {
        let targetDate = date ?? now
        let key = DailyMetricEntry.key(for: targetDate, calendar: calendar)
        if let idx = dailyMetrics.firstIndex(where: { $0.dateKey == key }) {
            let current = dailyMetrics[idx].score(for: kind)
            // Tapping the same score toggles it off, matching LifeOS DailyState UX
            let nextScore = (current == score) ? nil : score
            dailyMetrics[idx].setScore(nextScore, for: kind, at: timestamp)
        } else {
            var entry = DailyMetricEntry(dateKey: key, updatedAt: timestamp)
            entry.setScore(score, for: kind, at: timestamp)
            dailyMetrics.append(entry)
        }
        saveNow()
    }

    public func setMetricKindEnabled(_ kind: DailyMetricKind, enabled: Bool) {
        var updated = settings
        if enabled {
            if !updated.enabledMetrics.contains(kind) {
                updated.enabledMetrics.append(kind)
                updated.enabledMetrics.sort {
                    (DailyMetricKind.allCases.firstIndex(of: $0) ?? 0) < (DailyMetricKind.allCases.firstIndex(of: $1) ?? 0)
                }
            }
        } else {
            updated.enabledMetrics.removeAll { $0 == kind }
        }
        updateSettings(updated)
    }

    // MARK: - Explainable Insights Queries

    public func moodInsight(days: Int) -> ExplainableInsightCardData {
        InsightEngine.buildMoodInsight(days: days, now: now, metrics: dailyMetrics, notes: notes, calendar: calendar)
    }

    public func energyLoadInsight(days: Int) -> ExplainableInsightCardData {
        InsightEngine.buildEnergyLoadInsight(days: days, now: now, metrics: dailyMetrics, tasks: tasks, records: records, calendar: calendar)
    }

    public func taskCompletionInsight(days: Int) -> ExplainableInsightCardData {
        InsightEngine.buildTaskCompletionInsight(days: days, now: now, tasks: tasks, calendar: calendar)
    }

    public func journalStreakInsight(days: Int) -> ExplainableInsightCardData {
        InsightEngine.buildJournalAndFocusStreakInsight(days: days, now: now, notes: notes, records: records, calendar: calendar)
    }

    // MARK: - Note Image Attachments

    @discardableResult
    public func attachImageToNote(
        _ noteID: UUID,
        imageData: Data,
        filename: String,
        rootDirectory: URL = LocalFileVault.defaultRootDirectory,
        at date: Date = Date()
    ) throws -> NoteAttachment? {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return nil }
        let attachment = try LocalFileVault.saveNoteAttachment(
            data: imageData,
            originalFilename: filename,
            rootDirectory: rootDirectory
        )
        notes[idx].attachments.append(attachment)
        notes[idx].updatedAt = date
        saveNow()
        return attachment
    }

    public func removeNoteAttachment(
        _ noteID: UUID,
        attachmentID: UUID,
        rootDirectory: URL = LocalFileVault.defaultRootDirectory,
        at date: Date = Date()
    ) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }),
              let att = notes[idx].attachments.first(where: { $0.id == attachmentID }) else { return }
        LocalFileVault.deleteRelativeFile(att.relativePath, rootDirectory: rootDirectory)
        notes[idx].attachments.removeAll { $0.id == attachmentID }
        notes[idx].updatedAt = date
        saveNow()
    }

    // MARK: - Knowledge Base & Local RAG

    @discardableResult
    public func createKnowledgeSpace(name: String, subtitle: String = "", icon: String = "folder.fill") -> KnowledgeSpace? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let space = KnowledgeSpace(name: String(clean.prefix(36)), subtitle: subtitle, icon: icon, updatedAt: now)
        knowledgeSpaces.append(space)
        saveNow()
        return space
    }

    public func toggleSpaceAgentAccess(spaceID: UUID, agentID: String) {
        guard let idx = knowledgeSpaces.firstIndex(where: { $0.id == spaceID }) else { return }
        if knowledgeSpaces[idx].allowedAgentIDs.contains(agentID) {
            knowledgeSpaces[idx].allowedAgentIDs.removeAll { $0 == agentID }
        } else {
            knowledgeSpaces[idx].allowedAgentIDs.append(agentID)
        }
        saveNow()
    }

    @discardableResult
    public func importKnowledgeFile(
        fileURL: URL,
        spaceID: UUID,
        rootDirectory: URL = LocalFileVault.defaultRootDirectory
    ) -> KnowledgeDocument {
        let docID = UUID()
        let title = fileURL.deletingPathExtension().lastPathComponent
        let ext = fileURL.pathExtension.lowercased()
        let storedRel = LocalFileVault.copyKnowledgeSourceFile(from: fileURL, docID: docID, rootDirectory: rootDirectory)

        do {
            let content = try KnowledgeRAGService.extractText(from: fileURL)
            let chunks = KnowledgeRAGService.chunkDocument(title: title, content: content)
            let doc = KnowledgeDocument(
                id: docID,
                spaceID: spaceID,
                title: title,
                fileType: ext.isEmpty ? "txt" : ext,
                storedRelativePath: storedRel,
                status: .ready,
                chunks: chunks,
                createdAt: now
            )
            knowledgeDocuments.insert(doc, at: 0)
            touchSpace(spaceID)
            recordAudit(actor: "KnowledgeVault", action: "import_document", scope: "\(title) (\(chunks.count) 块)")
            saveNow()
            return doc
        } catch {
            let doc = KnowledgeDocument(
                id: docID,
                spaceID: spaceID,
                title: title,
                fileType: ext,
                storedRelativePath: storedRel,
                status: .failed,
                errorMessage: error.localizedDescription,
                chunks: [],
                createdAt: now
            )
            knowledgeDocuments.insert(doc, at: 0)
            saveNow()
            return doc
        }
    }

    @discardableResult
    public func addKnowledgeMarkdownSnippet(
        title: String,
        content: String,
        spaceID: UUID,
        sourceURL: String? = nil
    ) -> KnowledgeDocument? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanBody.isEmpty else { return nil }
        let chunks = KnowledgeRAGService.chunkDocument(title: cleanTitle, content: cleanBody)
        let doc = KnowledgeDocument(
            spaceID: spaceID,
            title: String(cleanTitle.prefix(100)),
            fileType: "md",
            sourceURL: sourceURL,
            status: .ready,
            chunks: chunks,
            createdAt: now
        )
        knowledgeDocuments.insert(doc, at: 0)
        touchSpace(spaceID)
        recordAudit(actor: "KnowledgeVault", action: "create_snippet", scope: "\(doc.title) (\(chunks.count) 块)")
        saveNow()
        return doc
    }

    public func deleteKnowledgeDocument(_ id: UUID, rootDirectory: URL = LocalFileVault.defaultRootDirectory) {
        guard let doc = knowledgeDocuments.first(where: { $0.id == id }) else { return }
        if let rel = doc.storedRelativePath {
            LocalFileVault.deleteRelativeFile(rel, rootDirectory: rootDirectory)
        }
        knowledgeDocuments.removeAll { $0.id == id }
        saveNow()
    }

    public func searchKnowledge(query: String, spaceID: UUID? = nil, agentID: String? = nil) -> [KnowledgeSearchHit] {
        KnowledgeRAGService.search(
            query: query,
            spaces: knowledgeSpaces,
            documents: knowledgeDocuments,
            filterSpaceID: spaceID,
            agentID: agentID
        )
    }

    private func touchSpace(_ id: UUID) {
        if let idx = knowledgeSpaces.firstIndex(where: { $0.id == id }) {
            knowledgeSpaces[idx].updatedAt = now
        }
    }

    // MARK: - Daily News Feed & GitHub Trending

    public func toggleFeedTopic(_ id: UUID) {
        guard let idx = feedTopics.firstIndex(where: { $0.id == id }) else { return }
        feedTopics[idx].isEnabled.toggle()
        saveNow()
    }

    public func addFeedTopic(name: String, rssURL: String?) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let cleanURL = rssURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        feedTopics.append(FeedTopic(
            name: String(clean.prefix(30)),
            keywords: [clean.lowercased()],
            rssURL: (cleanURL?.isEmpty == false) ? cleanURL : nil,
            isEnabled: true
        ))
        saveNow()
    }

    public func toggleArticleSaved(_ id: UUID) {
        guard let idx = newsArticles.firstIndex(where: { $0.id == id }) else { return }
        newsArticles[idx].isSaved.toggle()
        saveNow()
    }

    @discardableResult
    public func saveArticleToNotes(_ article: NewsArticleItem) -> NoteItem {
        let md = """
        > 来源：[\(article.source)](\(article.url)) · 主题：#\(article.topicName.replacingOccurrences(of: " ", with: ""))

        \(article.summary)

        ### 我的思考
        - 
        """
        return createNote(
            title: article.title,
            body: md,
            kind: .idea,
            entryDate: now,
            at: now
        )
    }

    @discardableResult
    public func saveArticleToKnowledge(_ article: NewsArticleItem, spaceID: UUID? = nil) -> KnowledgeDocument? {
        guard let targetSpace = spaceID ?? knowledgeSpaces.first?.id else { return nil }
        let body = "# \(article.title)\n\n来源：\(article.source) (\(article.url))\n\n\(article.summary)"
        return addKnowledgeMarkdownSnippet(
            title: article.title,
            content: body,
            spaceID: targetSpace,
            sourceURL: article.url
        )
    }

    public func refreshFeedsFromNetwork(githubLanguage: String? = nil) async {
        guard settings.allowWebFeedFetch, !isRefreshingFeed else { return }
        isRefreshingFeed = true
        defer { isRefreshingFeed = false }

        async let fetchedRSS = FeedFetchService.fetchRSSArticles(for: feedTopics)
        async let fetchedGH = try? FeedFetchService.fetchGitHubTrending(language: githubLanguage)

        let rssItems = await fetchedRSS
        let ghItems = await fetchedGH

        if !rssItems.isEmpty {
            let savedExisting = newsArticles.filter(\.isSaved)
            var merged = savedExisting
            for item in rssItems where !merged.contains(where: { $0.url == item.url || $0.title == item.title }) {
                merged.append(item)
            }
            newsArticles = Array(merged.prefix(30))
        }
        if let ghItems, !ghItems.isEmpty {
            githubTrending = ghItems
        }
        recordAudit(actor: "FeedFetcher", action: "refresh_feed", scope: "RSS \(rssItems.count) 条 · GitHub \(ghItems?.count ?? 0) 项")
        saveNow()
    }

    // MARK: - Agent & Skill Governance

    public func toggleAgentSkill(_ name: String) {
        guard let idx = agentSkills.firstIndex(where: { $0.name == name }) else { return }
        agentSkills[idx].isEnabled.toggle()
        recordAudit(
            actor: "User",
            action: agentSkills[idx].isEnabled ? "enable_skill" : "disable_skill",
            scope: agentSkills[idx].displayTitle
        )
        saveNow()
    }

    public func toggleSkillDataScope(skillName: String, scope: AgentDataScope) {
        guard let idx = agentSkills.firstIndex(where: { $0.name == skillName }) else { return }
        if agentSkills[idx].allowedScopes.contains(scope) {
            agentSkills[idx].allowedScopes.removeAll { $0 == scope }
        } else {
            agentSkills[idx].allowedScopes.append(scope)
        }
        recordAudit(
            actor: "User",
            action: "update_skill_permission",
            scope: "\(agentSkills[idx].displayTitle) → \(agentSkills[idx].allowedScopes.map(\.label).joined(separator: ","))"
        )
        saveNow()
    }

    public func decideSkillCandidate(_ id: String, approve: Bool) {
        guard let idx = skillCandidates.firstIndex(where: { $0.id == id }) else { return }
        skillCandidates[idx].status = approve ? "approved" : "rejected"
        if approve {
            let cand = skillCandidates[idx]
            if !agentSkills.contains(where: { $0.name == cand.name }) {
                agentSkills.append(AgentSkillItem(
                    name: cand.name,
                    displayTitle: cand.name,
                    description: cand.description,
                    permission: "propose",
                    triggers: [cand.name],
                    isEnabled: true,
                    allowedScopes: [.tasks],
                    isBuiltin: false
                ))
            }
        }
        recordAudit(actor: "User", action: approve ? "approve_candidate_skill" : "reject_candidate_skill", scope: skillCandidates[idx].name)
        saveNow()
    }

    // MARK: - Controlled AI Companion & Multi-Model Factory Execution

    public var activeAIProfile: AIProviderProfile {
        settings.profile(for: settings.activeLLMProvider)
    }

    /// Sends a user query through:
    /// 1. Deterministic Psychological Safety Guard
    /// 2. Skill matching & strict Data Scope Permission Trimming
    /// 3. `LLMClientFactory.makeClient(...)` (DeepSeek / Qwen / Doubao / Ollama / Local)
    /// 4. Optional non-destructive `TaskActionProposal` (never mutates tasks without confirmation)
    /// 5. Immutable local Audit Log
    public func sendCompanionQuery(_ rawQuery: String, customClient: (any LLMClient)? = nil) async {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isCompanionThinking else { return }

        let userMsg = CompanionChatMessage(role: .user, text: query, createdAt: Date())
        companionMessages.append(userMsg)
        saveNow()

        // Step 1: High-risk psychological safety gate (deterministic, never bypassed)
        if let safetyText = PsychSafetyGuard.checkHighRiskSignal(in: query) {
            let safeReply = CompanionChatMessage(
                role: .assistant,
                text: safetyText,
                agentName: "安全守护（非医疗）",
                providerBadge: "本地安全规则",
                citations: [],
                proposal: nil,
                isSafetyNotice: true
            )
            companionMessages.append(safeReply)
            recordAudit(actor: "PsychSafetyGuard", action: "high_risk_interception", scope: "已拦截高风险输入并展示援助热线")
            saveNow()
            return
        }

        isCompanionThinking = true
        defer { isCompanionThinking = false }

        // Step 2: Select enabled expert skill or default Supervisor
        let matchedSkill = agentSkills.first(where: { skill in
            skill.isEnabled && skill.triggers.contains(where: { query.localizedCaseInsensitiveContains($0) })
        }) ?? agentSkills.first(where: { $0.isEnabled && $0.name == "daily-plan" })

        let allowedScopes = Set(matchedSkill?.allowedScopes ?? [.tasks, .metrics])
        let built = buildAuthorizedContext(for: query, allowedScopes: allowedScopes, skillID: matchedSkill?.name)

        // Step 3: Build concrete LLMClient via Factory Pattern
        let profile = activeAIProfile
        let client: any LLMClient
        if let customClient {
            client = customClient
        } else if profile.provider.requiresAPIKey && !LLMKeychainStore.hasConfiguredKey(for: profile.provider) {
            // Gracefully fall back to OfflineHeuristicLLMClient so out-of-the-box clicks always work,
            // while tagging the badge clearly so the user knows no fake cloud call was made.
            client = OfflineHeuristicLLMClient()
        } else {
            client = LLMClientFactory.makeClient(profile: profile)
        }

        let systemPrompt = """
        你是「树枝（LifeOS 融合版）」的温和个人生活与专注助手。
        规则：
        1. 用简洁、克制、非评判的中文回答，不编造未在已授权上下文中出现的事实。
        2. 情绪相关内容必须保持非医疗定位，绝不做出医学诊断或处方承诺。
        3. 当前调用技能：\(matchedSkill?.displayTitle ?? "主助手")（\(matchedSkill?.instructions ?? "协助梳理今日状态与计划")）。

        【已授权本机上下文】
        \(built.contextText)
        """

        let request = LLMCompletionRequest(
            messages: [
                LLMMessage(role: .system, content: systemPrompt),
                LLMMessage(role: .user, content: query)
            ],
            maxTokens: 700,
            temperature: profile.temperature
        )

        var replyText: String
        var badge: String
        do {
            let response = try await client.complete(request)
            replyText = response.content
            badge = "\(response.provider.shortName) · \(response.model)"
        } catch {
            let fallback = try? await OfflineHeuristicLLMClient().complete(request)
            replyText = (fallback?.content ?? "暂时无法连接模型服务。") + "\n\n（提示：\(error.localizedDescription)）"
            badge = "本地回退"
        }

        // Step 4: Generate pending ActionProposal when scheduling/planning is requested
        let proposal = buildProposalIfAppropriate(for: query, skill: matchedSkill)

        let assistantMsg = CompanionChatMessage(
            role: .assistant,
            text: replyText,
            agentName: matchedSkill?.displayTitle ?? "主助手",
            providerBadge: badge,
            citations: built.citations,
            proposal: proposal
        )
        companionMessages.append(assistantMsg)

        recordAudit(
            actor: matchedSkill?.name ?? "supervisor",
            action: "companion_reply(\(badge))",
            scope: built.citations.map(\.label).joined(separator: ", ").isEmpty ? "无私有数据读取" : built.citations.map(\.label).joined(separator: ", ")
        )
        saveNow()
    }

    public func clearCompanionConversation() {
        companionMessages.removeAll()
        recordAudit(actor: "User", action: "clear_chat", scope: "已清空陪伴对话历史")
        saveNow()
    }

    /// User explicitly confirms a pending AI proposal -> writes task into `tasks` and marks adopted.
    @discardableResult
    public func adoptCompanionProposal(messageID: UUID, customTitle: String? = nil) -> TaskItem? {
        guard let idx = companionMessages.firstIndex(where: { $0.id == messageID }),
              var prop = companionMessages[idx].proposal,
              prop.status == .pending else { return nil }

        if let customTitle, !customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            prop.title = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let created = addTask(
            title: prop.title,
            estimatedPomodoros: prop.estimatedBranches,
            minutesPerBranch: prop.minutesPerBranch,
            plannedDate: prop.targetDate,
            scheduledMinutesOfDay: prop.scheduledMinutesOfDay,
            priority: prop.priority
        )
        prop.status = .adopted
        companionMessages[idx].proposal = prop
        recordAudit(actor: "User", action: "adopt_proposal", scope: "\(prop.title) (\(prop.timeRangeLabel))")
        saveNow()
        return created
    }

    public func ignoreCompanionProposal(messageID: UUID) {
        guard let idx = companionMessages.firstIndex(where: { $0.id == messageID }),
              var prop = companionMessages[idx].proposal,
              prop.status == .pending else { return }
        prop.status = .ignored
        companionMessages[idx].proposal = prop
        recordAudit(actor: "User", action: "ignore_proposal", scope: prop.title)
        saveNow()
    }

    private func buildAuthorizedContext(
        for query: String,
        allowedScopes: Set<AgentDataScope>,
        skillID: String?
    ) -> (contextText: String, citations: [CompanionCitation]) {
        var lines: [String] = []
        var citations: [CompanionCitation] = []

        if allowedScopes.contains(.tasks) {
            let todayList = todayTasks
            let doneCount = todayList.filter(\.isCompleted).count
            let pendingTitles = todayList.filter { !$0.isCompleted }.map(\.title).prefix(5).joined(separator: "、")
            let focusMins = todayFocusSeconds / 60
            lines.append("- 今日专注：已专注 \(focusMins) 分钟，完成 \(todayCompletedBranches) 枝；今日计划完成 \(doneCount)/\(todayList.count) 项。")
            if !pendingTitles.isEmpty {
                lines.append("- 今日待完成计划：\(pendingTitles)")
            }
            citations.append(CompanionCitation(
                label: "今日计划与专注",
                detail: "已读取今日 \(todayList.count) 项任务状态与 \(focusMins) 分钟专注统计。"
            ))
        }

        if allowedScopes.contains(.metrics) {
            let m = dailyMetric(on: now)
            if m.hasAnyScore {
                let parts = DailyMetricKind.allCases.compactMap { k -> String? in
                    guard let s = m.score(for: k) else { return nil }
                    return "\(k.label) \(s)/5"
                }
                lines.append("- 今日状态自评：\(parts.joined(separator: "，"))。")
                citations.append(CompanionCitation(
                    label: "今日状态指标",
                    detail: parts.joined(separator: " · ")
                ))
            }
        }

        // Strict Dual-Gate for private diary/notes: BOTH global setting AND per-skill scope must be enabled!
        if settings.allowNotesForAI && allowedScopes.contains(.notes) {
            let dayNotes = notes(on: now)
            if let latest = dayNotes.first {
                let excerpt = String(latest.body.prefix(360))
                lines.append("- 今日备忘/日记摘录（\(latest.displayTitle)）：\(excerpt)")
                citations.append(CompanionCitation(
                    label: "今日备忘日记",
                    detail: "已由你授权读取《\(latest.displayTitle)》前 360 字。"
                ))
            }
        }

        if allowedScopes.contains(.knowledge) {
            let hits = searchKnowledge(query: query, agentID: skillID)
            if !hits.isEmpty {
                for hit in hits.prefix(2) {
                    lines.append("- 知识库片段《\(hit.documentTitle)》（\(hit.headingPath)）：\(hit.snippet)")
                }
                citations.append(CompanionCitation(
                    label: "个人知识库 (\(min(2, hits.count)) 段)",
                    detail: hits.prefix(2).map { "\($0.spaceName)/\($0.documentTitle)" }.joined(separator: "、")
                ))
            }
        }

        if lines.isEmpty {
            lines.append("- 当前未授权或暂无当日记录。")
        }
        return (lines.joined(separator: "\n"), citations)
    }

    private func buildProposalIfAppropriate(for query: String, skill: AgentSkillItem?) -> TaskActionProposal? {
        let triggersProposal = query.contains("安排")
            || query.contains("计划")
            || query.contains("明天")
            || query.contains("拆解")
            || (skill?.permission == "propose" && (query.contains("学习") || query.contains("复习")))
        guard triggersProposal else { return nil }

        let isTomorrow = query.contains("明天")
        let targetDate = isTomorrow
            ? (calendar.date(byAdding: .day, value: 1, to: now) ?? now)
            : now
        let suggestedTitle: String
        if let firstPending = todayTasks.first(where: { !$0.isCompleted }) {
            suggestedTitle = isTomorrow ? "继续推进：\(firstPending.title)" : "专注推进：\(firstPending.title)"
        } else if query.contains("学习") || query.contains("复习") {
            suggestedTitle = "核心学习主题拆解与第一枝专注"
        } else {
            suggestedTitle = "上午优先完成最关键的一件事"
        }

        let startHour = isTomorrow ? 9 : min(22, max(9, calendar.component(.hour, from: now) + 1))
        return TaskActionProposal(
            title: suggestedTitle,
            targetDate: targetDate,
            scheduledMinutesOfDay: startHour * 60 + 30,
            estimatedBranches: 1,
            minutesPerBranch: settings.focusMinutes,
            priority: .high,
            reason: "建议为待确认状态，点击「采纳」后才会写入你的日历与计划。"
        )
    }

    internal func recordAudit(actor: String, action: String, scope: String) {
        let entry = AgentAuditLogEntry(timestamp: Date(), actor: actor, action: action, scopeSummary: scope)
        auditLogs.insert(entry, at: 0)
        if auditLogs.count > 100 {
            auditLogs = Array(auditLogs.prefix(100))
        }
    }

    // MARK: - Full Data Export (JSON)

    public func exportFullSnapshotData() throws -> Data {
        let snapshot = PersistedState(
            tasks: tasks,
            records: records,
            settings: settings,
            timer: timer,
            selectedTaskID: selectedTaskID,
            notes: notes,
            noteFolders: noteFolders,
            dailyMetrics: dailyMetrics,
            knowledgeSpaces: knowledgeSpaces,
            knowledgeDocuments: knowledgeDocuments,
            feedTopics: feedTopics,
            newsArticles: newsArticles,
            githubTrending: githubTrending,
            agentSkills: agentSkills,
            skillCandidates: skillCandidates,
            companionMessages: companionMessages,
            auditLogs: auditLogs
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(snapshot)
    }
}
