import Foundation

nonisolated protocol GroupCommunityServing: Sendable {
    func setMembership(groupID: UUID, join: Bool) async throws -> GroupListing
    func members(groupID: UUID, after: Int64?) async throws -> GroupMemberPage
    func groupMessages(groupID: UUID, before: Int64?) async throws -> GroupMessagePage
    func sendGroupMessage(groupID: UUID, clientID: UUID, body: String) async throws -> GroupMessage
    func events(groupID: UUID, before: Int64?) async throws -> GroupEventPage
    func event(id: UUID) async throws -> GroupEvent
    func saveEvent(id: UUID, groupID: UUID, requestID: UUID, expectedVersion: Int?, draft: GroupEventDraft) async throws -> GroupEvent
    func respondEvent(id: UUID, expectedVersion: Int, going: Bool) async throws -> GroupEvent
    func cancelEvent(id: UUID, expectedVersion: Int) async throws -> GroupEvent
}

extension GroupService {
    func setMembership(groupID: UUID, join: Bool) async throws -> GroupListing {
        try await client.request("rest/v1/rpc/set_group_membership", method: "POST", body: JSONEncoder().encode(MembershipRequest(p_group_id: groupID, p_join: join)), token: token())
    }
    func members(groupID: UUID, after: Int64?) async throws -> GroupMemberPage {
        try await client.request("rest/v1/rpc/list_group_members", method: "POST", body: JSONEncoder().encode(MembersRequest(p_group_id: groupID, p_after: after, p_limit: 50)), token: token())
    }
    func groupMessages(groupID: UUID, before: Int64?) async throws -> GroupMessagePage {
        try await client.request("rest/v1/rpc/group_message_history", method: "POST", body: JSONEncoder().encode(PageRequest(p_group_id: groupID, p_before: before, p_limit: 50)), token: token())
    }
    func sendGroupMessage(groupID: UUID, clientID: UUID, body: String) async throws -> GroupMessage {
        guard let body = GroupMessageValidation.normalized(body) else { throw APIError.rejected }
        return try await client.request("rest/v1/rpc/send_group_message", method: "POST", body: JSONEncoder().encode(MessageRequest(p_group_id: groupID, p_client_id: clientID, p_body: body)), token: token())
    }
    func events(groupID: UUID, before: Int64?) async throws -> GroupEventPage {
        try await client.request("rest/v1/rpc/list_group_events", method: "POST", body: JSONEncoder().encode(PageRequest(p_group_id: groupID, p_before: before, p_limit: 50)), token: token())
    }
    func event(id: UUID) async throws -> GroupEvent {
        try await client.request("rest/v1/rpc/get_group_event", method: "POST", body: JSONEncoder().encode(["p_id": id]), token: token())
    }
    func saveEvent(id: UUID, groupID: UUID, requestID: UUID, expectedVersion: Int?, draft: GroupEventDraft) async throws -> GroupEvent {
        let draft = try draft.validated(requireFuture: false)
        return try await client.request("rest/v1/rpc/save_group_event", method: "POST",
            body: JSONEncoder().encode(EventSaveRequest(p_id: id, p_group_id: groupID, p_request_id: requestID, p_expected_version: expectedVersion,
                                                       p_title: draft.title, p_description: draft.description, p_starts_at: MeetingTimestamp.encode(draft.startsAt), p_time_zone: draft.timeZone, p_place: draft.place)), token: token())
    }
    func respondEvent(id: UUID, expectedVersion: Int, going: Bool) async throws -> GroupEvent {
        try await client.request("rest/v1/rpc/respond_group_event", method: "POST", body: JSONEncoder().encode(EventResponseRequest(p_id: id, p_expected_version: expectedVersion, p_going: going)), token: token())
    }
    func cancelEvent(id: UUID, expectedVersion: Int) async throws -> GroupEvent {
        try await client.request("rest/v1/rpc/cancel_group_event", method: "POST", body: JSONEncoder().encode(EventVersionRequest(p_id: id, p_expected_version: expectedVersion)), token: token())
    }
    private struct MembershipRequest: Encodable { let p_group_id: UUID; let p_join: Bool }
    private struct MembersRequest: Encodable { let p_group_id: UUID; let p_after: Int64?; let p_limit: Int }
    private struct PageRequest: Encodable { let p_group_id: UUID; let p_before: Int64?; let p_limit: Int }
    private struct MessageRequest: Encodable { let p_group_id: UUID; let p_client_id: UUID; let p_body: String }
    private struct EventResponseRequest: Encodable { let p_id: UUID; let p_expected_version: Int; let p_going: Bool }
    private struct EventVersionRequest: Encodable { let p_id: UUID; let p_expected_version: Int }
    private struct EventSaveRequest: Encodable {
        let p_id: UUID; let p_group_id: UUID; let p_request_id: UUID; let p_expected_version: Int?
        let p_title: String; let p_description: String; let p_starts_at: String; let p_time_zone: String; let p_place: MeetingPlace
        enum CodingKeys: String, CodingKey { case p_id, p_group_id, p_request_id, p_expected_version, p_title, p_description, p_starts_at, p_time_zone, p_place }
        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(p_id, forKey: .p_id); try c.encode(p_group_id, forKey: .p_group_id); try c.encode(p_request_id, forKey: .p_request_id)
            try c.encode(p_expected_version, forKey: .p_expected_version); try c.encode(p_title, forKey: .p_title); try c.encode(p_description, forKey: .p_description)
            try c.encode(p_starts_at, forKey: .p_starts_at); try c.encode(p_time_zone, forKey: .p_time_zone); try c.encode(p_place, forKey: .p_place)
        }
    }
}

extension GroupCommunityServing {
    func setMembership(groupID: UUID, join: Bool) async throws -> GroupListing { throw APIError.unavailable }
    func members(groupID: UUID, after: Int64?) async throws -> GroupMemberPage { throw APIError.unavailable }
    func groupMessages(groupID: UUID, before: Int64?) async throws -> GroupMessagePage { throw APIError.unavailable }
    func sendGroupMessage(groupID: UUID, clientID: UUID, body: String) async throws -> GroupMessage { throw APIError.unavailable }
    func events(groupID: UUID, before: Int64?) async throws -> GroupEventPage { throw APIError.unavailable }
    func event(id: UUID) async throws -> GroupEvent { throw APIError.unavailable }
    func saveEvent(id: UUID, groupID: UUID, requestID: UUID, expectedVersion: Int?, draft: GroupEventDraft) async throws -> GroupEvent { throw APIError.unavailable }
    func respondEvent(id: UUID, expectedVersion: Int, going: Bool) async throws -> GroupEvent { throw APIError.unavailable }
    func cancelEvent(id: UUID, expectedVersion: Int) async throws -> GroupEvent { throw APIError.unavailable }
}
