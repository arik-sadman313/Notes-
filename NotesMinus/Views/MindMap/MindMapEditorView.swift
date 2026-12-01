import SwiftUI

struct MindMapEditorView: View {
    let noteID: UUID
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var rootNode: MindMapNode = MindMapNode.starter(title: "Main Topic")
    @State private var selectedNodeID: UUID?
    @State private var scale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero

    @State private var editingNodeID: UUID?
    @State private var editTopicText: String = ""

    private let branchColors = ["#007AFF", "#34C759", "#FF9500", "#AF52DE", "#FF2D55", "#1C1C1E"]

    private var note: NoteMetadata? {
        store.metadata(for: noteID)
    }

    var body: some View {
        let layout = computeLayout(root: rootNode)

        ZStack(alignment: .bottom) {
            Color(.secondarySystemBackground)
                .ignoresSafeArea()

            GeometryReader { geo in
                ZStack {
                    Canvas { context, size in
                        let origin = CGPoint(
                            x: size.width * 0.25 + panOffset.width,
                            y: size.height * 0.5 + panOffset.height
                        )
                        for edge in layout.edges {
                            let p1 = CGPoint(x: origin.x + edge.from.x * scale, y: origin.y + edge.from.y * scale)
                            let p2 = CGPoint(x: origin.x + edge.to.x * scale, y: origin.y + edge.to.y * scale)
                            let midX = (p1.x + p2.x) * 0.5
                            var path = Path()
                            path.move(to: p1)
                            path.addCurve(
                                to: p2,
                                control1: CGPoint(x: midX, y: p1.y),
                                control2: CGPoint(x: midX, y: p2.y)
                            )
                            context.stroke(
                                path,
                                with: .color(Color(UIColor(hex: edge.colorHex)).opacity(0.8)),
                                lineWidth: max(1.5, 2.5 * scale)
                            )
                        }
                    }

                    ForEach(layout.items) { item in
                        let origin = CGPoint(
                            x: geo.size.width * 0.25 + panOffset.width,
                            y: geo.size.height * 0.5 + panOffset.height
                        )
                        MindMapNodeChip(
                            item: item,
                            isSelected: selectedNodeID == item.node.id,
                            scale: scale,
                            onTap: {
                                if selectedNodeID == item.node.id {
                                    editingNodeID = item.node.id
                                    editTopicText = item.node.topic
                                } else {
                                    selectedNodeID = item.node.id
                                }
                            },
                            onToggleCollapse: {
                                toggleCollapse(nodeID: item.node.id)
                            }
                        )
                        .position(
                            x: origin.x + item.position.x * scale,
                            y: origin.y + item.position.y * scale
                        )
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            panOffset = CGSize(
                                width: lastPanOffset.width + value.translation.width,
                                height: lastPanOffset.height + value.translation.height
                            )
                        }
                        .onEnded { _ in
                            lastPanOffset = panOffset
                        }
                )
                .gesture(
                    MagnificationGesture()
                        .onChanged { val in
                            scale = min(2.2, max(0.4, val))
                        }
                )
            }

            // Bottom Mind Map Toolbar
            HStack(spacing: 14) {
                Button {
                    addChild(to: selectedNodeID ?? rootNode.id)
                } label: {
                    Label("Child", systemImage: "plus.circle.fill")
                }

                Button {
                    addSibling(to: selectedNodeID ?? rootNode.id)
                } label: {
                    Label("Sibling", systemImage: "arrow.branch")
                }
                .disabled((selectedNodeID ?? rootNode.id) == rootNode.id)

                Button {
                    if let id = selectedNodeID, let node = findNode(id: id, in: rootNode) {
                        editingNodeID = id
                        editTopicText = node.topic
                    }
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                .disabled(selectedNodeID == nil)

                Menu {
                    ForEach(branchColors, id: \.self) { hex in
                        Button {
                            if let id = selectedNodeID {
                                setColor(hex, for: id)
                            }
                        } label: {
                            Label(hex, systemImage: "circle.fill")
                        }
                    }
                } label: {
                    Label("Color", systemImage: "paintpalette")
                }
                .disabled(selectedNodeID == nil)

                Button(role: .destructive) {
                    if let id = selectedNodeID, id != rootNode.id {
                        deleteNode(id: id)
                        selectedNodeID = rootNode.id
                    }
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .disabled(selectedNodeID == nil || selectedNodeID == rootNode.id)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThickMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
            .padding(.bottom, 16)
        }
        .navigationBarBackButtonHidden(true)
        .navigationTitle(note?.title ?? "Mind Map")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Label("Library", systemImage: "chevron.left")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    withAnimation {
                        panOffset = .zero
                        lastPanOffset = .zero
                        scale = 1.0
                    }
                } label: {
                    Label("Center", systemImage: "scope")
                }
            }
        }
        .onAppear {
            rootNode = store.loadMindMap(for: noteID)
            selectedNodeID = rootNode.id
        }
        .alert("Edit Node", isPresented: Binding(
            get: { editingNodeID != nil },
            set: { if !$0 { editingNodeID = nil } }
        )) {
            TextField("Topic", text: $editTopicText)
            Button("Cancel", role: .cancel) { editingNodeID = nil }
            Button("Save") {
                if let id = editingNodeID {
                    updateTopic(editTopicText, for: id)
                }
                editingNodeID = nil
            }
        }
    }

    // MARK: - Tree Layout

    private struct PositionedNode: Identifiable {
        var id: UUID { node.id }
        let node: MindMapNode
        let position: CGPoint
        let isRoot: Bool
    }

    private struct Edge {
        let from: CGPoint
        let to: CGPoint
        let colorHex: String
    }

    private func computeLayout(root: MindMapNode) -> (items: [PositionedNode], edges: [Edge]) {
        var items: [PositionedNode] = []
        var edges: [Edge] = []
        let levelSpacing: CGFloat = 210
        let leafSpacing: CGFloat = 68

        func leafCount(_ node: MindMapNode) -> Int {
            if node.isCollapsed || node.children.isEmpty { return 1 }
            return node.children.reduce(0) { $0 + leafCount($1) }
        }

        func place(_ node: MindMapNode, depth: Int, yStart: CGFloat, parentPoint: CGPoint?) {
            let leaves = leafCount(node)
            let span = CGFloat(leaves) * leafSpacing
            let yCenter = yStart + span * 0.5 - leafSpacing * 0.5
            let pos = CGPoint(x: CGFloat(depth) * levelSpacing, y: yCenter)
            items.append(PositionedNode(node: node, position: pos, isRoot: depth == 0))
            if let parentPoint {
                edges.append(Edge(from: parentPoint, to: pos, colorHex: node.colorHex))
            }
            if !node.isCollapsed {
                var childY = yStart
                for child in node.children {
                    let childSpan = CGFloat(leafCount(child)) * leafSpacing
                    place(child, depth: depth + 1, yStart: childY, parentPoint: pos)
                    childY += childSpan
                }
            }
        }

        let totalHeight = CGFloat(leafCount(root)) * leafSpacing
        place(root, depth: 0, yStart: -totalHeight * 0.5 + leafSpacing * 0.5, parentPoint: nil)
        return (items, edges)
    }

    // MARK: - Tree Mutations

    private func findNode(id: UUID, in node: MindMapNode) -> MindMapNode? {
        if node.id == id { return node }
        for child in node.children {
            if let found = findNode(id: id, in: child) { return found }
        }
        return nil
    }

    private func mutateNode(id: UUID, in node: inout MindMapNode, transform: (inout MindMapNode) -> Void) -> Bool {
        if node.id == id {
            transform(&node)
            return true
        }
        for i in node.children.indices {
            if mutateNode(id: id, in: &node.children[i], transform: transform) {
                return true
            }
        }
        return false
    }

    private func addChild(to parentID: UUID) {
        let newChild = MindMapNode(topic: "New Idea", colorHex: branchColors.randomElement() ?? "#007AFF")
        _ = mutateNode(id: parentID, in: &rootNode) { parent in
            parent.isCollapsed = false
            parent.children.append(newChild)
        }
        selectedNodeID = newChild.id
        store.saveMindMap(rootNode, for: noteID)
    }

    private func addSibling(to targetID: UUID) {
        guard targetID != rootNode.id else { return }
        let newNode = MindMapNode(topic: "Sibling Idea", colorHex: branchColors.randomElement() ?? "#007AFF")
        func insertSibling(in parent: inout MindMapNode) -> Bool {
            if let idx = parent.children.firstIndex(where: { $0.id == targetID }) {
                parent.children.insert(newNode, at: idx + 1)
                return true
            }
            for i in parent.children.indices {
                if insertSibling(in: &parent.children[i]) { return true }
            }
            return false
        }
        _ = insertSibling(in: &rootNode)
        selectedNodeID = newNode.id
        store.saveMindMap(rootNode, for: noteID)
    }

    private func updateTopic(_ topic: String, for id: UUID) {
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = mutateNode(id: id, in: &rootNode) { $0.topic = trimmed }
        store.saveMindMap(rootNode, for: noteID)
    }

    private func setColor(_ hex: String, for id: UUID) {
        _ = mutateNode(id: id, in: &rootNode) { $0.colorHex = hex }
        store.saveMindMap(rootNode, for: noteID)
    }

    private func toggleCollapse(nodeID: UUID) {
        _ = mutateNode(id: nodeID, in: &rootNode) { $0.isCollapsed.toggle() }
        store.saveMindMap(rootNode, for: noteID)
    }

    private func deleteNode(id: UUID) {
        func remove(in parent: inout MindMapNode) {
            parent.children.removeAll { $0.id == id }
            for i in parent.children.indices {
                remove(in: &parent.children[i])
            }
        }
        remove(in: &rootNode)
        store.saveMindMap(rootNode, for: noteID)
    }

    private struct MindMapNodeChip: View {
        let item: PositionedNode
        let isSelected: Bool
        let scale: CGFloat
        let onTap: () -> Void
        let onToggleCollapse: () -> Void

        var body: some View {
            HStack(spacing: 6) {
                Text(item.node.topic)
                    .font(.system(size: (item.isRoot ? 16 : 14) * max(0.75, min(1.3, scale)), weight: item.isRoot ? .bold : .medium))
                    .foregroundStyle(item.isRoot ? .white : .primary)
                    .lineLimit(2)

                if !item.node.children.isEmpty {
                    Button(action: onToggleCollapse) {
                        Image(systemName: item.node.isCollapsed ? "plus.circle.fill" : "minus.circle")
                            .font(.caption)
                            .foregroundStyle(item.isRoot ? .white.opacity(0.9) : Color(UIColor(hex: item.node.colorHex)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(item.isRoot ? Color(UIColor(hex: item.node.colorHex)) : Color(.systemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected ? Color.accentColor : Color(UIColor(hex: item.node.colorHex)),
                        lineWidth: isSelected ? 2.5 : 1.5
                    )
            )
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
            .onTapGesture(perform: onTap)
        }
    }
}
