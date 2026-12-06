import SwiftUI

struct GroupEventDetailView: View {
    let service: any GroupCommunityServing
    let cache: AccountCache?
    @StateObject private var model: GroupEventDetailViewModel
    @State private var showEdit = false
    @State private var confirmCancel = false
    @State private var cancellationVersion: Int?
    @State private var action: Action?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SessionViewModel.self) private var session
    private enum Action: Equatable { case respond(UUID, Int, Bool), cancel(UUID, Int) }
    private var active: Bool { scenePhase == .active && !session.isSigningOut && (cache?.isActive ?? true) }
    init(id: UUID, service: any GroupCommunityServing, cache: AccountCache?) {
        self.service = service; self.cache = cache
        _model = StateObject(wrappedValue: GroupEventDetailViewModel(id: id, service: service))
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if model.isLoading { ProgressView("Loading event…") }
                if let error = model.errorMessage { AccountFeedback(message: error, isError: true) }
                if let event = model.event {
                    Text(event.title).font(DesignTokens.Typography.listTitle).accessibilityIdentifier("groups.event.title")
                    if event.status == "cancelled" { Text("Event cancelled").font(DesignTokens.Typography.statusTitle).foregroundStyle(DesignTokens.Colors.danger).accessibilityIdentifier("groups.event.cancelled") }
                    Text(event.formattedTime).font(DesignTokens.Typography.sectionTitle)
                    Text(event.timeZone.replacingOccurrences(of: "_", with: " ")).font(DesignTokens.Typography.caption).foregroundStyle(DesignTokens.Colors.muted)
                    MeetingLocationView(location: event.place.summary, place: event.place)
                    if !event.description.isEmpty { Text(event.description).font(DesignTokens.Typography.body) }
                    if event.canRespond {
                        if event.myResponse == true { Text("Your response: Going").font(DesignTokens.Typography.eyebrow) }
                        else if event.myResponse == false { Text("Your response: Not going").font(DesignTokens.Typography.eyebrow) }
                        else if event.version > 1 { Text("The event was updated. Please confirm your response to these details.").font(DesignTokens.Typography.notice) }
                        HStack(spacing: 12) {
                            PrimaryButton(title: "Going", kind: event.myResponse == true ? .primary : .secondary) { action = .respond(UUID(), event.version, true) }.accessibilityIdentifier("groups.event.going")
                            PrimaryButton(title: "Not going", kind: event.myResponse == false ? .primary : .secondary) { action = .respond(UUID(), event.version, false) }.accessibilityIdentifier("groups.event.notGoing")
                        }.disabled(model.isMutating)
                    }
                    Text("\(event.goingCount) going").font(DesignTokens.Typography.sectionTitle).accessibilityIdentifier("groups.event.goingCount")
                    ForEach(event.attendees, id: \.id) { attendee in
                        NavigationLink(value: PublicPlayerRoute(id: attendee.id)) { Text(attendee.displayName).frame(minHeight: 44) }
                    }
                    if event.canManage {
                        PrimaryButton(title: "Edit Event", kind: .secondary) { showEdit = true }.accessibilityIdentifier("groups.event.edit")
                        PrimaryButton(title: "Cancel Event", kind: .danger) { cancellationVersion = event.version; confirmCancel = true }.accessibilityIdentifier("groups.event.cancel")
                    }
                }
            }.padding(22)
        }.background(DesignTokens.Colors.paper).navigationTitle("Event details").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showEdit) {
                if let event = model.event {
                    NavigationStack { GroupEventEditorView(groupID: event.groupID, service: service, event: event) { _ in showEdit = false } }
                }
            }
            .alert("Cancel this event?", isPresented: $confirmCancel) {
                Button("Keep Event", role: .cancel) {}
                if let version = cancellationVersion { Button("Cancel Event", role: .destructive) { action = .cancel(UUID(), version) } }
            } message: { Text("Members will see that the event was cancelled. Its details remain available in the group.") }
            .disabled(model.isMutating)
            .refreshable { await model.refresh() }
            .task(id: action) {
                guard let action else { return }
                switch action {
                case .respond(_, let version, let going): await model.respond(going: going, expectedVersion: version)
                case .cancel(_, let version): await model.cancel(expectedVersion: version)
                }
                if self.action == action { self.action = nil }
            }
            .task(id: active) {
                guard active else { return }
                repeat {
                    await model.refresh()
                    if model.accessLost { return }
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                } while !Task.isCancelled
            }
    }
}
