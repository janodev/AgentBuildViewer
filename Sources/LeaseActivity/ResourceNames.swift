import AgentLeaseCore

/// Resource names by lock file digest.
///
/// A lock file is named after a digest, so the resource's own name has to come from its metadata or
/// from a run record. Shared owners leave neither when they come from an adapter, which is why the
/// two resources AgentBuild itself defines are known upfront.
struct ResourceNames {
    private var byDigest: [String: String] = [:]
    private var known: Set<String> = []

    init() {
        learn(["host:compile", "host:test"])
    }

    subscript(digest: String) -> String? { byDigest[digest] }

    mutating func learn(_ names: some Sequence<String>) {
        for name in names where known.insert(name).inserted {
            guard let resource = try? ResourceName(name) else { continue }
            byDigest[resource.lockDigest] = name
        }
    }
}
