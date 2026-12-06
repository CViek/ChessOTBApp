import SwiftUI

/// An inline area search that restores the surrounding form after selection.
struct AreaSearchField: View {
    @ObservedObject var areaSearch: AreaAutocompleteViewModel
    var title: LocalizedStringKey = "Search area"
    var onBeginEditing: () -> Void = {}
    @State private var selectedSuggestion: LocationSuggestion?
    @FocusState private var editingArea: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(DesignTokens.Typography.sectionTitle)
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
                    onBeginEditing(); areaSearch.isExpanded = true; editingArea = true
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
        .task(id: areaSearch.query) { await areaSearch.search() }
        .task(id: selectedSuggestion) {
            guard let selectedSuggestion else { return }
            await areaSearch.select(selectedSuggestion)
            if !areaSearch.isExpanded { editingArea = false }
            self.selectedSuggestion = nil
        }
    }
}
