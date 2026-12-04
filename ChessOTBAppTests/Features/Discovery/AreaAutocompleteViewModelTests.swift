import Foundation
import Testing
@testable import ChessOTBApp

@MainActor struct AreaAutocompleteViewModelTests {
    @Test func showsMultipleSuggestionsAndCollapsesOnlyAfterSelectingAnArea() async throws {
        let service = AreaAutocompleteDouble()
        let model = AreaAutocompleteViewModel(area: DiscoveryFixtures.newYork, service: service)
        model.isExpanded = true; model.query = "Bos"
        await model.search()
        #expect(model.results == service.suggestions)
        #expect(model.isExpanded)
        #expect(model.selected == DiscoveryFixtures.newYork)
        await model.select(service.suggestions[1])
        #expect(service.resolved == service.suggestions[1])
        #expect(model.selected == DiscoveryFixtures.boston)
        #expect(!model.isExpanded)
        #expect(model.query.isEmpty)
    }
    @Test func failedSelectionKeepsSearchOpenAndPreservesPreviousArea() async {
        let service = AreaAutocompleteDouble(); service.fail = true
        let model = AreaAutocompleteViewModel(area: DiscoveryFixtures.newYork, service: service)
        model.isExpanded = true
        await model.select(service.suggestions[0])
        #expect(model.isExpanded)
        #expect(model.selected == DiscoveryFixtures.newYork)
        #expect(model.errorMessage != nil)
        model.cancel()
        #expect(!model.isExpanded)
        #expect(model.selected == DiscoveryFixtures.newYork)
    }
    @Test func staleSuggestionsCannotReplaceANewerQuery() async {
        let service = AreaAutocompleteDouble(); service.delay = true
        let model = AreaAutocompleteViewModel(area: nil, service: service)
        model.isExpanded = true; model.query = "Bos"
        let search = Task { await model.search() }
        while service.pending == nil { await Task.yield() }
        model.query = "New"
        service.pending?.resume(returning: service.suggestions)
        await search.value
        #expect(model.results.isEmpty)
        #expect(!model.hasSearched)
    }
    @Test func appliesNewAreaDistanceAndRatingTogether() async throws {
        let service = InlineFilterDouble()
        let model = DiscoveryViewModel(service: service)
        await model.refresh()
        let rating = try RatingCriteria.parse(kind: RatingKind.allCases[0], minimum: "1000", maximum: "1800")
        #expect(await model.setFilters(radius: .ten, rating: rating, area: DiscoveryFixtures.boston))
        #expect(service.savedArea == DiscoveryFixtures.boston)
        #expect(model.settings?.area == DiscoveryFixtures.boston)
        #expect(model.settings?.radius == .ten)
        #expect(model.settings?.rating == rating)
        #expect(service.searched == model.settings)
    }
}

@MainActor private final class AreaAutocompleteDouble: AreaAutocompleteSearching {
    let suggestions = [LocationSuggestion(title: "Boston", subtitle: "MA, United States"),
                       LocationSuggestion(title: "Boston", subtitle: "PA, United States")]
    var resolved: LocationSuggestion?
    var fail = false
    var delay = false
    var pending: CheckedContinuation<[LocationSuggestion], Never>?
    func search(_ query: String) async throws -> [LocationSuggestion] {
        if delay { return await withCheckedContinuation { pending = $0 } }
        return suggestions
    }
    func resolve(_ suggestion: LocationSuggestion) async throws -> ApproximateArea {
        if fail { throw AreaError.locationUnavailable }
        resolved = suggestion
        return DiscoveryFixtures.boston
    }
}

@MainActor private final class InlineFilterDouble: DiscoveryServiceProtocol {
    var settings = DiscoveryFixtures.settings
    var savedArea: ApproximateArea?
    var searched: DiscoverySettings?
    @MainActor func loadSettings() async -> DiscoverySettings? { settings }
    @MainActor func saveSettings(area: ApproximateArea, radius: SearchRadius) async -> DiscoverySettings {
        savedArea = area
        settings = DiscoverySettings(area: area, radius: radius, rating: settings.rating)
        return settings
    }
    @MainActor func saveFilters(settings: DiscoverySettings, rating: RatingCriteria?) async -> DiscoverySettings {
        self.settings = DiscoverySettings(area: self.settings.area, radius: settings.radius, rating: rating)
        return self.settings
    }
    @MainActor func searchPlayers(settings: DiscoverySettings, cursor: String?) async -> PlayerPage {
        searched = settings
        return PlayerPage(players: [], nextCursor: nil)
    }
}
