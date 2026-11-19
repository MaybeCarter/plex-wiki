import SwiftUI

/// The View menu's preview items: width, appearance, zoom and reload, after the toolbar items.
struct ViewCommands: Commands {
    @FocusedValue(\.previewModel) private var model
    @AppStorage("previewWidth") private var previewWidth = PreviewWidth.desktop
    @AppStorage("previewZoom") private var previewZoom = PreviewZoom.actualSize
    @AppStorage("previewAppearance") private var previewAppearance = PreviewAppearance.automatic

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Divider()
            Picker("Preview Width", selection: $previewWidth) {
                ForEach(PreviewWidth.allCases) { width in
                    Text(width.label)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Picker("Preview Appearance", selection: $previewAppearance) {
                ForEach(PreviewAppearance.allCases) { appearance in
                    Text(appearance.label)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Actual Size", action: resetZoom)
                .keyboardShortcut("0")
                .disabled(previewZoom == PreviewZoom.actualSize)
            Button("Zoom In", action: zoomIn)
                .keyboardShortcut("+")
                .disabled(previewZoom == PreviewZoom.steps.last)
            Button("Zoom Out", action: zoomOut)
                .keyboardShortcut("-")
                .disabled(previewZoom == PreviewZoom.steps.first)
            Divider()
            Button("Reload Preview", action: reload)
                .keyboardShortcut("r")
                .disabled(model == nil)
        }
    }

    private func resetZoom() {
        previewZoom = PreviewZoom.actualSize
    }

    private func zoomIn() {
        previewZoom = PreviewZoom.larger(than: previewZoom)
    }

    private func zoomOut() {
        previewZoom = PreviewZoom.smaller(than: previewZoom)
    }

    private func reload() {
        model?.rebuild()
    }
}
