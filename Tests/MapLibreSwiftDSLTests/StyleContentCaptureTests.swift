import MapLibre
import Testing
@testable import MapLibreSwiftDSL

@MainActor
struct StyleContentCaptureTests {
    @Test("Shape data changes produce a deferred update")
    func deferShapeUpdate() throws {
        let first = shape(latitude: 1)
        let next = shape(latitude: 12)
        let native = try #require(first.makeMGLSource() as? MLNShapeSource)
        let before = first.captureStyleContent()
        let after = next.captureStyleContent()

        let change = after.change(from: before, native: native)

        #expect(native.shape?.coordinate.latitude == 1)
        guard case let .update(apply) = change else {
            Issue.record("Expected a deferred source update.")
            return
        }
        apply()
        #expect(native.shape?.coordinate.latitude == 12)
    }

    @Test("A constructor option change requires replacement")
    func replaceOptions() {
        let first = shape(latitude: 1)
        let next = shape(latitude: 1, options: [.lineDistanceMetrics: true])

        let change = next.captureStyleContent().change(from: first.captureStyleContent(), native: first.makeMGLSource())

        guard case .replace = change else {
            Issue.record("Expected source replacement.")
            return
        }
    }

    @Test("All built-in layers retain matching declarations")
    func retainLayers() {
        let source = shape(latitude: 1)
        let definitions: [StyleLayerDefinition] = [
            BackgroundLayer(identifier: "background"),
            LineStyleLayer(identifier: "line", source: source),
            CircleStyleLayer(identifier: "circle", source: source),
            FillStyleLayer(identifier: "fill", source: source),
            SymbolStyleLayer(identifier: "symbol", source: source),
        ]
        for definition in definitions {
            let change = definition.captureStyleContent().change(
                from: definition.captureStyleContent(),
                native: MLNBackgroundStyleLayer(identifier: definition.identifier)
            )
            guard case .retain = change else {
                Issue.record("Expected an unchanged layer to remain installed.")
                continue
            }
        }
    }

    @Test("Layer properties and placement participate in comparison")
    func compareLayerProperties() {
        let layer = LineStyleLayer(identifier: "line", source: shape(latitude: 1))
        let changed: [StyleLayerDefinition] = [layer.lineWidth(2), layer.visible(false),
                                               layer.renderBelow(.all), layer.minimumZoomLevel(4)]
        for next in changed {
            #expect(!next.captureStyleContent().matches(layer.captureStyleContent()))
        }
    }

    @Test("Custom source captures can reuse native objects without shape-specific rules")
    func customSourceUpdate() {
        let old: any Source = UpdatingSource(value: 1)
        let next: any Source = UpdatingSource(value: 2)
        let native = old.makeMGLSource()
        let change = next.captureStyleContent().change(from: old.captureStyleContent(), native: native)

        guard case let .update(apply) = change else {
            Issue.record("Expected a custom source update.")
            return
        }
        apply()
        #expect((native as? MLNShapeSource)?.url?.absoluteString == "https://example.com/2.geojson")
    }

    @Test("Unrelated custom declarations cannot share captured state")
    func distinguishCustomTypes() {
        let old = UpdatingSource(value: 1)
        let previous = StyleLayerSource.source(old).reconciliationDeclaration
        let next = StyleLayerSource.source(OtherUpdatingSource(value: 1)).reconciliationDeclaration
        let native = old.makeMGLSource()
        let changes = SourceChanges(declarations: ["custom": next], sources: ["custom": native],
                                    managedSources: ["custom": ManagedSource(
                                        native: native,
                                        declaration: previous.capture
                                    )])

        #expect(changes.removals["custom"] === native)
        #expect(changes.additions["custom"] != nil)
        #expect(changes.retained.isEmpty)
    }

    @Test("Custom layers defer property updates until the plan is applied")
    func updateCustomLayer() {
        let old = UpdatingLayer()
        let next = old.visible(false)
        let native = old.makeMLNStyleLayer()
        let changes = LayerChanges(definitions: [next], current: [native],
                                   previous: [old.identifier: old.captureStyleContent().scoped(to: UpdatingLayer.self)],
                                   previousOrder: [old.identifier], sourceRemovals: [])

        #expect(native.isVisible)
        #expect(changes.removals.isEmpty)
        #expect(changes.additions.isEmpty)
        #expect(changes.updates.count == 1)
        for apply in changes.updates {
            apply()
        }
        #expect(!native.isVisible)
    }

    private func shape(latitude: Double, options: [MLNShapeSourceOption: Any]? = nil) -> ShapeSource {
        ShapeSource(identifier: "route", options: options) {
            MLNPointFeature(coordinate: .init(latitude: latitude, longitude: 2))
        }
    }
}

private struct UpdatingSource: Source {
    let identifier = "custom"
    let value: Int

    func makeMGLSource() -> MLNSource {
        MLNShapeSource(identifier: identifier, shapes: [], options: nil)
    }

    @MainActor
    func captureStyleContent() -> StyleContentCapture<MLNSource> {
        StyleContentCapture(state: value, matches: { $0 == $1 }, change: { old, next, native in
            guard let native = native as? MLNShapeSource else { return .replace }
            if old == next {
                return .retain
            }
            return .update {
                native.url = URL(string: "https://example.com/\(next).geojson")
            }
        })
    }
}

private struct OtherUpdatingSource: Source {
    let identifier = "custom"
    let value: Int

    func makeMGLSource() -> MLNSource {
        MLNShapeSource(identifier: identifier, shapes: [], options: nil)
    }

    @MainActor
    func captureStyleContent() -> StyleContentCapture<MLNSource> {
        StyleContentCapture(state: value, matches: { $0 == $1 }, change: { _, _, _ in .retain })
    }
}

private struct UpdatingLayer: StyleLayer {
    let identifier = "custom-layer"
    var isVisible = true
    var minimumZoomLevel: Float?
    var maximumZoomLevel: Float?
    var insertionPosition: LayerInsertionPosition = .above(.all)

    func makeMLNStyleLayer() -> MLNStyleLayer {
        MLNBackgroundStyleLayer(identifier: identifier)
    }

    @MainActor
    func captureStyleContent() -> StyleContentCapture<MLNStyleLayer> {
        StyleContentCapture(state: isVisible, matches: { $0 == $1 }, change: { old, next, native in
            if old == next {
                return .retain
            }
            return .update { native.isVisible = next }
        })
    }
}
