import SwiftUI

struct TextNode: View {
    let node: Node

    var body: some View {
        let size = node.string("size")
        let heading = size == "title" || size == "heading"
        Text(verbatim: node.string("s") ?? "")
            .font(size == "title" ? .title : size == "heading" ? .title3 : size == "caption" ? .caption : .body)
            .fontWeight(node.bool("bold") ? .bold : heading ? .semibold : nil)
            .strikethrough(node.bool("strike"))
            .foregroundStyle(style)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(heading ? .isHeader : [])
    }

    private var style: AnyShapeStyle {
        if let color = Color(hex: node.string("color")) { return AnyShapeStyle(color) }
        return node.bool("muted") ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
    }
}

struct ButtonNode: View {
    let node: Node
    let action: () -> Void

    var body: some View {
        styled.disabled(node.bool("disabled"))
    }

    @ViewBuilder private var styled: some View {
        switch node.string("role") {
        case "primary": Button(node.label, action: action).buttonStyle(.borderedProminent)
        case "danger": Button(node.label, role: .destructive, action: action).buttonStyle(.bordered).tint(.red)
        case "plain": Button(node.label, action: action).buttonStyle(.borderless)
        default: Button(node.label, action: action).buttonStyle(.bordered)
        }
    }
}

struct InputNode: View {
    let node: Node
    let path: [Int]
    @Environment(Store.self) private var store
    @State private var text = ""

    private var value: String { node.string("value") ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !node.label.isEmpty { Caption(text: node.label) }
            field
                .accessibilityLabel(node.label.isEmpty ? node.string("placeholder") ?? "" : node.label)
                .onSubmit { store.fire(path, node, "submit", text) }
                #if os(iOS) || os(macOS) || os(visionOS)
                .textFieldStyle(.roundedBorder)
                #endif
        }
        .onChange(of: value, initial: true) { _, new in if text != new { text = new } }
        .onChange(of: store.revision) { _, _ in
            let now = store.tree?.at(path)?.string("value") ?? value
            if node.target("on") != nil, text != now { text = now }
        }
    }

    private var edit: Binding<String> {
        Binding(get: { text }, set: { new in
            guard new != text else { return }
            text = new
            store.fire(path, node, "on", new)
        })
    }

    @ViewBuilder private var field: some View {
        let hint = node.string("placeholder") ?? ""
        if node.bool("secure") {
            SecureField(hint, text: edit)
        } else {
            TextField(hint, text: edit)
        }
    }
}

struct ToggleNode: View {
    let node: Node
    let path: [Int]
    @Environment(Store.self) private var store

    var body: some View {
        let _ = store.revision
        let toggle = Toggle(node.label, isOn: Binding(
            get: { node.bool("value") },
            set: { store.fire(path, node, "on", $0 ? "true" : "false") }))
        if node.label.isEmpty { toggle.labelsHidden() } else { toggle }
    }
}

struct SliderNode: View {
    let node: Node
    let path: [Int]
    @Environment(Store.self) private var store

    private var low: Double { node.number("min") ?? 0 }
    private var high: Double { node.number("max").flatMap { $0 > low ? $0 : nil } ?? low + 1 }
    private var value: Double { min(max(node.number("value") ?? low, low), high) }
    private var step: Double? { node.number("step").flatMap { $0 > 0 && $0 <= high - low ? $0 : nil } }
    private var notch: Double { step ?? (high - low) / 20 }

    var body: some View {
        let _ = store.revision
        VStack(alignment: .leading, spacing: 4) {
            if !node.label.isEmpty { Caption(text: node.label) }
            control
        }
    }

    private func set(_ new: Double) {
        let new = min(max(new, low), high)
        if abs(new - value) > 1e-9 { store.fire(path, node, "on", Self.decimal(new)) }
    }

    static func decimal(_ n: Double) -> String {
        var s = String(format: "%.9f", n)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s == "-0" ? "0" : s
    }

    private var binding: Binding<Double> { Binding(get: { value }, set: { set($0) }) }

    @ViewBuilder private var control: some View {
        #if os(tvOS)
        HStack(spacing: 24) {
            Button("Less", systemImage: "minus") { set(value - notch) }
            ProgressView(value: value - low, total: high - low)
            Button("More", systemImage: "plus") { set(value + notch) }
        }
        .labelStyle(.iconOnly)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(node.label)
        .accessibilityValue(Self.decimal(value))
        #elseif os(watchOS)
        Slider(value: binding, in: low...high, step: notch) { Text(node.label) }
            .focusable()
            .digitalCrownRotation(binding, from: low, through: high, by: notch, sensitivity: .medium)
        #else
        if let step {
            Slider(value: binding, in: low...high, step: step) { Text(node.label) }.labelsHidden()
        } else {
            Slider(value: binding, in: low...high) { Text(node.label) }.labelsHidden()
        }
        #endif
    }
}

struct PickerNode: View {
    let node: Node
    let path: [Int]
    @Environment(Store.self) private var store

    var body: some View {
        let _ = store.revision
        let options = node.options
        let picker = Picker(node.label, selection: Binding(
            get: { node.string("value") ?? "" },
            set: { if $0 != node.string("value") { store.fire(path, node, "on", $0) } })) {
                ForEach(options.indices, id: \.self) { Text(verbatim: options[$0]).tag(options[$0]) }
            }
        #if os(iOS) || os(visionOS)
        if node.label.isEmpty {
            picker.pickerStyle(.menu).labelsHidden()
        } else {
            HStack {
                Text(verbatim: node.label).accessibilityHidden(true)
                Spacer()
                picker.pickerStyle(.menu).labelsHidden()
            }
        }
        #elseif os(watchOS)
        picker.pickerStyle(.navigationLink)
        #else
        if node.label.isEmpty { picker.pickerStyle(.menu).labelsHidden() } else { picker.pickerStyle(.menu) }
        #endif
    }
}

struct ProgressNode: View {
    let node: Node

    var body: some View {
        if let value = node.number("value") {
            if node.label.isEmpty { ProgressView(value: min(max(value, 0), 1)) }
            else { ProgressView(node.label, value: min(max(value, 0), 1)) }
        } else if node.label.isEmpty {
            ProgressView()
        } else {
            ProgressView(node.label)
        }
    }
}

struct TabsNode: View {
    let node: Node
    let path: [Int]
    @Environment(Store.self) private var store

    var body: some View {
        let _ = store.revision
        let chosen = node.string("value") ?? node.kids.first?.label ?? ""
        TabView(selection: Binding(
            get: { chosen },
            set: { if $0 != chosen { store.fire(path, node, "on", $0) } })) {
                ForEach(node.kids.indices, id: \.self) { i in
                    let tab = node.kids[i]
                    VStack(alignment: .leading) {
                        Kids(node: tab, path: path + [i], place: Place(axis: .vertical, fills: true))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .tabItem { Text(verbatim: tab.label) }
                    #if os(watchOS)
                    .navigationTitle(tab.label)
                    #endif
                    .tag(tab.label)
                }
            }
    }
}

struct Caption: View {
    let text: String

    var body: some View {
        Text(verbatim: text).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
    }
}
