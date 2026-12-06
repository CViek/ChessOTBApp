import SwiftUI

struct GroupMembersView: View {
    @StateObject private var model: GroupMembersViewModel
    let cache: AccountCache?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SessionViewModel.self) private var session
    @State private var more = 0
    private var active: Bool { scenePhase == .active && !session.isSigningOut && (cache?.isActive ?? true) }
    init(groupID: UUID, service: any GroupCommunityServing, cache: AccountCache?) {
        _model = StateObject(wrappedValue: GroupMembersViewModel(groupID: groupID, service: service)); self.cache = cache
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if model.isLoading { ProgressView("Loading members…") }
                if let error = model.errorMessage { AccountFeedback(message: error, isError: true) }
                ForEach(model.members) { member in
                    NavigationLink(value: PublicPlayerRoute(id: member.id)) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(member.displayName).font(DesignTokens.Typography.control)
                                if member.isOrganizer { Text("Organizer").font(DesignTokens.Typography.caption).foregroundStyle(DesignTokens.Colors.muted) }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Image("IconChevron").accessibilityHidden(true)
                        }.frame(minHeight: 44).padding(.vertical, 8)
                    }.accessibilityIdentifier("groups.member.\(member.id.uuidString.lowercased())")
                    Divider()
                }
                if model.nextCursor != nil { PrimaryButton(title: "Load more members", kind: .secondary) { more += 1 }.disabled(model.isLoadingMore) }
            }.padding(22)
        }.background(DesignTokens.Colors.paper).navigationTitle("Members").navigationBarTitleDisplayMode(.inline)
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
}
