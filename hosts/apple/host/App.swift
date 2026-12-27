import SwiftUI

@main
struct HostApp: App {
    @State private var store = Store()

    #if os(iOS)
    // The protocol has no tab icons, so centre the titles in the space iPhone keeps for them.
    init() {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let look = UITabBarAppearance()
        for state in [look.stackedLayoutAppearance.normal, look.stackedLayoutAppearance.selected] {
            state.titlePositionAdjustment = UIOffset(horizontal: 0, vertical: -10)
            state.titleTextAttributes = [.font: UIFont.systemFont(ofSize: 14, weight: .medium)]
        }
        UITabBar.appearance().standardAppearance = look
    }
    #endif

    var body: some Scene {
        #if os(macOS)
        Window(store.title, id: "main") {
            RootView(store: store).frame(minWidth: 320, minHeight: 240)
        }
        .defaultSize(width: 480, height: 640)
        #else
        WindowGroup { RootView(store: store) }
        #endif
    }
}

struct RootView: View {
    let store: Store

    var body: some View {
        content
            .environment(store)
            #if DEBUG
            .task { await Hook.run(store) }
            #endif
    }

    @ViewBuilder private var content: some View {
        #if os(watchOS)
        NavigationStack { tree.navigationTitle(store.title) }
        #elseif os(iOS) || os(visionOS)
        tree.onChange(of: store.title, initial: true) { _, title in
            UIApplication.shared.connectedScenes.first?.title = title
        }
        #else
        tree
        #endif
    }

    @ViewBuilder private var tree: some View {
        if let node = store.tree {
            NodeView(node: node, path: [], place: Place(axis: .vertical, fills: true))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Color.clear
        }
    }
}
