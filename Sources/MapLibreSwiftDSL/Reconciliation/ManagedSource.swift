import MapLibre

package struct ManagedSource {
    package let native: MLNSource
    package let declaration: StyleContentCapture<MLNSource>?

    package init(native: MLNSource, declaration: StyleContentCapture<MLNSource>?) {
        self.native = native
        self.declaration = declaration
    }
}
