import SwiftUI
#if os(macOS)
import AppKit
typealias NativeImage = NSImage
#else
import UIKit
typealias NativeImage = UIImage
#endif

struct ImageNode: View {
    let node: Node

    private var src: String { node.string("src") ?? "" }

    var body: some View {
        content
            .accessibilityLabel(node.label)
            .accessibilityHidden(node.label.isEmpty)
    }

    @ViewBuilder private var content: some View {
        if let url = URL(string: src), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    sized(image)
                } else if phase.error != nil {
                    missing
                } else {
                    Color.clear.frame(width: node.length("width") ?? 0, height: node.length("height") ?? 0)
                }
            }
        } else if let image = Assets.image(src) {
            sized(Image(native: image))
        } else {
            missing
        }
    }

    private var missing: some View {
        Text(verbatim: node.label).frame(width: node.length("width"), height: node.length("height"))
    }

    @ViewBuilder private func sized(_ image: Image) -> some View {
        let w = node.length("width"), h = node.length("height")
        let fitted = image.resizable().aspectRatio(contentMode: .fit)
        if w == nil && h == nil {
            ViewThatFits(in: .horizontal) {
                image
                fitted
            }
        } else {
            fitted.frame(width: w, height: h)
        }
    }
}

@MainActor
enum Assets {
    private static let cache = NSCache<NSString, NativeImage>()

    static func image(_ src: String) -> NativeImage? {
        let name = src.hasPrefix("assets/") ? String(src.dropFirst(7)) : src
        guard !name.isEmpty, !name.split(separator: "/").contains("..") else { return nil }
        if let hit = cache.object(forKey: name as NSString) { return hit }
        guard let file = Bundle.main.resourceURL?.appending(path: "assets/" + name),
              let image = NativeImage(contentsOfFile: file.path(percentEncoded: false)) else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }
}

extension Image {
    init(native: NativeImage) {
        #if os(macOS)
        self.init(nsImage: native)
        #else
        self.init(uiImage: native)
        #endif
    }
}
