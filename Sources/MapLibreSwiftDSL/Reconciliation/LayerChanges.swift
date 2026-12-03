import MapLibre

@MainActor
package struct LayerChanges {
    package let captures: [String: StyleContentCapture<MLNStyleLayer>]
    package let removals: [MLNStyleLayer]
    package let additions: [StyleLayerDefinition]
    package let updates: [@MainActor () -> Void]

    package init(definitions: [StyleLayerDefinition], current: [MLNStyleLayer],
                 previous: [String: StyleContentCapture<MLNStyleLayer>], previousOrder: [String],
                 sourceRemovals: Set<String>)
    {
        captures = Dictionary(uniqueKeysWithValues: definitions.map { (
            $0.identifier,
            $0.captureStyleContent().scoped(to: type(of: $0))
        ) })
        let natives = Dictionary(uniqueKeysWithValues: current.map { ($0.identifier, $0) })
        var removed = Set<String>()
        var pendingUpdates: [@MainActor () -> Void] = []
        var added: [StyleLayerDefinition] = []
        var decisions: [String: StyleContentChange] = [:]
        for definition in definitions {
            let id = definition.identifier
            if let old = previous[id], let next = captures[id], let native = natives[id] {
                decisions[id] = next.change(from: old, native: native)
            } else {
                decisions[id] = .replace
            }
        }
        // Reinsert the sequence when membership or placement changes can affect insertion anchors.
        let rebuildSequence = previousOrder != definitions.map(\.identifier) || definitions.contains {
            if case .replace? = decisions[$0.identifier] {
                return true
            }
            return false
        } || !sourceRemovals.isEmpty
        for definition in definitions {
            let id = definition.identifier
            if rebuildSequence {
                removed.insert(id)
                added.append(definition)
            } else if case let .update(apply)? = decisions[id] {
                pendingUpdates.append(apply)
            }
        }
        let desiredIDs = Set(definitions.map(\.identifier))
        removals = current.filter { removed.contains($0.identifier) || !desiredIDs.contains($0.identifier) }
        additions = added
        updates = pendingUpdates
    }
}
