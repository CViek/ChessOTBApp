import Foundation

nonisolated struct GroupMember: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let displayName: String
    let sequence: Int64
    let joinedAt: String
    let isOrganizer: Bool
}
nonisolated struct GroupMemberPage: Codable, Sendable { let members: [GroupMember]; let nextCursor: Int64? }
nonisolated struct GroupMessage: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let groupID: UUID
    let sender: GroupPerson?
    let isMine: Bool
    let sequence: Int64
    let body: String
    let createdAt: String
    let eventID: UUID?
    var clientID: UUID? = nil
    enum CodingKeys: String, CodingKey { case id, groupID = "groupId", sender, isMine, sequence, body, createdAt, eventID = "eventId", clientID = "clientId" }
}
nonisolated struct GroupMessagePage: Codable, Sendable { let messages: [GroupMessage]; let nextCursor: Int64? }
nonisolated struct PendingGroupMessage: Codable, Equatable { let id: UUID; let body: String }

nonisolated struct GroupEvent: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let groupID: UUID
    let sequence: Int64
    let title: String
    let description: String
    let startsAt: Date
    let timeZone: String
    let place: MeetingPlace
    let status: String
    let version: Int
    let createdBy: GroupPerson?
    let canManage: Bool
    let myResponse: Bool?
    let goingCount: Int
    let attendees: [GroupPerson]
    var canRespond: Bool { status == "scheduled" && startsAt > .now }
    var formattedTime: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .full; formatter.timeStyle = .short
        formatter.timeZone = TimeZone(identifier: timeZone)
        return formatter.string(from: startsAt)
    }
    enum CodingKeys: String, CodingKey {
        case id, groupID = "groupId", sequence, title, description, startsAt, timeZone, place, status, version, createdBy, canManage, myResponse, goingCount, attendees
    }
    init(id: UUID, groupID: UUID, sequence: Int64, title: String, description: String, startsAt: Date, timeZone: String,
         place: MeetingPlace, status: String, version: Int, createdBy: GroupPerson?, canManage: Bool, myResponse: Bool?, goingCount: Int, attendees: [GroupPerson]) {
        self.id = id; self.groupID = groupID; self.sequence = sequence; self.title = title; self.description = description
        self.startsAt = startsAt; self.timeZone = timeZone; self.place = place; self.status = status; self.version = version
        self.createdBy = createdBy; self.canManage = canManage; self.myResponse = myResponse; self.goingCount = goingCount; self.attendees = attendees
    }
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id); groupID = try c.decode(UUID.self, forKey: .groupID)
        sequence = try c.decode(Int64.self, forKey: .sequence); title = try c.decode(String.self, forKey: .title)
        description = try c.decode(String.self, forKey: .description)
        startsAt = try MeetingTimestamp.decode(c.decode(String.self, forKey: .startsAt))
        timeZone = try c.decode(String.self, forKey: .timeZone); place = try c.decode(MeetingPlace.self, forKey: .place)
        status = try c.decode(String.self, forKey: .status); version = try c.decode(Int.self, forKey: .version)
        createdBy = try c.decodeIfPresent(GroupPerson.self, forKey: .createdBy); canManage = try c.decode(Bool.self, forKey: .canManage)
        myResponse = try c.decodeIfPresent(Bool.self, forKey: .myResponse); goingCount = try c.decode(Int.self, forKey: .goingCount)
        attendees = try c.decode([GroupPerson].self, forKey: .attendees)
    }
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(groupID, forKey: .groupID); try c.encode(sequence, forKey: .sequence)
        try c.encode(title, forKey: .title); try c.encode(description, forKey: .description)
        try c.encode(MeetingTimestamp.encode(startsAt), forKey: .startsAt); try c.encode(timeZone, forKey: .timeZone)
        try c.encode(place, forKey: .place); try c.encode(status, forKey: .status); try c.encode(version, forKey: .version)
        try c.encodeIfPresent(createdBy, forKey: .createdBy); try c.encode(canManage, forKey: .canManage)
        try c.encodeIfPresent(myResponse, forKey: .myResponse); try c.encode(goingCount, forKey: .goingCount); try c.encode(attendees, forKey: .attendees)
    }
}
nonisolated struct GroupEventPage: Codable, Sendable { let events: [GroupEvent]; let nextCursor: Int64? }
nonisolated struct GroupEventDraft: Equatable, Sendable {
    let title: String
    let description: String
    let startsAt: Date
    let timeZone: String
    let place: MeetingPlace
    func validated(requireFuture: Bool = true) throws -> GroupEventDraft {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let details = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...120).contains(title.unicodeScalars.count), title.rangeOfCharacter(from: .controlCharacters) == nil,
              details.unicodeScalars.count <= 2000,
              details.rangeOfCharacter(from: CharacterSet.controlCharacters.subtracting(CharacterSet(charactersIn: "\n\r\t"))) == nil,
              startsAt.timeIntervalSince1970.isFinite, (!requireFuture || startsAt > .now), TimeZone(identifier: timeZone) != nil else { throw GroupEventError.invalidDetails }
        return GroupEventDraft(title: title, description: details, startsAt: startsAt, timeZone: timeZone, place: try place.validated())
    }
}
nonisolated enum GroupEventError: LocalizedError {
    case invalidDetails
    var errorDescription: String? { String(localized: "Enter an event title, a future date, a valid time zone and an exact address. Details can be up to 2000 characters.") }
}

nonisolated enum GroupMessageValidation {
    static func normalized(_ body: String) -> String? {
        guard let text = MessageValidation.normalized(body),
              text.rangeOfCharacter(from: CharacterSet.controlCharacters.subtracting(CharacterSet(charactersIn: "\n\r\t"))) == nil else { return nil }
        return text
    }
}
