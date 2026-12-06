import SwiftUI

struct GroupEventsView: View {
    let groupID: UUID
    let service: any GroupCommunityServing
    let cache: AccountCache?
    let canOrganize: Bool
    @StateObject private var model: GroupEventsViewModel
    @State private var showCreate = false
    @State private var createdID: UUID?
    @State private var showCreated = false
    @State private var more = 0
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SessionViewModel.self) private var session
    private var active: Bool { scenePhase == .active && !session.isSigningOut && (cache?.isActive ?? true) }
    init(groupID: UUID, service: any GroupCommunityServing, cache: AccountCache?, canOrganize: Bool) {
        self.groupID = groupID; self.service = service; self.cache = cache; self.canOrganize = canOrganize
        _model = StateObject(wrappedValue: GroupEventsViewModel(groupID: groupID, service: service))
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if model.isLoading { ProgressView("Loading events…") }
                if let error = model.errorMessage { AccountFeedback(message: error, isError: true) }
                let upcoming = model.events.filter { $0.canRespond }
                if !upcoming.isEmpty { Text("Upcoming events").font(DesignTokens.Typography.sectionTitle) }
                ForEach(upcoming) { row($0) }
                let earlier = model.events.filter { !$0.canRespond }
                if !earlier.isEmpty { Text("Earlier and cancelled").font(DesignTokens.Typography.sectionTitle) }
                ForEach(earlier.reversed()) { row($0) }
                if model.events.isEmpty && !model.isLoading && model.errorMessage == nil {
                    Text("No group events yet.").font(DesignTokens.Typography.sectionTitle)
                    Text("The organizer can create an event for members.").font(DesignTokens.Typography.notice)
                }
                if model.nextCursor != nil { PrimaryButton(title: "Load more events", kind: .secondary) { more += 1 }.disabled(model.isLoadingMore) }
            }.padding(22)
        }.background(DesignTokens.Colors.paper).navigationTitle("Group Events").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if canOrganize && !model.accessLost {
                    ToolbarItem(placement: .primaryAction) {
                        Button { createdID = nil; showCreate = true } label: { Label("Create Event", systemImage: "plus") }.accessibilityIdentifier("groups.events.create")
                    }
                }
            }
            .sheet(isPresented: $showCreate, onDismiss: { if createdID != nil { showCreated = true } }) {
                NavigationStack { GroupEventEditorView(groupID: groupID, service: service) { event in createdID = event.id; showCreate = false } }
            }
            .navigationDestination(isPresented: $showCreated) { if let id = createdID { GroupEventDetailView(id: id, service: service, cache: cache) } }
            .refreshable { await model.refresh() }
            .task(id: more) { if more > 0 { await model.loadMore() } }
            .task(id: active) {
                guard active else { return }
                repeat {
                    await model.refresh()
                    if model.accessLost { return }
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                } while !Task.isCancelled
            }
    }
    private func row(_ event: GroupEvent) -> some View {
        NavigationLink { GroupEventDetailView(id: event.id, service: service, cache: cache) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Text(event.title).font(DesignTokens.Typography.sectionTitle)
                Text(event.formattedTime).font(DesignTokens.Typography.notice)
                Text(event.place.name).font(DesignTokens.Typography.notice).foregroundStyle(DesignTokens.Colors.muted)
                if event.status == "cancelled" { Text("Cancelled").font(DesignTokens.Typography.eyebrow).foregroundStyle(DesignTokens.Colors.danger) }
                else if event.myResponse == true { Text("You're going").font(DesignTokens.Typography.eyebrow) }
                Text("\(event.goingCount) going").font(DesignTokens.Typography.caption)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(DesignTokens.Colors.surface, in: .rect(cornerRadius: 12))
        }.buttonStyle(.plain).accessibilityIdentifier("groups.event.\(event.id.uuidString.lowercased())")
    }
}
