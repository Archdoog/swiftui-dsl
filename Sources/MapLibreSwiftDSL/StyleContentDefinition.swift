import Foundation
import MapLibre

/// A declaration that captures its rules for native object reuse.
public protocol StyleContentDefinition {
    /// The native object produced by this declaration.
    associatedtype Native: AnyObject

    /// Captures comparison values before mutable declaration data can change.
    /// - Returns: The captured values and the rules for the next update.
    @MainActor
    func captureStyleContent() -> StyleContentCapture<Native>
}

/// A change to an installed native object.
public enum StyleContentChange {
    /// Keeps the object without a property update.
    case retain
    /// Updates the object after the complete content plan passes validation.
    case update(@MainActor () -> Void)
    /// Removes the object and creates its replacement.
    case replace
}

/// Captured declaration values and their native object update rules.
///
/// Capture mutable comparison values by value.
/// Comparison and change planning must not mutate native objects or call factories.
@MainActor
public struct StyleContentCapture<Native: AnyObject> {
    private var scope: ObjectIdentifier?
    private let state: Any
    private let matchesState: (Any) -> Bool
    private let planChange: @MainActor (Any, Native) -> StyleContentChange

    /// Creates a capture with type-specific comparison and update rules.
    /// - Parameters:
    ///   - state: The comparison values at capture time.
    ///   - matches: Compares this state with another declaration of the same state type.
    ///   - change: Plans the change from the previous state to this state for an installed object.
    public init<State>(
        state: State,
        matches: @escaping (State, State) -> Bool,
        change: @escaping @MainActor (State, State, Native) -> StyleContentChange
    ) {
        self.state = state
        matchesState = { other in
            guard let other = other as? State else { return false }
            return matches(state, other)
        }
        planChange = { previous, native in
            guard let previous = previous as? State else { return .replace }
            return change(previous, state, native)
        }
    }

    package func scoped(to definitionType: Any.Type) -> Self {
        var capture = self
        capture.scope = ObjectIdentifier(definitionType)
        return capture
    }

    package func matches(_ other: Self) -> Bool {
        scope == other.scope && matchesState(other.state) && other.matchesState(state)
    }

    @MainActor
    package func change(from previous: Self, native: Native) -> StyleContentChange {
        guard scope == previous.scope else { return .replace }
        return planChange(previous.state, native)
    }
}

@MainActor
public extension Source {
    /// Captures a custom source with replacement as the default update rule.
    /// - Returns: A capture that requires replacement on each refresh.
    func captureStyleContent() -> StyleContentCapture<MLNSource> {
        StyleContentCapture(state: self, matches: { lhs, rhs in
            type(of: lhs) is AnyClass && (lhs as AnyObject) === (rhs as AnyObject)
        }, change: { _, _, _ in .replace })
    }
}

@MainActor
public extension ShapeSource {
    /// Captures the source options and data for selective updates.
    /// - Returns: A capture that updates data in place when constructor options match.
    func captureStyleContent() -> StyleContentCapture<MLNSource> {
        StyleContentCapture(state: capturedForComparison(), matches: { $0.matches($1) }, change: { old, next, native in
            guard old.identifier == next.identifier, old.hasSameOptions(as: next),
                  let native = native as? MLNShapeSource else { return .replace }
            return old.hasSameData(as: next) ? .retain : .update { next.apply(to: native) }
        })
    }
}

@MainActor
package struct StyleSourceDeclaration {
    package let identifier: String
    package let capture: StyleContentCapture<MLNSource>
    package let callerSource: MLNSource?
    package let makeSource: () -> MLNSource

    package var isManaged: Bool {
        callerSource == nil
    }

    package func matches(_ other: Self) -> Bool {
        identifier == other.identifier && isManaged == other.isManaged && capture.matches(other.capture)
    }
}

@MainActor
extension StyleLayerSource: StyleContentDefinition {
    /// The native source type.
    public typealias Native = MLNSource

    /// Captures the source declaration and its ownership rules.
    /// - Returns: A capture for a managed declaration or a caller-owned native object.
    public func captureStyleContent() -> StyleContentCapture<MLNSource> {
        switch self {
        case let .source(source): source.captureStyleContent()
        case let .mglSource(native):
            StyleContentCapture(state: native, matches: { $0 === $1 }, change: { _, _, _ in .retain })
        }
    }

    package var reconciliationDeclaration: StyleSourceDeclaration {
        switch self {
        case let .source(source):
            StyleSourceDeclaration(identifier: identifier,
                                   capture: captureStyleContent().scoped(to: type(of: source)), callerSource: nil,
                                   makeSource: source.makeMGLSource)
        case let .mglSource(native):
            StyleSourceDeclaration(identifier: identifier, capture: captureStyleContent(), callerSource: native,
                                   makeSource: { native })
        }
    }

    package func matches(_ other: Self) -> Bool {
        reconciliationDeclaration.matches(other.reconciliationDeclaration)
    }
}

@MainActor
public extension StyleLayerDefinition {
    /// Captures a custom layer with replacement as the default update rule.
    /// - Returns: A capture that requires replacement on each refresh.
    func captureStyleContent() -> StyleContentCapture<MLNStyleLayer> {
        StyleContentCapture(state: self, matches: { _, _ in false }, change: { _, _, _ in .replace })
    }
}

private struct LayerComparison {
    let type: ObjectIdentifier
    let identifier: String
    let position: LayerInsertionPosition
    let properties: NSArray

    func matches(_ other: Self) -> Bool {
        type == other.type && identifier == other.identifier && position == other.position && properties == other
            .properties
    }
}

@MainActor
extension StyleLayerDefinition {
    func captureLayer(properties: [Any?]) -> StyleContentCapture<MLNStyleLayer> {
        let common: [Any?] = [isVisible, minimumZoomLevel, maximumZoomLevel,
                              (self as? SourceBoundStyleLayerDefinition)?.source.identifier,
                              (self as? SourceBoundStyleLayerDefinition)?.sourceLayerIdentifier]
        let state = LayerComparison(type: ObjectIdentifier(Self.self), identifier: identifier,
                                    position: insertionPosition,
                                    properties: NSArray(array: (common + properties).map { $0 ?? NSNull() }))
        return StyleContentCapture(state: state, matches: { $0.matches($1) }, change: { old, next, _ in
            old.matches(next) ? .retain : .replace
        })
    }
}
