import Combine
import Foundation

@MainActor final class AreaAutocompleteViewModel: ObservableObject {
    @Published var query = "" { didSet { generation += 1; results = []; errorMessage = nil; hasSearched = false; isLoading = false } }
    @Published private(set) var results: [LocationSuggestion] = []
    @Published private(set) var selected: ApproximateArea?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoading = false
    @Published private(set) var isResolving = false
    @Published private(set) var hasSearched = false
    @Published var isExpanded = false
    private var generation = 0
    private let service: any AreaAutocompleteSearching
    init(area: ApproximateArea?, service: any AreaAutocompleteSearching = AreaAutocompleteSearch()) {
        selected = area; self.service = service
    }
    func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isExpanded, text.count >= 2 else { return }
        let stamp = generation
        isLoading = true
        defer { if generation == stamp { isLoading = false } }
        do {
            try await Task.sleep(for: .milliseconds(300))
            let suggestions = try await service.search(text)
            try Task.checkCancellation()
            guard generation == stamp else { return }
            results = suggestions; hasSearched = true
        } catch is CancellationError { return }
        catch { if generation == stamp { errorMessage = error.localizedDescription } }
    }
    func select(_ suggestion: LocationSuggestion) async {
        guard !isResolving else { return }
        let stamp = generation
        isResolving = true; errorMessage = nil
        defer { isResolving = false }
        do {
            let area = try await service.resolve(suggestion).validated()
            try Task.checkCancellation()
            guard generation == stamp else { return }
            selected = area; query = ""; isExpanded = false
        } catch is CancellationError { return }
        catch { if generation == stamp { errorMessage = error.localizedDescription } }
    }
    func cancel() { query = ""; isExpanded = false }
}
