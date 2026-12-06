import Combine
import Foundation

nonisolated enum GroupAccessFeedback {
    static func message(_ error: Error) -> String {
        if (error as? APIError) == .unauthorized {
            return String(localized: "You no longer have access to this group. Return to group details to check your membership.")
        }
        return error.localizedDescription
    }
}

@MainActor final class GroupMembersViewModel: ObservableObject {
    @Published private(set) var members: [GroupMember] = []
    @Published private(set) var nextCursor: Int64?
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var accessLost = false
    let groupID: UUID
    private let service: any GroupCommunityServing
    private var generation = UUID()
    init(groupID: UUID, service: any GroupCommunityServing) { self.groupID = groupID; self.service = service }
    func refresh() async {
        guard !isLoadingMore else { return }
        let stamp = UUID(); generation = stamp
        isLoading = members.isEmpty; isLoadingMore = false
        defer { if generation == stamp { isLoading = false } }
        do {
            var page = try await service.members(groupID: groupID, after: nil)
            var fetched = page.members
            let target = max(members.count, 50)
            while fetched.count < target, let cursor = page.nextCursor {
                try Task.checkCancellation()
                page = try await service.members(groupID: groupID, after: cursor); fetched += page.members
            }
            try Task.checkCancellation()
            guard generation == stamp else { return }
            members = fetched; nextCursor = page.nextCursor; errorMessage = nil; accessLost = false
        } catch is CancellationError { return }
        catch { if generation == stamp { record(error) } }
    }
    func loadMore() async {
        guard !isLoading, !isLoadingMore, !accessLost, let cursor = nextCursor else { return }
        let stamp = generation; isLoadingMore = true
        defer { if generation == stamp { isLoadingMore = false } }
        do {
            let page = try await service.members(groupID: groupID, after: cursor)
            try Task.checkCancellation(); guard generation == stamp else { return }
            let existing = Set(members.map(\.id)); members += page.members.filter { !existing.contains($0.id) }; nextCursor = page.nextCursor
        } catch is CancellationError { return }
        catch { if generation == stamp { record(error) } }
    }
    private func record(_ error: Error) {
        errorMessage = GroupAccessFeedback.message(error)
        if (error as? APIError) == .unauthorized { members = []; nextCursor = nil; accessLost = true }
    }
}

@MainActor final class GroupChatViewModel: ObservableObject {
    @Published var draft = "" { didSet { persist() } }
    @Published private(set) var pending: PendingGroupMessage?
    @Published private(set) var messages: [GroupMessage] = []
    @Published private(set) var nextCursor: Int64?
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var isSending = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var accessLost = false
    let groupID: UUID
    private let service: any GroupCommunityServing
    private let cache: AccountCache?
    private var generation = UUID()
    private var synchronizedSequence: Int64?
    private var active: Bool { cache?.isActive ?? true }
    private var key: String { "group-chat-draft:" + groupID.uuidString }
    private struct Snapshot: Codable { let draft: String; let pending: PendingGroupMessage? }
    var canSend: Bool { active && !accessLost && !isSending && pending == nil && GroupMessageValidation.normalized(draft) != nil }
    init(groupID: UUID, service: any GroupCommunityServing, cache: AccountCache? = nil) {
        self.groupID = groupID; self.service = service; self.cache = cache
        do {
            if let saved = try cache?.load(Snapshot.self, key: key) { draft = saved.draft; pending = saved.pending }
        } catch { errorMessage = error.localizedDescription }
    }
    func refresh() async {
        guard active, !isLoadingMore else { return }
        let stamp = UUID(); generation = stamp
        isLoading = messages.isEmpty; defer { if generation == stamp { isLoading = false } }
        do {
            var page = try await service.groupMessages(groupID: groupID, before: nil)
            var fetched = page.messages
            let initialCursor = page.nextCursor
            while let newest = synchronizedSequence, let cursor = page.nextCursor,
                  let oldest = page.messages.first?.sequence, oldest > newest {
                try Task.checkCancellation()
                page = try await service.groupMessages(groupID: groupID, before: cursor); fetched += page.messages
            }
            try Task.checkCancellation(); guard active, generation == stamp else { return }
            if synchronizedSequence == nil { nextCursor = initialCursor }
            merge(fetched); synchronizedSequence = fetched.map(\.sequence).max() ?? synchronizedSequence
            accessLost = false; errorMessage = nil
        } catch is CancellationError { return }
        catch { if active, generation == stamp { record(error) } }
    }
    func loadMore() async {
        guard active, !accessLost, !isLoadingMore, let cursor = nextCursor else { return }
        let stamp = generation; isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await service.groupMessages(groupID: groupID, before: cursor)
            try Task.checkCancellation(); guard active, generation == stamp else { return }
            merge(page.messages); nextCursor = page.nextCursor
        } catch is CancellationError { return }
        catch { if active { record(error) } }
    }
    func retry(_ id: UUID) async {
        guard pending?.id == id else { return }
        await send()
    }
    func send() async {
        guard active, !isSending, !accessLost else { return }
        if pending == nil {
            guard let body = GroupMessageValidation.normalized(draft) else { return }
            pending = PendingGroupMessage(id: UUID(), body: body)
            guard persist() else { pending = nil; return }
            draft = ""
        }
        guard let message = pending else { return }
        isSending = true
        defer { isSending = false }
        do {
            let saved = try await service.sendGroupMessage(groupID: groupID, clientID: message.id, body: message.body)
            try Task.checkCancellation(); guard active, !accessLost else { return }
            merge([saved]); pending = nil; errorMessage = nil; persist()
        } catch is CancellationError { return }
        catch { if active { record(error); persist() } }
    }
    private func merge(_ fetched: [GroupMessage]) {
        var combined = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })
        for message in fetched { combined[message.id] = message }
        messages = combined.values.sorted { $0.sequence < $1.sequence }
        if let pending, fetched.contains(where: { $0.isMine && $0.clientID == pending.id }) { self.pending = nil; persist() }
    }
    private func record(_ error: Error) {
        errorMessage = GroupAccessFeedback.message(error)
        if (error as? APIError) == .unauthorized { messages = []; pending = nil; draft = ""; nextCursor = nil; synchronizedSequence = nil; accessLost = true; persist() }
    }
    @discardableResult private func persist() -> Bool {
        guard active else { return false }
        do { try cache?.save(Snapshot(draft: draft, pending: pending), key: key); return true }
        catch { errorMessage = error.localizedDescription; return false }
    }
}
