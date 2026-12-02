import Foundation

/// Property for ef60fc4 ("uploads were re-inferred as on at every launch"):
/// an explicit stored toggle always wins, and once the one-time migration has
/// run, a missing stored value means OFF no matter whether keys exist.
@main
enum BugEf60fc4UploadToggleMigrationPropertyCheck {
    static func main() {
        // Pinned reproducer: a migrated install that adds keys later must stay off.
        precondition(!R2CredentialStore.resolvedEnabled(stored: nil, hasKeys: true, hasMigrated: true),
                     "ef60fc4: a missing value after migration must not re-infer on from keys")
        var cases = 0
        for stored in [nil, false, true] as [Bool?] {
            for hasKeys in [false, true] {
                for hasMigrated in [false, true] {
                    let result = R2CredentialStore.resolvedEnabled(stored: stored, hasKeys: hasKeys, hasMigrated: hasMigrated)
                    if let stored {
                        precondition(result == stored, "explicit choice \(stored) must win (keys \(hasKeys), migrated \(hasMigrated))")
                    } else if hasMigrated {
                        precondition(!result, "after migration a missing value means off (keys \(hasKeys))")
                    } else {
                        precondition(result == hasKeys, "the one-time migration turns uploads on only for existing keys")
                    }
                    cases += 1
                }
            }
        }
        print("upload toggle resolution: \(cases) of \(cases) input combinations")
    }
}
