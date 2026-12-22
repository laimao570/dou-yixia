import SwiftUI

/// The presenter survives removal of the currently blocked video from the pager.
struct DYHashtagFilterPresentation: ViewModifier {
    private struct Selection: Identifiable {
        let id = UUID()
        let tags: [String]
    }
    @State private var selection: Selection?

    func body(content: Content) -> some View {
        content
            .environment(\.dyManageHashtags, { selection = Selection(tags: $0) })
            .environment(\.dyHashtagFilterPresented, selection != nil)
            .sheet(item: $selection) { value in
                DYHashtagFilterScreen(currentTags: value.tags)
            }
    }
}

private struct DyManageHashtagsKey: EnvironmentKey {
    static let defaultValue: (([String]) -> Void)? = nil
}
private struct DyHashtagFilterPresentedKey: EnvironmentKey {
    static let defaultValue: Bool = false
}
private struct DySearchHashtagKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

extension EnvironmentValues {
    var dyManageHashtags: (([String]) -> Void)? {
        get { self[DyManageHashtagsKey.self] }
        set { self[DyManageHashtagsKey.self] = newValue }
    }
    var dyHashtagFilterPresented: Bool {
        get { self[DyHashtagFilterPresentedKey.self] }
        set { self[DyHashtagFilterPresentedKey.self] = newValue }
    }
    var dySearchHashtag: ((String) -> Void)? {
        get { self[DySearchHashtagKey.self] }
        set { self[DySearchHashtagKey.self] = newValue }
    }
}
