import Foundation

nonisolated struct GroupDraft: Equatable, Sendable {
    let name: String
    let description: String
    let area: ApproximateArea
    func validated() throws -> GroupDraft {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let details = description.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let allowedWhitespace = CharacterSet(charactersIn: "\n\r\t")
        guard (1...120).contains(title.unicodeScalars.count), title.rangeOfCharacter(from: .controlCharacters) == nil else { throw GroupDraftError.invalidName }
        guard (1...2000).contains(details.unicodeScalars.count),
              details.rangeOfCharacter(from: CharacterSet.controlCharacters.subtracting(allowedWhitespace)) == nil else { throw GroupDraftError.invalidDescription }
        return GroupDraft(name: title, description: details, area: try area.validated())
    }
}

nonisolated enum GroupDraftError: LocalizedError {
    case invalidName, invalidDescription
    var errorDescription: String? {
        switch self {
        case .invalidName: String(localized: "Enter a group name of 1–120 characters.")
        case .invalidDescription: String(localized: "Enter a description of 1–2000 characters.")
        }
    }
}
