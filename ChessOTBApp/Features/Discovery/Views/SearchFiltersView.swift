import SwiftUI

struct SearchFiltersView: View {
    @ObservedObject var model: DiscoveryViewModel
    let profiles: any ProfileServiceProtocol
    let areas: any AreaServiceProtocol
    let showsRatingFilters: Bool
    let onAreaSaved: (DiscoverySettings) -> Void
    @StateObject private var areaSearch: AreaAutocompleteViewModel
    @State private var selectedSuggestion: LocationSuggestion?
    @FocusState private var editingArea: Bool
    @StateObject private var radiusInput: RadiusInputViewModel
    @State private var applyRequest = 0
    @State private var ratingKind: RatingKind?
    @State private var minimum: String
    @State private var maximum: String
    private enum Bound: Hashable { case minimum, maximum }
    @FocusState private var editingBound: Bound?
    @Environment(\.dismiss) private var dismiss
    init(model: DiscoveryViewModel, profiles: any ProfileServiceProtocol, areas: any AreaServiceProtocol, showsRatingFilters: Bool = true,
         onAreaSaved: @escaping (DiscoverySettings) -> Void) {
        self.model = model
        self.showsRatingFilters = showsRatingFilters
        self.profiles = profiles
        self.areas = areas
        self.onAreaSaved = onAreaSaved
        _areaSearch = StateObject(wrappedValue: AreaAutocompleteViewModel(area: model.settings?.area))
        _radiusInput = StateObject(wrappedValue: RadiusInputViewModel(radius: model.settings?.radius ?? .five))
        _ratingKind = State(initialValue: model.settings?.rating?.kind)
        _minimum = State(initialValue: model.settings?.rating?.minimum.map(String.init) ?? "")
        _maximum = State(initialValue: model.settings?.rating?.maximum.map(String.init) ?? "")
    }
    private var validationMessage: String? {
        do { _ = try RatingCriteria.parse(kind: ratingKind, minimum: minimum, maximum: maximum); return nil }
        catch { return error.localizedDescription }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    areaField
                    if !areaSearch.isExpanded {
                        RadiusPicker(input: radiusInput)
                        Text("Distances are approximate and measured between named area centers.")
                            .font(DesignTokens.Typography.notice).foregroundStyle(DesignTokens.Colors.muted)
                        if showsRatingFilters {
                            Divider()
                            Text("Rating").font(DesignTokens.Typography.sectionTitle)
                            Picker("Rating source and format", selection: $ratingKind) {
                                Text("Any rating or unrated").tag(Optional<RatingKind>.none)
                                ForEach(RatingKind.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                            }.accessibilityIdentifier("discovery.ratingKind")
                            if ratingKind != nil {
                                VStack(alignment: .leading, spacing: 12) {
                                    TextField("Minimum (optional)", text: $minimum).focused($editingBound, equals: .minimum).accessibilityIdentifier("discovery.ratingMinimum")
                                    TextField("Maximum (optional)", text: $maximum).focused($editingBound, equals: .maximum).accessibilityIdentifier("discovery.ratingMaximum")
                                }.keyboardType(.numberPad)
                                    .textFieldStyle(.roundedBorder)
                            }
                            Text("Compare only the same source and format. Ratings are self-reported; no rating filter includes unrated players.")
                                .font(DesignTokens.Typography.notice).foregroundStyle(DesignTokens.Colors.muted)
                        }
                        if let message = validationMessage { AccountFeedback(message: message, isError: true) }
                        if let error = model.errorMessage { AccountFeedback(message: error, isError: true) }
                        PrimaryButton(title: "Apply filters") { editingBound = nil; applyRequest += 1 }
                            .disabled(areaSearch.selected == nil || radiusInput.radius == nil || validationMessage != nil).accessibilityIdentifier("discovery.applyRadius")
                        PrimaryButton(title: "Clear filters", kind: .quiet) { clear() }
                        PrimaryButton(title: "Reset to 5 miles", kind: .quiet) { radiusInput.reset() }
                        if model.isSaving { ProgressView("Saving…") }
                    }
                }.padding(22)
            }.scrollDismissesKeyboard(.interactively)
                .background(DesignTokens.Colors.paper)
                .navigationTitle("Search filters").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) { Button("Clear") { clear() } }
                }
                .task(id: areaSearch.query) { await areaSearch.search() }
                .task(id: selectedSuggestion) {
                    guard let selectedSuggestion else { return }
                    await areaSearch.select(selectedSuggestion)
                    if !areaSearch.isExpanded { editingArea = false }
                    self.selectedSuggestion = nil
                }
                .onChange(of: ratingKind) { _, kind in if kind == nil { minimum = ""; maximum = "" } }
                .disabled(model.isSaving).interactiveDismissDisabled(model.isSaving)
                .task(id: applyRequest) {
                    guard applyRequest > 0, let radius = radiusInput.radius else { return }
                    do {
                        let rating = try RatingCriteria.parse(kind: ratingKind, minimum: minimum, maximum: maximum)
                        if await model.setFilters(radius: radius, rating: rating, area: areaSearch.selected, searchPlayers: showsRatingFilters) {
                            if let settings = model.settings { onAreaSaved(settings) }
                            dismiss()
                        }
                    } catch { return } // Invalid input is displayed above and cannot be applied.
                }
        }
    }
    private var areaField: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Search area").font(DesignTokens.Typography.sectionTitle)
            if areaSearch.isExpanded {
                HStack(spacing: 10) {
                    TextField("City or neighborhood", text: $areaSearch.query)
                        .textInputAutocapitalization(.words).autocorrectionDisabled()
                        .font(DesignTokens.Typography.field).padding(12)
                        .background(DesignTokens.Colors.surface, in: .rect(cornerRadius: 10))
                        .focused($editingArea).accessibilityIdentifier("area.query")
                    Button("Cancel") { areaSearch.cancel(); editingArea = false }
                        .frame(minHeight: 44).accessibilityIdentifier("discovery.cancelAreaSearch")
                }
                if areaSearch.isLoading || areaSearch.isResolving { ProgressView("Finding areas…") }
                if areaSearch.hasSearched && areaSearch.results.isEmpty {
                    Text("No matching areas found. Add a city or state and try again.")
                        .font(DesignTokens.Typography.notice)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(areaSearch.results) { suggestion in
                            Button { selectedSuggestion = suggestion } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(suggestion.title).font(DesignTokens.Typography.control)
                                    if !suggestion.subtitle.isEmpty {
                                        Text(suggestion.subtitle).font(DesignTokens.Typography.notice)
                                            .foregroundStyle(DesignTokens.Colors.muted)
                                    }
                                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.vertical, 12)
                            }.buttonStyle(.plain).disabled(areaSearch.isResolving)
                                .accessibilityIdentifier("area.suggestion")
                            Divider()
                        }
                    }
                }.frame(height: 300).scrollDismissesKeyboard(.interactively)
            } else {
                Button {
                    editingBound = nil; areaSearch.isExpanded = true; editingArea = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                        Text(areaSearch.selected?.name ?? String(localized: "City or neighborhood"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.down").accessibilityHidden(true)
                    }.font(DesignTokens.Typography.control).padding(12).frame(minHeight: 44)
                        .background(DesignTokens.Colors.surface, in: .rect(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityIdentifier("discovery.area")
            }
            if let error = areaSearch.errorMessage { AccountFeedback(message: error, isError: true) }
        }
    }
    private func clear() {
        if showsRatingFilters { ratingKind = nil; minimum = ""; maximum = "" }
        radiusInput.reset()
    }
}

#if DEBUG
#Preview("Search filters") {
    @Previewable @StateObject var model = DiscoveryViewModel(service: PreviewDiscoveryService(state: .empty))
    SearchFiltersView(model: model, profiles: PreviewPlayerService(state: .populated), areas: PreviewAccountService()) { _ in }.task { await model.refresh() }
}
#endif
