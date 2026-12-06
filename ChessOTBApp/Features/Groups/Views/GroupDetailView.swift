import SwiftUI

struct GroupDetailView: View {
    let id: UUID
    let workspace: MessagingWorkspace?
    @StateObject private var model: GroupDetailViewModel
    @Environment(SessionViewModel.self) private var session
    @State private var retry = 0
    @State private var showEdit = false
    @State private var confirmRemove = false
    @State private var removalVersion: Int?
    @State private var confirmLeave = false
    @State private var membershipRequest: MembershipRequest?
    private struct MembershipRequest: Equatable { let id = UUID(); let join: Bool }
    private struct PollKey: Hashable { let active: Bool; let retry: Int }
    @Environment(\.scenePhase) private var scenePhase
    private var active: Bool { scenePhase == .active && !session.isSigningOut && (workspace?.cache.isActive ?? true) }
    @State private var removeRequest = 0
    private let service: any GroupServiceProtocol
    init(id: UUID, service: any GroupServiceProtocol, workspace: MessagingWorkspace?) {
        self.id = id; self.workspace = workspace; self.service = service
        _model = StateObject(wrappedValue: GroupDetailViewModel(service: service))
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let group = model.listing {
                    detail(group)
                    if let error = model.errorMessage { AccountFeedback(message: error, isError: true) }
                }
                else if model.isLoading { ProgressView("Loading group…").frame(maxWidth: .infinity) }
                else if let error = model.errorMessage {
                    AccountFeedback(message: error, isError: true)
                    PrimaryButton(title: "Retry") { retry += 1 }
                } else if model.hasLoaded {
                    StateNotice(message: "This group listing is no longer available. Return to Discover for nearby listings.")
                }
            }.padding(DesignTokens.Spacing.pageInset)
        }.background(DesignTokens.Colors.paper).navigationTitle("Group details").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showEdit) {
                if let group = model.listing {
                    NavigationStack { GroupEditorView(service: service, listing: group) { _ in showEdit = false; retry += 1 } }
                }
            }
            .alert("Remove this group?", isPresented: $confirmRemove) {
                Button("Keep Group", role: .cancel) {}
                Button("Remove Group", role: .destructive) { removeRequest += 1 }
            } message: {
                Text("The group, its member list, group chat and events will be removed. Individual conversations and meetings are kept.")
            }
            .disabled(model.isRemoving || model.isChangingMembership)
            .task(id: removeRequest) { if removeRequest > 0 { await model.remove(expectedVersion: removalVersion) } }
            .task(id: membershipRequest) {
                guard let membershipRequest else { return }
                await model.setMembership(join: membershipRequest.join)
                if self.membershipRequest == membershipRequest { self.membershipRequest = nil }
            }
            .task(id: PollKey(active: active, retry: retry)) {
                guard active else { return }
                repeat {
                    await model.load(id: id)
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                } while !Task.isCancelled
            }
            .refreshable { await model.load(id: id) }
            .task(id: model.needsSignIn) { if model.needsSignIn { await session.signOut() } }
    }
    @ViewBuilder private func detail(_ group: GroupListing) -> some View {
        VStack(spacing: 14) {
            GroupGlyph(large: true)
            Text(group.name).font(DesignTokens.Typography.groupTitle).multilineTextAlignment(.center).accessibilityIdentifier("groups.name")
            Label(group.areaName, image: "IconPin").font(DesignTokens.Typography.notice)
        }.frame(maxWidth: .infinity).padding(.vertical, 18)
        Text(group.description).font(DesignTokens.Typography.body)
        community(group)
        if let contact = group.contact {
            VStack(alignment: .leading, spacing: 8) {
                Text("Designated contact").font(DesignTokens.Typography.caption).foregroundStyle(DesignTokens.Colors.muted)
                NavigationLink(value: PublicPlayerRoute(id: contact.id)) {
                    Text(contact.displayName).font(DesignTokens.Typography.control).frame(minHeight: 44)
                }.accessibilityIdentifier("groups.contactProfile")
                Text("Contact for introductions and local play questions.").font(DesignTokens.Typography.notice)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(DesignTokens.Colors.surface, in: .rect(cornerRadius: 12))
            if let workspace, contact.id != workspace.ownProfileID {
                NavigationLink(value: contact.conversationRoute) {
                    Text("Message Contact").font(DesignTokens.Typography.control)
                        .frame(maxWidth: .infinity, minHeight: 50).padding(.horizontal, 18)
                        .foregroundStyle(DesignTokens.Colors.paper).background(DesignTokens.Colors.forest, in: .rect(cornerRadius: 12))
                }.accessibilityIdentifier("groups.messageContact")
            }
        } else {
            StateNotice(message: "This group's contact is currently unavailable. Pull down to check again later or choose another listing.")
        }
        if let introduction = group.introduction {
            VStack(alignment: .leading, spacing: 10) {
                Text("Introduction").font(DesignTokens.Typography.eyebrow)
                Text(introduction.text).font(DesignTokens.Typography.notice)
                NavigationLink(value: PublicPlayerRoute(id: introduction.player.id)) {
                    Text("View \(introduction.player.displayName)’s Profile").font(DesignTokens.Typography.control).frame(minHeight: 44)
                }.accessibilityIdentifier("groups.introductionProfile")
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(DesignTokens.Colors.sage, in: .rect(cornerRadius: 12))
        }
        if group.canManage == true {
            PrimaryButton(title: "Edit Group", kind: .secondary) { showEdit = true }.accessibilityIdentifier("groups.edit")
            PrimaryButton(title: "Remove Group", kind: .danger) { removalVersion = group.version; confirmRemove = true }.accessibilityIdentifier("groups.remove")
        }
    }
    @ViewBuilder private func community(_ group: GroupListing) -> some View {
        Text("\(group.memberCount ?? 0) members").font(DesignTokens.Typography.eyebrow).accessibilityIdentifier("groups.memberCount")
        if group.isMember == true {
            NavigationLink {
                GroupMembersView(groupID: group.id, service: service, cache: workspace?.cache)
            } label: { Label("Members", systemImage: "person.2").frame(minHeight: 44) }.accessibilityIdentifier("groups.members")
            NavigationLink {
                GroupChatView(groupID: group.id, groupName: group.name, service: service, cache: workspace?.cache)
            } label: { Label("Group Chat", systemImage: "bubble.left.and.bubble.right").frame(minHeight: 44) }.accessibilityIdentifier("groups.chat")
            NavigationLink {
                GroupEventsView(groupID: group.id, service: service, cache: workspace?.cache, canOrganize: group.isOrganizer == true)
            } label: { Label("Group Events", systemImage: "calendar").frame(minHeight: 44) }.accessibilityIdentifier("groups.events")
            if group.isOrganizer != true {
                PrimaryButton(title: "Leave Group", kind: .secondary) { confirmLeave = true }
                    .accessibilityIdentifier("groups.leave")
                    .alert("Leave this group?", isPresented: $confirmLeave) {
                        Button("Stay in Group", role: .cancel) {}
                        Button("Leave Group", role: .destructive) { membershipRequest = MembershipRequest(join: false) }
                    } message: { Text("You will lose access to its members, chat and events, and your event responses will be removed. You can join again later.") }
            }
        } else {
            PrimaryButton(title: "Join Group") { membershipRequest = MembershipRequest(join: true) }.accessibilityIdentifier("groups.join")
            Text("Join to see members, group chat and events.").font(DesignTokens.Typography.notice).foregroundStyle(DesignTokens.Colors.muted)
        }
    }

}

#if DEBUG
#Preview("Group · unavailable") {
    NavigationStack { GroupDetailView(id: UUID(), service: UnavailableGroupService(), workspace: nil) }
        .environment(SessionViewModel(auth: PreviewAccountService()))
}
#endif

#if DEBUG
private nonisolated struct GroupPreviewService: GroupServiceProtocol {
    enum State: Sendable { case populated, missing, loading, failed }
    let state: State
    func detail(id: UUID) async throws -> GroupListing? {
        switch state {
        case .missing: return nil
        case .loading: try await Task.sleep(for: .seconds(3600)); return nil
        case .failed: throw APIError.unavailable
        case .populated:
            return GroupListing(id: id, name: "Preview chess group", areaName: "New York, NY", description: "A preview of a verified local listing.",
                                contact: GroupPerson(id: UUID(), displayName: "Preview contact"), introduction: nil)
        }
    }
    func search(settings: DiscoverySettings, cursor: String?) async throws -> GroupPage {
        let listing = try await detail(id: UUID())
        return GroupPage(groups: listing.map { [$0] } ?? [], nextCursor: nil)
    }
}
private struct GroupPreview: View {
    let state: GroupPreviewService.State
    var body: some View {
        NavigationStack { GroupDetailView(id: UUID(), service: GroupPreviewService(state: state), workspace: nil) }
            .environment(SessionViewModel(auth: PreviewAccountService()))
    }
}
#Preview("Group · populated") { GroupPreview(state: .populated) }
#Preview("Group · missing, dark") { GroupPreview(state: .missing).preferredColorScheme(.dark) }
#Preview("Group · loading") { GroupPreview(state: .loading) }
#Preview("Group · failed") { GroupPreview(state: .failed) }
#endif
