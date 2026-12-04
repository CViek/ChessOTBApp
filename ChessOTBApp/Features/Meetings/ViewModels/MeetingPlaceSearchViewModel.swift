import Combine
import Foundation

@MainActor final class MeetingPlaceSearchViewModel: ObservableObject {
    @Published var query = "" { didSet { generation += 1; results = []; errorMessage = nil; hasSearched = false; isLoading = false } }
    @Published private(set) var results: [MeetingPlaceSuggestion] = []
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var hasSearched = false
    @Published private(set) var isResolving = false
    private var generation = 0
    private let service: any MeetingPlaceSearching
    init(service: any MeetingPlaceSearching = MeetingPlaceSearch()) { self.service = service }
    func select(_ suggestion: MeetingPlaceSuggestion) async -> MeetingPlace? {
        guard !isResolving else { return nil }
        let stamp = generation
        isResolving = true; errorMessage = nil
        defer { isResolving = false }
        do {
            let place = try await service.resolve(suggestion)
            try Task.checkCancellation()
            guard generation == stamp else { return nil }
            return try place.validated()
        } catch is CancellationError { return nil }
        catch {
            if generation == stamp { errorMessage = String(localized: "Could not load this address. Please try another result.") }
            return nil
        }
    }
    func search() async {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return }
        let stamp = generation
        isLoading = true; errorMessage = nil
        defer { if generation == stamp { isLoading = false } }
        do {
            try await Task.sleep(for: .milliseconds(300))
            let places = try await service.search(query)
            try Task.checkCancellation()
            guard generation == stamp else { return }
            results = places; hasSearched = true
        } catch is CancellationError { return }
        catch { if generation == stamp { errorMessage = String(localized: "Could not search addresses. Check your connection and try again.") } }
    }
}
