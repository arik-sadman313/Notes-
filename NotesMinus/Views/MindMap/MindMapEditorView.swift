import SwiftUI

struct MindMapEditorView: View {
    let noteID: UUID

    @EnvironmentObject private var store: LibraryStore

    @State private var root = MindMapNode.starter(title: "Main Topic")
    @State private var selectedNodeID: UUID?
    @State private var canvasScale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var editingText = ""
    @State private var showingRenameAlert = false
    @State private var exportedPDFURL: URL?
    @State private var showingShareSheet = false

    private let colorChoices: [(name: String, hex: String)] = [
        ("Blue", "#007AFF"),
        ("Green", "#34C759"),
        ("Orange", "#FF9500"),
        ("Purple", "#AF52DE"),
        ("Pink", "#FF2D55"),
        ("Black", "#1C1C1E")
    ]

    private var note: NoteMetadata? {
        store.metadata(for: noteID)
    }

    var body: some View {
        let layout = computeLayout(root: root)

        VStack(spacing: 0) {
            // Selected Node Inspector Bar
            HStack(spacing: 12) {
                Button {
                    if let targetID = selectedNodeID ?? root.id as UUID? {
                        addChild(to: targetID)
                    }
                } label: {
                    Label("Add Branch", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    if let targetID = selectedNodeID, targetID != root.id {
                        addSibling(to: targetID)
                    }
                } label: {
                    Label("Sibling", systemImage: "arrow.turn.down.right")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(selectedNodeID == nil || selectedNodeID == root.id)

                Button {
                    if let id = selectedNodeID ?? root.id as UUID?,
                       let node = findNode(id: id, in: root) {
                        editingText = node.topic
                        showingRenameAlert = true
                    }
                } label: {
                    Label("Edit Text", systemImage: "pencil")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Menu {
                    ForEach(colorChoices, id: \.hex) { choice in
                        Button {
                            if let id = selectedNodeID ?? root.id as UUID? {
                                setColor(choice.hex, for: id)
                            }
                        } label: {
                            Label {
                                Text(choice.name)
                            } icon: {
                                Image(systemName: "circle.fill")
                                    .foregroundStyle(Color(UIColor(hex: choice.hex)))
                            }
                        }
                    }
                } label: {
                    Label("Color", systemImage: "paintpalette")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if let id = selectedNodeID, id != root.id {
                    Button(role: .destructive) {
                        deleteNode(id: id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Spacer()

                HStack(spacing: 6) {
                    Button {
                        withAnimation {
                            canvasScale = max(0.45, canvasScale - 0.15)
                            lastScale = canvasScale
                        }
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }

                    Button {
                        withAnimation {
                            canvasScale = 1.0
                            lastScale = 1.0
                        }
                    } label: {
                        Text("\(Int(round(canvasScale * 100)))%")
                            .font(.caption.monospacedDigit())
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation {
                            canvasScale = min(2.5, canvasScale + 0.15)
                            lastScale = canvasScale
                        }
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                }
                .padding(.horizontal, 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)

            Divider()

            ScrollView([.horizontal, .vertical]) {
                let width = max(920, (layout.items.map { $0.position.x }.max() ?? 600) + 260)
                let height = max(680, (layout.items.map { $0.position.y }.max() ?? 500) + 180)

                ZStack(alignment: .topLeading) {
                    Color(.systemGroupedBackground)
                        .frame(width: width, height: height)

                    Canvas { ctx, _ in
                        for edge in layout.edges {
                            var path = Path()
                            let midX = (edge.from.x + edge.to.x) * 0.5
                            path.move(to: edge.from)
                            path.addCurve(
                                to: edge.to,
                                control1: CGPoint(x: midX, y: edge.from.y),
                                control2: CGPoint(x: midX, y: edge.to.y)
                            )
                            ctx.stroke(
                                path,
                                with: .color(Color(UIColor(hex: edge.colorHex)).opacity(0.6)),
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                            )
                        }
                    }
                    .frame(width: width, height: height)

                    ForEach(layout.items) { item in
                        MindMapNodeChip(
                            node: item.node,
                            isRoot: item.depth == 0,
                            isSelected: selectedNodeID == item.node.id,
                            onSelect: { selectedNodeID = item.node.id },
                            onEdit: {
                                selectedNodeID = item.node.id
                                editingText = item.node.topic
                                showingRenameAlert = true
                            },
                            onToggleCollapse: {
                                toggleCollapse(nodeID: item.node.id)
                            }
                        )
                        .position(item.position)
                    }
                }
                .scaleEffect(canvasScale, anchor: .topLeading)
                .frame(width: width * canvasScale, height: height * canvasScale)
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            canvasScale = min(2.5, max(0.45, lastScale * value))
                        }
                        .onEnded { _ in
                            lastScale = canvasScale
                        }
                )
            }
        }
        .navigationTitle(note?.title ?? "Mind Map")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if let url = PDFExporter.exportMindMapPDF(
                        title: note?.title ?? "Mind Map",
                        root: root
                    ) {
                        exportedPDFURL = url
                        showingShareSheet = true
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .help("Export Mind Map PDF")
            }
        }
        .onAppear {
            root = store.loadMindMap(for: noteID)
            selectedNodeID = root.id
        }
        .sheet(isPresented: $showingShareSheet) {
            if let exportedPDFURL {
                ActivityShareSheet(items: [exportedPDFURL])
            }
        }
        .alert("Edit Node", isPresented: $showingRenameAlert) {
            TextField("Topic", text: $editingText)
            Button("Save") {
                if let targetID = selectedNodeID ?? root.id as UUID? {
                    updateTopic(editingText, for: targetID)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: - Tree Layout

    private struct PositionedNode: Identifiable {
        var id: UUID { node.id }
        let node: MindMapNode
        let depth: Int
        let position: CGPoint
    }

    private struct Edge {
        let from: CGPoint
        let to: CGPoint
        let colorHex: String
    }

    private func computeLayout(root: MindMapNode) -> (items: [PositionedNode], edges: [Edge]) {
        var items: [PositionedNode] = []
        var edges: [Edge] = []
        let rowHeight: CGFloat = 78
        let colSpacing: CGFloat = 230

        func leafCount(_ node: MindMapNode) -> Int {
            if node.isCollapsed || node.children.isEmpty { return 1 }
            return node.children.reduce(0) { $0 + leafCount($1) }
        }

        func place(_ node: MindMapNode, depth: Int, yStart: CGFloat, parentPoint: CGPoint?) {
            let count = CGFloat(leafCount(node))
            let myY = yStart + (count * rowHeight) * 0.5
            let myX: CGFloat = 140 + CGFloat(depth) * colSpacing
            let pos = CGPoint(x: myX, y: myY)

            items.append(PositionedNode(node: node, depth: depth, position: pos))
            if let parentPoint {
                edges.append(Edge(from: parentPoint, to: pos, colorHex: node.colorHex))
            }

            if !node.isCollapsed {
                var childY = yStart
                for child in node.children {
                    let cCount = CGFloat(leafCount(child))
                    place(child, depth: depth + 1, yStart: childY, parentPoint: pos)
                    childY += cCount * rowHeight
                }
            }
        }

        place(root, depth: 0, yStart: 80, parentPoint: nil)
        return (items, edges)
    }

    // MARK: - Tree Mutations

    private func findNode(id: UUID, in node: MindMapNode) -> MindMapNode? {
        if node.id == id { return node }
        for child in node.children {
            if let match = findNode(id: id, in: child) { return match }
        }
        return nil
    }

    @discardableResult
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
        let newNode = MindMapNode(topic: "New Idea", colorHex: "#007AFF")
        mutateNode(id: parentID, in: &root) { parent in
            parent.isCollapsed = false
            parent.children.append(newNode)
        }
        selectedNodeID = newNode.id
        store.saveMindMap(root, for: noteID)
    }

    private func addSibling(to targetID: UUID) {
        let newNode = MindMapNode(topic: "Sibling Idea", colorHex: "#34C759")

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

        if insertSibling(in: &root) {
            selectedNodeID = newNode.id
            store.saveMindMap(root, for: noteID)
        }
    }

    private func updateTopic(_ topic: String, for id: UUID) {
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutateNode(id: id, in: &root) { $0.topic = trimmed }
        store.saveMindMap(root, for: noteID)
    }

    private func setColor(_ hex: String, for id: UUID) {
        mutateNode(id: id, in: &root) { $0.colorHex = hex }
        store.saveMindMap(root, for: noteID)
    }

    private func toggleCollapse(nodeID: UUID) {
        mutateNode(id: nodeID, in: &root) { $0.isCollapsed.toggle() }
        store.saveMindMap(root, for: noteID)
    }

    private func deleteNode(id: UUID) {
        func remove(in parent: inout MindMapNode) {
            parent.children.removeAll { $0.id == id }
            for i in parent.children.indices {
                remove(in: &parent.children[i])
            }
        }
        remove(in: &root)
        selectedNodeID = root.id
        store.saveMindMap(root, for: noteID)
    }

    // MARK: - Chip UI

    private struct MindMapNodeChip: View {
        let node: MindMapNode
        let isRoot: Bool
        let isSelected: Bool
        let onSelect: () -> Void
        let onEdit: () -> Void
        let onToggleCollapse: () -> Void

        var body: some View {
            HStack(spacing: 8) {
                Text(node.topic)
                    .font(isRoot ? .headline : .subheadline.weight(.medium))
                    .foregroundStyle(isRoot ? Color.white : Color.primary)
                    .lineLimit(2)

                if !node.children.isEmpty {
                    Button(action: onToggleCollapse) {
                        Image(systemName: node.isCollapsed ? "chevron.right.circle.fill" : "chevron.down.circle")
                            .font(.caption)
                            .foregroundStyle(isRoot ? Color.white.opacity(0.85) : Color(UIColor(hex: node.colorHex)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, isRoot ? 18 : 14)
            .padding(.vertical, isRoot ? 12 : 9)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isRoot ? Color(UIColor(hex: node.colorHex)) : Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isSelected ? Color.accentColor : Color(UIColor(hex: node.colorHex)).opacity(0.7),
                        lineWidth: isSelected ? 2.5 : 1.5
                    )
            )
            .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
            .onTapGesture(count: 2, perform: onEdit)
            .onTapGesture(perform: onSelect)
        }
    }
}
