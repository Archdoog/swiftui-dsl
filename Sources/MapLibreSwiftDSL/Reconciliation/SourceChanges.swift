import MapLibre

@MainActor
package struct SourceChanges {
    package private(set) var retained: [String: ManagedSource] = [:]
    package private(set) var removals: [String: MLNSource]
    package private(set) var additions: [String: StyleSourceDeclaration] = [:]
    package private(set) var updates: [String: @MainActor () -> Void] = [:]
    package private(set) var callerSources: [MLNSource] = []

    package init(declarations: [String: StyleSourceDeclaration], sources: [String: MLNSource],
                 managedSources: [String: ManagedSource])
    {
        removals = managedSources.mapValues(\.native)
        for (id, declaration) in declarations {
            if let caller = declaration.callerSource {
                removals[id] = nil
                callerSources.append(sources[id] ?? caller)
                if sources[id] == nil {
                    additions[id] = declaration
                }
                continue
            }
            if let old = managedSources[id], let previous = old.declaration {
                switch declaration.capture.change(from: previous, native: old.native) {
                case .retain:
                    retained[id] = ManagedSource(native: old.native, declaration: declaration.capture)
                    removals[id] = nil
                    continue
                case let .update(apply):
                    retained[id] = ManagedSource(native: old.native, declaration: declaration.capture)
                    removals[id] = nil
                    updates[id] = apply
                    continue
                case .replace:
                    break
                }
            }
            additions[id] = declaration
        }
    }
}
