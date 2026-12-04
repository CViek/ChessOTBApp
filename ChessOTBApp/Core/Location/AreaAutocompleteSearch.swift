import Foundation
import MapKit

@MainActor protocol AreaAutocompleteSearching {
    func search(_ query: String) async throws -> [LocationSuggestion]
    func resolve(_ suggestion: LocationSuggestion) async throws -> ApproximateArea
}

@MainActor final class AreaAutocompleteSearch: AreaAutocompleteSearching {
    private let suggestions = MapKitSearchSuggestions(areasOnly: true)
    func search(_ query: String) async throws -> [LocationSuggestion] { try await suggestions.search(query) }
    func resolve(_ suggestion: LocationSuggestion) async throws -> ApproximateArea {
        guard let completion = suggestions.completion(for: suggestion) else { throw AreaError.noResults }
        let search = MKLocalSearch(request: MKLocalSearch.Request(completion: completion))
        let cancellation = AreaAutocompleteCancellation { search.cancel() }
        let areas: [ApproximateArea] = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                search.start { response, error in
                    if let error { continuation.resume(throwing: error); return }
                    let areas = (response?.mapItems ?? []).compactMap { item -> ApproximateArea? in
                        guard let address = item.addressRepresentations, let city = address.cityWithContext else { return nil }
                        let name = item.name ?? city
                        let label = name == address.cityName || name == city ? city : "\(name), \(city)"
                        return ApproximateArea(name: label, latitude: item.location.coordinate.latitude,
                                               longitude: item.location.coordinate.longitude, countryCode: address.region?.identifier ?? "")
                    }
                    continuation.resume(returning: areas)
                }
            }
        } onCancel: { Task { @MainActor in cancellation.cancel() } }
        try Task.checkCancellation()
        guard !areas.isEmpty else { throw AreaError.noResults }
        guard let domestic = areas.first(where: { $0.countryCode == "US" }) else { throw AreaError.outsideUS }
        return try domestic.validated()
    }
}

@MainActor private final class AreaAutocompleteCancellation {
    let action: @MainActor () -> Void
    init(_ action: @escaping @MainActor () -> Void) { self.action = action }
    func cancel() { action() }
}
