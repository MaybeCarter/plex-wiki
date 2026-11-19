import SwiftUI

/// What the menu bar commands act on in the frontmost newsletter window.
extension FocusedValues {
    @Entry var previewModel: PreviewModel?
    @Entry var editorController: EditorController?
    @Entry var themeChoice: Binding<String>?
}
