import SwiftUI

struct GroupEditorView: View {
    @StateObject private var model: GroupEditorViewModel
    @StateObject private var areaSearch: AreaAutocompleteViewModel
    @State private var saveRequest = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionViewModel.self) private var session
    let onSaved: (GroupListing) -> Void
    init(service: any GroupServiceProtocol, listing: GroupListing? = nil, initialArea: ApproximateArea? = nil,
         onSaved: @escaping (GroupListing) -> Void) {
        let model = GroupEditorViewModel(service: service, listing: listing, initialArea: initialArea)
        _model = StateObject(wrappedValue: model)
        _areaSearch = StateObject(wrappedValue: AreaAutocompleteViewModel(area: model.initialArea))
        self.onSaved = onSaved
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                AreaSearchField(areaSearch: areaSearch, title: "Group area")
                    .disabled(model.isSaving || model.isRetrying)
                if !areaSearch.isExpanded {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Group name").font(DesignTokens.Typography.eyebrow)
                        TextField("e.g. Campus Chess Club", text: $model.name)
                            .textInputAutocapitalization(.words).autocorrectionDisabled()
                            .font(DesignTokens.Typography.field).padding(12)
                            .background(DesignTokens.Colors.surface, in: .rect(cornerRadius: 10))
                            .accessibilityIdentifier("groups.editor.name")
                        Text("Description").font(DesignTokens.Typography.eyebrow)
                        TextField("Tell players about your group", text: $model.description, axis: .vertical)
                            .lineLimit(4...10).font(DesignTokens.Typography.field).padding(12)
                            .background(DesignTokens.Colors.surface, in: .rect(cornerRadius: 10))
                            .accessibilityIdentifier("groups.editor.description")
                    }.disabled(model.isSaving || model.isRetrying)
                    Text("You are the designated contact. Players can message you to ask about the group or arrange a game.")
                        .font(DesignTokens.Typography.notice).foregroundStyle(DesignTokens.Colors.muted)
                    Text("Only the named area's approximate center is saved. Choose a city or neighborhood, not a street address.")
                        .font(DesignTokens.Typography.caption).foregroundStyle(DesignTokens.Colors.muted)
                    if let error = model.errorMessage { AccountFeedback(message: error, isError: true) }
                    if model.isRetrying {
                        Text("The save may have succeeded. Retry with the same details to check before making more changes.")
                            .font(DesignTokens.Typography.notice)
                    }
                    if model.isSaving { ProgressView("Saving group…") }
                    PrimaryButton(title: model.isRetrying ? "Retry saving group" : (model.isEditing ? "Save Group" : "Create Group")) { saveRequest += 1 }
                        .disabled(!model.canSave(area: areaSearch.selected)).accessibilityIdentifier("groups.editor.save")
                }
            }.padding(DesignTokens.Spacing.pageInset)
        }.scrollDismissesKeyboard(.interactively)
            .background(DesignTokens.Colors.paper)
            .navigationTitle(model.isEditing ? "Edit Group" : "Create Group").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(model.isSaving) } }
            .interactiveDismissDisabled(model.isSaving)
            .task(id: saveRequest) {
                guard saveRequest > 0 else { return }
                await model.save(area: areaSearch.selected)
                if let saved = model.saved { onSaved(saved); dismiss() }
            }
            .task(id: model.needsSignIn) { if model.needsSignIn { await session.signOut() } }
    }
}
