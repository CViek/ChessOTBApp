import SwiftUI

struct GroupChatView: View {
    let groupName: String
    let service: any GroupCommunityServing
    let cache: AccountCache?
    @StateObject private var model: GroupChatViewModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(SessionViewModel.self) private var session
    @State private var action: Action?
    private enum Action: Hashable { case send(UUID), retry(UUID), older(UUID) }
    private var active: Bool { scenePhase == .active && !session.isSigningOut && (cache?.isActive ?? true) }
    init(groupID: UUID, groupName: String, service: any GroupCommunityServing, cache: AccountCache?) {
        self.groupName = groupName; self.service = service; self.cache = cache
        _model = StateObject(wrappedValue: GroupChatViewModel(groupID: groupID, service: service, cache: cache))
    }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Text(groupName).font(DesignTokens.Typography.eyebrow)
                    if let error = model.errorMessage { AccountFeedback(message: error, isError: true) }
                    if model.isLoading { ProgressView("Loading messages…") }
                    if model.nextCursor != nil { PrimaryButton(title: "Load older messages", kind: .quiet) { action = .older(UUID()) }.disabled(model.isLoadingMore) }
                    ForEach(model.messages) { message in
                        VStack(alignment: message.isMine ? .trailing : .leading, spacing: 5) {
                            Text(message.sender?.displayName ?? String(localized: "Former member"))
                                .font(DesignTokens.Typography.caption).foregroundStyle(DesignTokens.Colors.muted)
                            if let eventID = message.eventID {
                                NavigationLink {
                                    GroupEventDetailView(id: eventID, service: service, cache: cache)
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(message.body).font(DesignTokens.Typography.control)
                                        Label("View event", systemImage: "calendar").font(DesignTokens.Typography.notice)
                                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                                        .background(DesignTokens.Colors.surface, in: .rect(cornerRadius: 12))
                                }.buttonStyle(.plain)
                            } else { MessageBubble(bodyText: message.body, mine: message.isMine) }
                        }.frame(maxWidth: .infinity, alignment: message.isMine ? .trailing : .leading).id(message.id)
                    }
                    if let pending = model.pending {
                        MessageBubble(bodyText: pending.body, mine: true)
                        if model.isSending { Text("Sending…").font(DesignTokens.Typography.caption) }
                        else { Button("Not sent. Retry") { action = .retry(pending.id) }.frame(minHeight: 44).accessibilityIdentifier("groups.chat.retry") }
                    }
                    if model.messages.isEmpty && !model.isLoading && model.errorMessage == nil {
                        Text("Start the group conversation.").font(DesignTokens.Typography.notice)
                    }
                }.padding(22)
            }.defaultScrollAnchor(.bottom).scrollDismissesKeyboard(.interactively)
                .refreshable { await model.refresh() }
                .onChange(of: model.messages.last?.id) { _, id in
                    if let id { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .bottom) } }
                }
        }.background(DesignTokens.Colors.paper).navigationTitle("Group Chat").navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(alignment: .bottom, spacing: 10) {
                    TextField("Message the group", text: $model.draft, axis: .vertical)
                        .font(DesignTokens.Typography.field).lineLimit(1...6).padding(12)
                        .background(DesignTokens.Colors.surface, in: .rect(cornerRadius: 12)).accessibilityIdentifier("groups.chat.draft")
                    Button { action = .send(UUID()) } label: { Image("IconSend").frame(width: 44, height: 44) }
                        .accessibilityLabel("Send message").accessibilityIdentifier("groups.chat.send").disabled(!model.canSend)
                }.padding(12).background(DesignTokens.Colors.paper).overlay(alignment: .top) { Divider() }
                    .disabled(model.accessLost || !active)
            }
            .task(id: action) {
                guard let action else { return }
                switch action {
                case .send: await model.send()
                case .retry(let id): await model.retry(id)
                case .older: await model.loadMore()
                }
                if self.action == action { self.action = nil }
            }
            .task(id: active) {
                guard active else { return }
                repeat {
                    await model.refresh()
                    if model.accessLost { return }
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                } while !Task.isCancelled
            }
    }
}
