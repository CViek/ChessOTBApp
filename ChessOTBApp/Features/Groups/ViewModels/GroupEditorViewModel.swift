import Combine
import Foundation

@MainActor final class GroupEditorViewModel: ObservableObject {
    @Published var name: String
    @Published var description: String
    @Published private(set) var isSaving = false
    @Published private(set) var isRetrying = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var saved: GroupListing?
    @Published private(set) var needsSignIn = false
    @Published private(set) var hasConflict = false
    let initialArea: ApproximateArea?
    let isEditing: Bool
    private let id: UUID
    private let expectedVersion: Int?
    private let service: any GroupServiceProtocol
    private var requestID = UUID()
    private var attempted: GroupDraft?
    init(service: any GroupServiceProtocol, listing: GroupListing? = nil, initialArea: ApproximateArea? = nil) {
        self.service = service
        id = listing?.id ?? UUID(); expectedVersion = listing?.version
        name = listing?.name ?? ""; description = listing?.description ?? ""
        self.initialArea = listing?.area ?? initialArea
        isEditing = listing != nil
    }
    func canSave(area: ApproximateArea?) -> Bool {
        guard !isSaving, !hasConflict else { return false }
        if isRetrying { return true }
        guard let area else { return false }
        return (try? GroupDraft(name: name, description: description, area: area).validated()) != nil
    }
    func save(area: ApproximateArea?) async {
        guard !isSaving, !hasConflict else { return }
        isSaving = true; errorMessage = nil
        defer { isSaving = false }
        do {
            let draft: GroupDraft
            if let attempted { draft = attempted }
            else {
                guard let area else { throw AreaError.invalidArea }
                draft = try GroupDraft(name: name, description: description, area: area).validated()
                attempted = draft
            }
            saved = try await service.save(id: id, requestID: requestID, expectedVersion: expectedVersion, draft: draft)
            try Task.checkCancellation()
            isRetrying = false
        } catch is CancellationError { isRetrying = attempted != nil }
        catch {
            let uncertain = [.network, .unavailable, .invalidResponse].contains(error as? APIError)
            isRetrying = uncertain
            if !uncertain { attempted = nil; requestID = UUID() }
            hasConflict = (error as? APIError) == .conflict
            errorMessage = hasConflict ? String(localized: "This group changed while you were editing. Close this form and reopen the group to use its latest details.") : error.localizedDescription
            needsSignIn = [.unauthorized, .sessionExpired].contains(error as? APIError)
        }
    }
}

@MainActor final class MyGroupsViewModel: ObservableObject {
    @Published private(set) var groups: [GroupListing] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var needsSignIn = false
    private let service: any GroupServiceProtocol
    private var generation = UUID()
    init(service: any GroupServiceProtocol) { self.service = service }
    func refresh() async {
        let stamp = UUID(); generation = stamp
        isLoading = true; errorMessage = nil
        defer { if generation == stamp { isLoading = false } }
        do {
            let result = try await service.owned()
            try Task.checkCancellation()
            guard generation == stamp else { return }
            groups = result; hasLoaded = true
        } catch is CancellationError { return }
        catch {
            guard generation == stamp else { return }
            errorMessage = error.localizedDescription
            needsSignIn = [.unauthorized, .sessionExpired].contains(error as? APIError)
        }
    }
}
