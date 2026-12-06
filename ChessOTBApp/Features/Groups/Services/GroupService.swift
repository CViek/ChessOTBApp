import Foundation

nonisolated protocol GroupServiceProtocol: GroupCommunityServing {
    func search(settings: DiscoverySettings, cursor: String?) async throws -> GroupPage
    func detail(id: UUID) async throws -> GroupListing?
    func owned() async throws -> [GroupListing]
    func save(id: UUID, requestID: UUID, expectedVersion: Int?, draft: GroupDraft) async throws -> GroupListing
    func remove(id: UUID, expectedVersion: Int) async throws
}
nonisolated struct GroupService: GroupServiceProtocol {
    let client: APIClient
    let auth: any AuthServiceProtocol
    let accountID: UUID
    func token() async throws -> String {
        let session = try await auth.validSession()
        guard session.user.id == accountID else { throw APIError.unauthorized }
        try Task.checkCancellation()
        return session.accessToken
    }
    func search(settings: DiscoverySettings, cursor: String?) async throws -> GroupPage {
        let area = try settings.area.validated()
        let body = try JSONEncoder().encode(SearchRequest(p_latitude: area.latitude, p_longitude: area.longitude,
                                                         p_radius_miles: settings.radius.rawValue, p_cursor: cursor, p_limit: 20))
        return try await client.request("rest/v1/rpc/search_groups", method: "POST", body: body, token: token())
    }
    func detail(id: UUID) async throws -> GroupListing? {
        try await client.request("rest/v1/rpc/get_group_listing", method: "POST", body: JSONEncoder().encode(["p_id": id.uuidString]), token: token())
    }
    func owned() async throws -> [GroupListing] {
        try await client.request("rest/v1/rpc/list_my_groups", method: "POST", body: Data("{}".utf8), token: token())
    }
    func save(id: UUID, requestID: UUID, expectedVersion: Int?, draft: GroupDraft) async throws -> GroupListing {
        let draft = try draft.validated()
        return try await client.request("rest/v1/rpc/save_user_group", method: "POST", body: JSONEncoder().encode(
            SaveRequest(p_id: id, p_request_id: requestID, p_expected_version: expectedVersion,
                        p_name: draft.name, p_description: draft.description, p_area_name: draft.area.name,
                        p_latitude: draft.area.latitude, p_longitude: draft.area.longitude, p_country_code: draft.area.countryCode)), token: token())
    }
    func remove(id: UUID, expectedVersion: Int) async throws {
        try await client.send("rest/v1/rpc/remove_user_group", body: JSONEncoder().encode(RemoveRequest(p_id: id, p_expected_version: expectedVersion)), token: token())
    }
    private struct SaveRequest: Encodable {
        let p_id: UUID
        let p_request_id: UUID
        let p_expected_version: Int?
        let p_name: String
        let p_description: String
        let p_area_name: String
        let p_latitude: Double
        let p_longitude: Double
        let p_country_code: String
        enum CodingKeys: String, CodingKey {
            case p_id, p_request_id, p_expected_version, p_name, p_description, p_area_name, p_latitude, p_longitude, p_country_code
        }
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(p_id, forKey: .p_id)
            try container.encode(p_request_id, forKey: .p_request_id)
            // PostgREST needs an explicit null to select the creation path.
            try container.encode(p_expected_version, forKey: .p_expected_version)
            try container.encode(p_name, forKey: .p_name)
            try container.encode(p_description, forKey: .p_description)
            try container.encode(p_area_name, forKey: .p_area_name)
            try container.encode(p_latitude, forKey: .p_latitude)
            try container.encode(p_longitude, forKey: .p_longitude)
            try container.encode(p_country_code, forKey: .p_country_code)
        }
    }
    private struct RemoveRequest: Encodable { let p_id: UUID; let p_expected_version: Int }
    private struct SearchRequest: Encodable {
        let p_latitude: Double; let p_longitude: Double; let p_radius_miles: Int
        let p_cursor: String?; let p_limit: Int
    }
}
nonisolated struct UnavailableGroupService: GroupServiceProtocol {
    func search(settings: DiscoverySettings, cursor: String?) async throws -> GroupPage { throw APIError.invalidConfiguration }
    func detail(id: UUID) async throws -> GroupListing? { throw APIError.invalidConfiguration }
}

// Read-only preview/test services can keep their existing implementation.
extension GroupServiceProtocol {
    func owned() async throws -> [GroupListing] { throw APIError.unavailable }
    func save(id: UUID, requestID: UUID, expectedVersion: Int?, draft: GroupDraft) async throws -> GroupListing { throw APIError.unavailable }
    func remove(id: UUID, expectedVersion: Int) async throws { throw APIError.unavailable }
}
