import Foundation
import MapKit

nonisolated struct LocationSuggestion: Identifiable, Hashable, Sendable {
    let title: String
    let subtitle: String
    var id: String { "\(title)|\(subtitle)" }
}

@MainActor final class MapKitSearchSuggestions: NSObject, MKLocalSearchCompleterDelegate {
    private var completer: MKLocalSearchCompleter?
    private var requestID = UUID()
    private var continuation: CheckedContinuation<[LocationSuggestion], any Error>?
    private var completions: [String: MKLocalSearchCompletion] = [:]

    private let areasOnly: Bool
    init(areasOnly: Bool = false) { self.areasOnly = areasOnly; super.init() }
    func completion(for suggestion: LocationSuggestion) -> MKLocalSearchCompletion? { completions[suggestion.id] }

    func search(_ query: String) async throws -> [LocationSuggestion] {
        cancelSuggestions()
        let requestID = UUID()
        self.requestID = requestID
        let completer = MKLocalSearchCompleter()
        self.completer = completer
        completions = [:]
        completer.delegate = self
        if areasOnly {
            completer.resultTypes = .address
            completer.addressFilter = MKAddressFilter(including: [.locality, .subLocality])
        } else {
            completer.resultTypes = [.address, .pointOfInterest]
            completer.addressFilter = MKAddressFilter(excluding: [.country, .administrativeArea, .subAdministrativeArea, .locality, .subLocality, .postalCode])
        }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                self.completer?.queryFragment = query
            }
        } onCancel: {
            Task { @MainActor in
                if self.requestID == requestID { self.cancelSuggestions() }
            }
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        guard self.completer === completer else { return }
        var suggestions: [LocationSuggestion] = []
        var seen = Set<String>()
        for completion in completer.results {
            let suggestion = LocationSuggestion(title: completion.title, subtitle: completion.subtitle)
            completions[suggestion.id] = completion
            if seen.insert(suggestion.id).inserted { suggestions.append(suggestion) }
        }
        let pending = continuation; continuation = nil
        pending?.resume(returning: suggestions)
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        guard self.completer === completer else { return }
        let pending = continuation; continuation = nil
        pending?.resume(throwing: error)
    }

    private func cancelSuggestions() {
        completer?.delegate = nil
        completer?.cancel()
        completer = nil
        let pending = continuation; continuation = nil
        pending?.resume(throwing: CancellationError())
    }

}
