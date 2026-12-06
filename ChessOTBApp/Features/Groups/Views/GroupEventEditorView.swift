import SwiftUI

struct GroupEventEditorView: View {
    @StateObject private var model: GroupEventEditorViewModel
    @State private var showAddress = false
    @State private var saveRequest = 0
    @Environment(\.dismiss) private var dismiss
    let onSaved: (GroupEvent) -> Void
    init(groupID: UUID, service: any GroupCommunityServing, event: GroupEvent? = nil, onSaved: @escaping (GroupEvent) -> Void) {
        _model = StateObject(wrappedValue: GroupEventEditorViewModel(groupID: groupID, service: service, event: event)); self.onSaved = onSaved
    }
    var body: some View {
        Form {
            Group {
                Section("Event details") {
                    TextField("Event title", text: $model.title).accessibilityIdentifier("groups.event.editor.title")
                    TextField("Optional details", text: $model.description, axis: .vertical).lineLimit(3...8).accessibilityIdentifier("groups.event.editor.description")
                    DatePicker("Date and time", selection: $model.startsAt, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                        .environment(\.timeZone, TimeZone(identifier: model.timeZone) ?? .current)
                    Picker("Time zone", selection: $model.timeZone) {
                        ForEach(Array(Set(TimeZone.knownTimeZoneIdentifiers + ["UTC"])).sorted(), id: \.self) { Text($0).tag($0) }
                    }
                }
                Section("Event location") {
                    if let place = model.place { MeetingLocationView(location: place.summary, place: place) }
                    Button { showAddress = true } label: {
                        Label(model.place == nil ? "Search for an address" : "Change event address", systemImage: "magnifyingglass").frame(minHeight: 44)
                    }.accessibilityIdentifier("groups.event.editor.location")
                }
            }.disabled(model.isSaving || model.isRetrying || model.hasConflict)
            Section {
                Text("Members can respond Going or Not going. Editing an event asks members to confirm their response again.").font(DesignTokens.Typography.notice)
                if let error = model.errorMessage { AccountFeedback(message: error, isError: true) }
                if model.isRetrying { Text("The save may have succeeded. Retry using the same details.").font(DesignTokens.Typography.notice) }
                if model.isSaving { ProgressView("Saving event…") }
                PrimaryButton(title: model.isRetrying ? "Retry saving event" : (model.isEditing ? "Save Event" : "Create Event")) { saveRequest += 1 }
                    .disabled(!model.canSave).accessibilityIdentifier("groups.event.editor.save")
            }
        }.scrollContentBackground(.hidden).scrollDismissesKeyboard(.interactively).background(DesignTokens.Colors.paper)
            .navigationTitle(model.isEditing ? "Edit Event" : "Create Event").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(model.isSaving) } }
            .interactiveDismissDisabled(model.isSaving)
            .sheet(isPresented: $showAddress) { NavigationStack { MeetingPlaceSearchView { model.place = $0 } } }
            .task(id: saveRequest) {
                guard saveRequest > 0 else { return }
                await model.save()
                if let saved = model.saved { onSaved(saved); dismiss() }
            }
    }
}
