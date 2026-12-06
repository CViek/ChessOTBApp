import SwiftUI

struct MyGroupsView: View {
    @StateObject private var model: MyGroupsViewModel
    let service: any GroupServiceProtocol
    let workspace: MessagingWorkspace?
    let initialArea: ApproximateArea?
    @State private var showCreate = false
    @State private var createdID: UUID?
    @State private var showCreated = false
    @State private var reload = 0
    @Environment(SessionViewModel.self) private var session
    init(service: any GroupServiceProtocol, workspace: MessagingWorkspace?, initialArea: ApproximateArea?) {
        self.service = service; self.workspace = workspace; self.initialArea = initialArea
        _model = StateObject(wrappedValue: MyGroupsViewModel(service: service))
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                Text("Your groups").font(DesignTokens.Typography.sectionTitle)
                if model.isLoading { ProgressView("Loading groups…") }
                if let error = model.errorMessage { AccountFeedback(message: error, isError: true) }
                if model.hasLoaded && model.groups.isEmpty && !model.isLoading {
                    Text("Create or join a group to find it here.").font(DesignTokens.Typography.notice)
                }
                ForEach(model.groups) { group in
                    NavigationLink {
                        GroupDetailView(id: group.id, service: service, workspace: workspace)
                    } label: {
                        HStack(spacing: 14) {
                            GroupGlyph()
                            VStack(alignment: .leading, spacing: 6) {
                                Text(group.name).font(DesignTokens.Typography.control)
                                Text(group.areaName).font(DesignTokens.Typography.notice).foregroundStyle(DesignTokens.Colors.muted)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Image("IconChevron").accessibilityHidden(true)
                        }.padding(.vertical, 12).contentShape(.rect)
                    }.accessibilityIdentifier("groups.owned.\(group.id.uuidString.lowercased())")
                    Divider()
                }
            }.padding(DesignTokens.Spacing.pageInset)
        }.background(DesignTokens.Colors.paper).navigationTitle("My Groups").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { Button { createdID = nil; showCreate = true } label: { Label("Create Group", systemImage: "plus") }.accessibilityIdentifier("groups.create") } }
            .navigationDestination(isPresented: $showCreated) {
                if let id = createdID { GroupDetailView(id: id, service: service, workspace: workspace) }
            }
            .sheet(isPresented: $showCreate, onDismiss: { if createdID != nil { showCreated = true } }) {
                NavigationStack { GroupEditorView(service: service, initialArea: initialArea) { group in
                    createdID = group.id; showCreate = false; reload += 1
                } }
            }
            .task(id: reload) { await model.refresh() }
            .refreshable { await model.refresh() }
            .task(id: model.needsSignIn) { if model.needsSignIn { await session.signOut() } }
    }
}
