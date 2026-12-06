import Combine
import Foundation

@MainActor final class GroupEventsViewModel: ObservableObject {
    @Published private(set) var events: [GroupEvent] = []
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
        isLoading = events.isEmpty; isLoadingMore = false
        defer { if generation == stamp { isLoading = false } }
        do {
            var page = try await service.events(groupID: groupID, before: nil)
            var fetched = page.events
            let target = max(events.count, 50)
            while fetched.count < target, let cursor = page.nextCursor {
                try Task.checkCancellation()
                page = try await service.events(groupID: groupID, before: cursor); fetched += page.events
            }
            try Task.checkCancellation(); guard generation == stamp else { return }
            events = fetched.sorted { $0.startsAt < $1.startsAt }; nextCursor = page.nextCursor; errorMessage = nil; accessLost = false
        } catch is CancellationError { return }
        catch { if generation == stamp { record(error) } }
    }
    func loadMore() async {
        guard !accessLost, !isLoading, !isLoadingMore, let cursor = nextCursor else { return }
        let stamp = generation; isLoadingMore = true
        defer { if generation == stamp { isLoadingMore = false } }
        do {
            let page = try await service.events(groupID: groupID, before: cursor)
            try Task.checkCancellation(); guard generation == stamp else { return }
            var combined = Dictionary(uniqueKeysWithValues: events.map { ($0.id, $0) })
            for event in page.events { combined[event.id] = event }
            events = combined.values.sorted { $0.startsAt < $1.startsAt }; nextCursor = page.nextCursor
        } catch is CancellationError { return }
        catch { if generation == stamp { record(error) } }
    }
    private func record(_ error: Error) {
        errorMessage = GroupAccessFeedback.message(error)
        if (error as? APIError) == .unauthorized { events = []; nextCursor = nil; accessLost = true }
    }
}

@MainActor final class GroupEventDetailViewModel: ObservableObject {
    @Published private(set) var event: GroupEvent?
    @Published private(set) var isLoading = false
    @Published private(set) var isMutating = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var accessLost = false
    let id: UUID
    private let service: any GroupCommunityServing
    private var generation = UUID()
    init(id: UUID, service: any GroupCommunityServing) { self.id = id; self.service = service }
    func refresh() async {
        guard !isMutating else { return }
        let stamp = UUID(); generation = stamp
        isLoading = event == nil; defer { if generation == stamp { isLoading = false } }
        do {
            let saved = try await service.event(id: id)
            try Task.checkCancellation(); guard generation == stamp else { return }
            event = saved; accessLost = false; errorMessage = nil
        } catch is CancellationError { return }
        catch { if generation == stamp { record(error) } }
    }
    func respond(going: Bool, expectedVersion: Int) async { await mutate(version: expectedVersion, going: going) }
    func cancel(expectedVersion: Int) async { await mutate(version: expectedVersion, going: nil) }
    private func mutate(version: Int, going: Bool?) async {
        guard !isMutating, !accessLost else { return }
        generation = UUID(); isMutating = true; errorMessage = nil
        defer { isMutating = false }
        do {
            let saved: GroupEvent
            if let going { saved = try await service.respondEvent(id: id, expectedVersion: version, going: going) }
            else { saved = try await service.cancelEvent(id: id, expectedVersion: version) }
            try Task.checkCancellation(); event = saved
        } catch is CancellationError { return }
        catch {
            record(error)
            if (error as? APIError) == .conflict {
                do { event = try await service.event(id: id) } catch { record(error) }
            }
        }
    }
    private func record(_ error: Error) {
        errorMessage = GroupAccessFeedback.message(error)
        if [.unauthorized, .rejected].contains(error as? APIError) {
            event = nil; accessLost = true
            if (error as? APIError) == .rejected { errorMessage = String(localized: "This event is no longer available.") }
        }
    }
}

@MainActor final class GroupEventEditorViewModel: ObservableObject {
    @Published var title: String
    @Published var description: String
    @Published var startsAt: Date
    @Published var timeZone: String
    @Published var place: MeetingPlace?
    @Published private(set) var isSaving = false
    @Published private(set) var isRetrying = false
    @Published private(set) var hasConflict = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var saved: GroupEvent?
    let isEditing: Bool
    private let groupID: UUID
    private let id: UUID
    private let version: Int?
    private let service: any GroupCommunityServing
    private let requestID = UUID()
    private var attempted: GroupEventDraft?
    init(groupID: UUID, service: any GroupCommunityServing, event: GroupEvent? = nil) {
        self.groupID = groupID; self.service = service; id = event?.id ?? UUID(); version = event?.version
        title = event?.title ?? ""; description = event?.description ?? ""; startsAt = event?.startsAt ?? .now.addingTimeInterval(86400)
        timeZone = event?.timeZone ?? TimeZone.current.identifier; place = event?.place; isEditing = event != nil
    }
    var canSave: Bool {
        guard !isSaving, !hasConflict else { return false }
        if isRetrying { return true }
        guard let place else { return false }
        return (try? GroupEventDraft(title: title, description: description, startsAt: startsAt, timeZone: timeZone, place: place).validated()) != nil
    }
    func save() async {
        guard !isSaving, !hasConflict else { return }
        isSaving = true; errorMessage = nil
        defer { isSaving = false }
        do {
            let draft: GroupEventDraft
            if let attempted { draft = attempted }
            else {
                guard let place else { throw GroupEventError.invalidDetails }
                draft = try GroupEventDraft(title: title, description: description, startsAt: startsAt, timeZone: timeZone, place: place).validated()
                attempted = draft
            }
            saved = try await service.saveEvent(id: id, groupID: groupID, requestID: requestID, expectedVersion: version, draft: draft)
            try Task.checkCancellation(); isRetrying = false
        } catch is CancellationError { isRetrying = attempted != nil }
        catch {
            isRetrying = [.network, .unavailable, .invalidResponse].contains(error as? APIError)
            if !isRetrying { attempted = nil }
            hasConflict = (error as? APIError) == .conflict
            errorMessage = hasConflict ? String(localized: "This event changed. Close this form and reopen the event before editing again.") : GroupAccessFeedback.message(error)
        }
    }
}
