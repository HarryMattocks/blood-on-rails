import SwiftUI

struct Place: Equatable {
    var axis: Axis
    var fills: Bool
}

struct NodeView: View {
    let node: Node
    let path: [Int]
    let place: Place
    @Environment(Store.self) private var store

    var body: some View {
        switch node.t {
        case "col", "row", "scroll": Box(node: node, path: path, place: place)
        case "text": TextNode(node: node)
        case "button": ButtonNode(node: node) { store.fire(path, node) }
        case "input": InputNode(node: node, path: path)
        case "toggle": ToggleNode(node: node, path: path)
        case "slider": SliderNode(node: node, path: path)
        case "picker": PickerNode(node: node, path: path)
        case "progress": ProgressNode(node: node)
        case "image": ImageNode(node: node)
        case "spacer": Spacer(minLength: 0)
        case "divider": Divider()
        case "tabs": TabsNode(node: node, path: path)
        default: Kids(node: node, path: path, place: place)
        }
    }
}

struct Kids: View {
    let node: Node
    let path: [Int]
    let place: Place

    var body: some View {
        ForEach(node.kids.indices, id: \.self) { i in
            NodeView(node: node.kids[i], path: path + [i], place: place)
        }
    }
}

struct Box: View {
    let node: Node
    let path: [Int]
    let place: Place

    private var grows: Bool { node.bool("grow") }
    private var width: CGFloat? { node.length("width") }
    private var height: CGFloat? { node.length("height") }
    private var radius: CGFloat { node.length("radius") ?? 0 }
    private var gap: CGFloat? { node.length("gap") }
    private var align: String? { node.string("align") }

    private var wide: Bool {
        width == nil && (place.axis == .vertical ? place.fills : grows)
    }

    private var tall: Bool { height == nil && grows && place.axis == .vertical }

    private var horizontal: HorizontalAlignment {
        align == "center" ? .center : align == "end" ? .trailing : .leading
    }

    private var vertical: VerticalAlignment {
        align == "start" ? .top : align == "end" ? .bottom : .center
    }

    private var anchor: Alignment {
        node.t == "row" ? Alignment(horizontal: .leading, vertical: vertical)
            : Alignment(horizontal: horizontal, vertical: .top)
    }

    private var inner: Place {
        node.t == "row" ? Place(axis: .horizontal, fills: false)
            : Place(axis: .vertical, fills: align == nil && (node.t == "scroll" || wide || width != nil))
    }

    private var kids: Kids { Kids(node: node, path: path, place: inner) }

    var body: some View {
        stack
            .frame(width: width, height: height, alignment: anchor)
            .frame(maxWidth: wide ? .infinity : nil, maxHeight: tall ? .infinity : nil, alignment: anchor)
            .modifier(Backdrop(color: Color(hex: node.string("bg")), radius: radius, clips: node.t == "scroll"))
    }

    @ViewBuilder private var stack: some View {
        let pad = node.length("pad") ?? 0
        if node.t == "scroll" {
            ScrollView {
                LazyVStack(alignment: horizontal, spacing: gap) { kids }.padding(pad)
            }
        } else if node.t == "col" {
            VStack(alignment: horizontal, spacing: gap) { kids }
                .padding(pad)
                .frame(maxWidth: width == nil ? nil : .infinity, alignment: anchor)
        } else if node.bool("wrap") {
            Flow(gap: gap ?? 8, align: vertical) { kids }.padding(pad)
        } else {
            HStack(alignment: vertical, spacing: gap) { kids }
                .fixedSize(horizontal: false, vertical: node.kids.contains { $0.t == "divider" })
                .padding(pad)
        }
    }
}

// Text and controls on a coloured box follow that colour's brightness, not the system theme.
struct Backdrop: ViewModifier {
    let color: Color?
    let radius: CGFloat
    let clips: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.self) private var environment

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .environment(\.colorScheme, contentScheme)
            .background(color ?? .clear, in: shape)
            .clipShape(shape.inset(by: clips && radius > 0 ? 0 : -10_000))
    }

    private var contentScheme: ColorScheme {
        guard let c = color?.resolve(in: environment) else { return scheme }
        let light = 0.2126 * c.linearRed + 0.7152 * c.linearGreen + 0.0722 * c.linearBlue
        return light > 0.18 ? .light : .dark
    }
}

struct Flow: Layout {
    let gap: CGFloat
    let align: VerticalAlignment

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(proposal.width ?? .infinity, subviews)
        return CGSize(width: lines.map(\.width).max() ?? 0,
                      height: lines.map(\.height).reduce(0, +) + gap * CGFloat(max(0, lines.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(bounds.width, subviews) {
            var x = bounds.minX
            for (i, size) in line.items {
                let slack = line.height - size.height
                let dy = align == .top ? 0 : align == .bottom ? slack : slack / 2
                subviews[i].place(at: CGPoint(x: x, y: y + dy), proposal: ProposedViewSize(size))
                x += size.width + gap
            }
            y += line.height + gap
        }
    }

    private struct Line {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(_ width: CGFloat, _ subviews: Subviews) -> [Line] {
        var lines = [Line()]
        for i in subviews.indices {
            var size = subviews[i].sizeThatFits(.unspecified)
            if size.width > width { size = subviews[i].sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if let last = lines.last, !last.items.isEmpty, last.width + gap + size.width > width + 0.5 { lines.append(Line()) }
            let n = lines.count - 1
            lines[n].width += size.width + (lines[n].items.isEmpty ? 0 : gap)
            lines[n].height = max(lines[n].height, size.height)
            lines[n].items.append((i, size))
        }
        return lines
    }
}

extension Color {
    init?(hex: String?) {
        guard let hex, hex.count == 7, hex.first == "#", let n = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(.sRGB, red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }
}
