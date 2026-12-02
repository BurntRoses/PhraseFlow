import Foundation
import Security

// A migration offer, never a permission cache. Only macOS can report current consent.
struct UpdatePermissions {
  private let defaults: UserDefaults
  init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

  static func identity(at url: URL) -> Data? {
    let flags = SecCSFlags()
    var code: SecStaticCode?, requirement: SecRequirement?, bytes: CFData?
    guard SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess, let code,
          SecCodeCopyDesignatedRequirement(code, flags, &requirement) == errSecSuccess, let requirement,
          SecRequirementCopyData(requirement, flags, &bytes) == errSecSuccess else { return nil }
    return bytes as Data?
  }

  func launch(identity: Data, build: String, previousBuild: String?, firstUse: Bool, missing: [Access]) -> Set<Access> {
    let prior = defaults.data(forKey: "release.accessIdentity")
    // Older builds recorded their last opened version but not their designated requirement.
    let changed = prior.map { $0 != identity } ?? (previousBuild.map { $0 != build } ?? false)
    defaults.set(identity, forKey: "release.accessIdentity")
    let previous = Set((defaults.stringArray(forKey: "release.accessToReconnect") ?? []).compactMap(Access.init(rawValue:)))
    let eligible = Set(missing).intersection([.insertText, .keyboard])
    let next = firstUse ? [] : (changed ? eligible : previous.intersection(eligible))
    save(next)
    return next
  }
  func save(_ remaining: Set<Access>) {
    defaults.set(remaining.map(\.rawValue).sorted(), forKey: "release.accessToReconnect")
  }
}
