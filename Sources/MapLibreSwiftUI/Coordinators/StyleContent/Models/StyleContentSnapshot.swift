import MapLibre
import MapLibreSwiftDSL

struct StyleContentSnapshot {
    var sources: [String: MLNSource] = [:]
    var managedSources: [String: ManagedSource] = [:]
    var managedLayers: [MLNStyleLayer] = []
}
