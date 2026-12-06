import Foundation
import Testing
@testable import ChessOTBApp

@MainActor struct GroupCommunityTests {
    @Test func eventRequiresFutureTimeValidZoneAndExactAddress() throws {
        let place = MeetingUsabilityTests.place
        let draft = GroupEventDraft(title: "  Chess evening  ", description: "Bring a board", startsAt: .now.addingTimeInterval(86400), timeZone: "America/New_York", place: place)
        #expect(try draft.validated().title == "Chess evening")
        #expect(throws: (any Error).self) { try GroupEventDraft(title: "Chess", description: "", startsAt: .distantPast, timeZone: "UTC", place: place).validated() }
        #expect(throws: (any Error).self) { try GroupEventDraft(title: "Chess", description: "", startsAt: .distantFuture, timeZone: "Invalid/Zone", place: place).validated() }
    }
    @Test func failedGroupMessageRetainsItsRetryIdentityAcrossReopening() async throws {
        let service = CommunityDouble(), cache = try AccountCache(accountID: UUID(), inMemory: true), group = UUID()
        let first = GroupChatViewModel(groupID: group, service: service, cache: cache)
        first.draft = "Hello group"
        service.failure = .network
        await first.send()
        #expect(first.pending != nil)
        let reopened = GroupChatViewModel(groupID: group, service: service, cache: cache)
        service.failure = nil
        await reopened.send()
        #expect(service.sends.count == 2)
        #expect(service.sends[0] == service.sends[1])
        #expect(reopened.pending == nil)
        #expect(reopened.messages.count == 1)
    }
    @Test func membershipLossClearsPrivateMemberDataWithoutSigningOut() async {
        let service = CommunityDouble()
        let members = GroupMembersViewModel(groupID: UUID(), service: service)
        await members.refresh()
        #expect(members.members.count == 1)
        service.failure = .unauthorized
        await members.refresh()
        #expect(members.members.isEmpty)
        #expect(members.accessLost)
    }
    @Test func responseUsesTheVersionDisplayedWhenTheMemberTapped() async throws {
        let client = try HTTPStub.client { request in
            #expect(request.url?.path == "/rest/v1/rpc/respond_group_event")
            let body = try #require(JSONSerialization.jsonObject(with: HTTPStub.body(request)) as? [String: Any])
            #expect(body["p_expected_version"] as? Int == 7)
            #expect(body["p_going"] as? Bool == true)
            #expect(body["p_profile_id"] == nil)
            return (200, try JSONEncoder().encode(Self.event()))
        }
        _ = try await GroupService(client: client, auth: AuthDouble(), accountID: AccountFixtures.userID).respondEvent(id: UUID(), expectedVersion: 7, going: true)
    }
    @Test func acknowledgedMessageCannotRetryAsANewDraft() async throws {
        let service = CommunityDouble(), group = UUID()
        let model = GroupChatViewModel(groupID: group, service: service)
        model.draft = "First message"; service.failure = .network
        await model.send()
        let pending = try #require(model.pending)
        model.draft = "Second draft"
        service.failure = nil
        var delivered = GroupMessage(id: UUID(), groupID: group, sender: nil, isMine: true, sequence: 1, body: pending.body, createdAt: "", eventID: nil)
        delivered.clientID = pending.id; service.history = [delivered]
        await model.refresh()
        #expect(model.pending == nil)
        await model.retry(pending.id)
        #expect(service.sends.count == 1)
        #expect(model.draft == "Second draft")
    }
    @Test func eventSaveRetryUsesTheReviewedDetailsAndStableIdentity() async {
        let service = CommunityDouble()
        let model = GroupEventEditorViewModel(groupID: UUID(), service: service)
        model.title = "Chess evening"; model.place = MeetingUsabilityTests.place
        service.failure = .network
        await model.save()
        #expect(model.isRetrying)
        model.title = "A later edit"; service.failure = nil
        await model.save()
        #expect(service.eventSaves.count == 2)
        #expect(service.eventSaves[0].id == service.eventSaves[1].id)
        #expect(service.eventSaves[0].requestID == service.eventSaves[1].requestID)
        #expect(service.eventSaves[0].draft == service.eventSaves[1].draft)
    }
    @Test func accountMismatchCannotJoinOrReadGroupChat() async throws {
        let client = try HTTPStub.client { _ in Issue.record("Wrong account reached group transport"); return (200, Data("null".utf8)) }
        let service = GroupService(client: client, auth: AuthDouble(), accountID: UUID())
        await #expect(throws: APIError.unauthorized) { try await service.setMembership(groupID: UUID(), join: true) }
        await #expect(throws: APIError.unauthorized) { try await service.groupMessages(groupID: UUID(), before: nil) }
        await #expect(throws: APIError.unauthorized) { try await service.members(groupID: UUID(), after: nil) }
    }
    nonisolated static func event() -> GroupEvent {
        GroupEvent(id: UUID(), groupID: UUID(), sequence: 1, title: "Chess evening", description: "", startsAt: .now.addingTimeInterval(86400),
                   timeZone: "UTC", place: MeetingUsabilityTests.place, status: "scheduled", version: 1, createdBy: nil,
                   canManage: false, myResponse: nil, goingCount: 0, attendees: [])
    }
}

@MainActor final class CommunityDouble: GroupServiceProtocol {
    var failure: APIError?
    var sends: [UUID] = []
    var history: [GroupMessage] = []
    struct EventSave { let id: UUID; let requestID: UUID; let draft: GroupEventDraft }
    var eventSaves: [EventSave] = []
    @MainActor func search(settings: DiscoverySettings, cursor: String?) async throws -> GroupPage { GroupPage(groups: [], nextCursor: nil) }
    @MainActor func detail(id: UUID) async throws -> GroupListing? { nil }
    @MainActor func members(groupID: UUID, after: Int64?) async throws -> GroupMemberPage {
        if let failure { throw failure }
        return GroupMemberPage(members: [GroupMember(id: UUID(), displayName: "Member", sequence: 1, joinedAt: "", isOrganizer: false)], nextCursor: nil)
    }
    @MainActor func groupMessages(groupID: UUID, before: Int64?) async throws -> GroupMessagePage { GroupMessagePage(messages: history, nextCursor: nil) }
    @MainActor func sendGroupMessage(groupID: UUID, clientID: UUID, body: String) async throws -> GroupMessage {
        sends.append(clientID)
        if let failure { throw failure }
        return GroupMessage(id: UUID(), groupID: groupID, sender: nil, isMine: true, sequence: 1, body: body, createdAt: "", eventID: nil)
    }
    @MainActor func saveEvent(id: UUID, groupID: UUID, requestID: UUID, expectedVersion: Int?, draft: GroupEventDraft) async throws -> GroupEvent {
        eventSaves.append(EventSave(id: id, requestID: requestID, draft: draft))
        if let failure { throw failure }
        return GroupCommunityTests.event()
    }

}
