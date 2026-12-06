import Foundation
import Testing
@testable import ChessOTBApp

@MainActor struct GroupCreationTests {
    @Test func validatesAndNormalizesGroupDetailsAndApproximateArea() throws {
        let draft = try GroupDraft(name: "  Campus Chess  ", description: "  Casual games\nAll levels welcome.  ", area: DiscoveryFixtures.newYork).validated()
        #expect(draft.name == "Campus Chess")
        #expect(draft.description == "Casual games\nAll levels welcome.")
        #expect(draft.area.latitude == 40.71)
        #expect(throws: (any Error).self) { try GroupDraft(name: " ", description: "Games", area: DiscoveryFixtures.newYork).validated() }
        #expect(throws: (any Error).self) { try GroupDraft(name: "Chess", description: "", area: DiscoveryFixtures.newYork).validated() }
    }
    @Test func creationSendsNoClientOwnerOrContactIdentity() async throws {
        let id = UUID(), requestID = UUID()
        let client = try HTTPStub.client { request in
            #expect(request.url?.path == "/rest/v1/rpc/save_user_group")
            let body = try #require(JSONSerialization.jsonObject(with: HTTPStub.body(request)) as? [String: Any])
            #expect(body["p_id"] as? String == id.uuidString)
            #expect(body["p_request_id"] as? String == requestID.uuidString)
            #expect(body["p_expected_version"] is NSNull)
            #expect(body["p_owner_id"] == nil && body["p_contact_id"] == nil)
            #expect(body["p_name"] as? String == "Campus Chess")
            #expect(body["p_latitude"] as? Double == 40.71)
            return (200, try JSONEncoder().encode(Self.listing(id: id)))
        }
        let saved = try await GroupService(client: client, auth: AuthDouble(), accountID: AccountFixtures.userID)
            .save(id: id, requestID: requestID, expectedVersion: nil,
                  draft: GroupDraft(name: "Campus Chess", description: "Casual games", area: DiscoveryFixtures.newYork))
        #expect(saved.id == id)
    }
    @Test func failedSaveRetriesTheSameIdentityAndFrozenDraft() async {
        let service = GroupCreationDouble()
        let model = GroupEditorViewModel(service: service, initialArea: DiscoveryFixtures.newYork)
        model.name = "Campus Chess"; model.description = "Casual games"
        service.fail = true
        await model.save(area: DiscoveryFixtures.newYork)
        #expect(model.isRetrying)
        model.name = "Changed after uncertain response"
        service.fail = false
        await model.save(area: DiscoveryFixtures.boston)
        #expect(service.calls.count == 2)
        #expect(service.calls[0].id == service.calls[1].id)
        #expect(service.calls[0].requestID == service.calls[1].requestID)
        #expect(service.calls[0].draft == service.calls[1].draft)
        #expect(model.saved != nil)
    }
    @Test func ownedGroupsAreLoadedWithoutSearchArea() async {
        let service = GroupCreationDouble()
        let model = MyGroupsViewModel(service: service)
        await model.refresh()
        #expect(model.groups.map(\.id) == [service.value.id])
        #expect(model.errorMessage == nil)
    }
    @Test func staleEditExplainsHowToReloadAndDisablesFurtherSaves() async {
        let service = GroupCreationDouble(); service.failure = .conflict
        let model = GroupEditorViewModel(service: service, listing: service.value)
        await model.save(area: DiscoveryFixtures.newYork)
        #expect(model.hasConflict)
        #expect(!model.isRetrying)
        #expect(!model.canSave(area: DiscoveryFixtures.newYork))
        #expect(model.errorMessage?.contains("reopen") == true)
    }
    @Test func onlyOwnedListingsExposeRemovalAndUseDisplayedVersion() async {
        let service = GroupCreationDouble()
        service.value.canManage = false
        let model = GroupDetailViewModel(service: service)
        await model.load(id: service.value.id)
        await model.remove()
        #expect(service.removed.isEmpty)
        service.value.canManage = true
        await model.load(id: service.value.id)
        await model.remove()
        #expect(service.removed == [service.value.version])
        #expect(model.listing == nil && model.hasLoaded)
    }
    @Test func accountMismatchCannotCreateListOrRemoveGroups() async throws {
        let client = try HTTPStub.client { _ in Issue.record("Mismatched account reached transport"); return (200, Data("null".utf8)) }
        let service = GroupService(client: client, auth: AuthDouble(), accountID: UUID())
        await #expect(throws: APIError.unauthorized) { try await service.owned() }
        await #expect(throws: APIError.unauthorized) { try await service.remove(id: UUID(), expectedVersion: 1) }
        await #expect(throws: APIError.unauthorized) {
            try await service.save(id: UUID(), requestID: UUID(), expectedVersion: nil,
                draft: GroupDraft(name: "Chess", description: "Local games", area: DiscoveryFixtures.newYork))
        }
    }
    nonisolated static func listing(id: UUID = UUID()) -> GroupListing {
        GroupListing(id: id, name: "Campus Chess", areaName: "New York, NY", description: "Casual games",
                     contact: GroupPerson(id: UUID(), displayName: "Contact"), introduction: nil,
                     canManage: true, version: 1, area: DiscoveryFixtures.newYork)
    }
}

@MainActor final class GroupCreationDouble: GroupServiceProtocol {
    struct Call { let id: UUID; let requestID: UUID; let draft: GroupDraft }
    var calls: [Call] = []
    var fail = false
    var value = GroupCreationTests.listing()
    var failure: APIError?
    var removed: [Int?] = []
    @MainActor func search(settings: DiscoverySettings, cursor: String?) async throws -> GroupPage { GroupPage(groups: [value], nextCursor: nil) }
    @MainActor func detail(id: UUID) async throws -> GroupListing? { value }
    @MainActor func owned() async throws -> [GroupListing] { [value] }
    @MainActor func save(id: UUID, requestID: UUID, expectedVersion: Int?, draft: GroupDraft) async throws -> GroupListing {
        calls.append(Call(id: id, requestID: requestID, draft: draft))
        if let failure { throw failure }
        if fail { throw APIError.network }
        return value
    }
    @MainActor func remove(id: UUID, expectedVersion: Int) async throws { removed.append(expectedVersion) }
}
