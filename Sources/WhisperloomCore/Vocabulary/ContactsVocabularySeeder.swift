import Contacts
import Foundation

/// Opt-in local macOS Contacts seeder (Spec Section 1 & 7).
/// Imports unique first names, last names, and organization names into the personal vocabulary
/// so people's names spell accurately from day one. Zero contact data ever leaves the Mac.
public enum ContactsVocabularySeeder {
    public struct SeedResult: Sendable {
        public let importedNames: [String]
        public let authorizationDenied: Bool
    }

    public static func importContactNames() async -> SeedResult {
        let store = CNContactStore()
        let status = CNContactStore.authorizationStatus(for: .contacts)

        if status == .notDetermined {
            let granted = (try? await store.requestAccess(for: .contacts)) ?? false
            guard granted else {
                return SeedResult(importedNames: [], authorizationDenied: true)
            }
        } else if status != .authorized {
            return SeedResult(importedNames: [], authorizationDenied: true)
        }

        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor
        ]

        var seen = Set<String>()
        var names: [String] = []

        let request = CNContactFetchRequest(keysToFetch: keys)
        try? store.enumerateContacts(with: request) { contact, _ in
            let candidates = [
                contact.givenName,
                contact.familyName,
                contact.organizationName,
                [contact.givenName, contact.familyName]
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    .joined(separator: " ")
            ]

            for raw in candidates {
                let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard cleaned.count >= 3, cleaned.count <= 36 else { continue }
                let key = cleaned.lowercased()
                guard !DoubleMetaphone.protectedCommonWords.contains(key) else { continue }
                if seen.insert(key).inserted {
                    names.append(cleaned)
                }
            }
        }

        return SeedResult(importedNames: names.sorted(), authorizationDenied: false)
    }
}
