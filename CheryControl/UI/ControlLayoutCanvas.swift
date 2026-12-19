import SwiftUI

/// Editing-only canvas: no AppModel dependency and no vehicle-command actions.
struct ControlLayoutCanvas: View {
    @Environment(\.appAccent) private var themeAccent
    @Binding var controls: [ConfiguredControl]
    var autoFill = true
    var minimumRows = 0
    var appearance = ControlAreaAppearance()
    let onCommit: () -> Void
    @Namespace private var canvasSpace
    @State private var dragging: UUID?
    @State private var translation: CGSize = .zero
    @State private var hovered: UUID?
    @State private var insertAfter = false
    @State private var placementError: String?
    @State private var freePlacementValid = true
    @State private var preview: [ConfiguredControl]?
    private var gap: CGFloat { appearance.spacing }
    private var unit: CGFloat { appearance.rowHeight }
    var body: some View {
        GeometryReader { geometry in
            let cell = max(1, (geometry.size.width - 11 * gap) / 12)
            let positions = plan
            let frames = positions.map { p in
                CGRect(x: CGFloat(p.column) * (cell + gap), y: CGFloat(p.row) * (unit + gap),
                       width: CGFloat(p.width) * (cell + gap) - gap, height: CGFloat(p.height) * (unit + gap) - gap)
            }
            AdaptiveControlTileLayout(rowHeight: unit, spacing: gap, autoFill: autoFill, minimumRows: autoFill ? 0 : canvasRows) {
                ForEach(controls) { item in
                    let index = controls.firstIndex(where: { $0.id == item.id })!
                    ResizeControlTile(item: item, cellWidth: cell, rowHeight: unit, gap: gap, appearance: appearance,
                                      growLeft: positions[index].column + item.layoutSize().width == 12,
                                      dragSpace: canvasSpace,
                                      moving: { point, offset in
                        dragging = item.id; translation = offset
                        if !autoFill {
                            hovered = nil
                            let moved = movedControls(index: index, offset: offset, columnStep: cell + gap)
                            let proposed = moved[index].position!
                            preview = ControlFreeLayout.yielding(pinnedControls(), source: item.id, position: proposed)
                            freePlacementValid = preview != nil
                        } else if let target = ControlReorderPolicy.target(at: point, frames: frames, sourceIndex: index, bounds: CGRect(origin: .zero, size: geometry.size)) {
                            hovered = controls[target.index].id; insertAfter = target.after
                        } else { hovered = nil }
                    }, moved: { point, finalOffset in
                        if !autoFill {
                            if finalOffset.width.isFinite && finalOffset.height.isFinite {
                                let candidate = movedControls(index: index, offset: finalOffset, columnStep: cell + gap)
                                if let updated = ControlFreeLayout.yielding(pinnedControls(), source: item.id, position: candidate[index].position!) {
                                    withAnimation(.snappy) { controls = updated }; onCommit()
                                } else { placementError = "暂时无法放置到该位置，已保留原位。" }
                            }
                            finishDrag(); return
                        }
                        if let target = ControlReorderPolicy.target(at: point, frames: frames, sourceIndex: index, bounds: CGRect(origin: .zero, size: geometry.size)) {
                            withAnimation(.snappy) { controls = ControlReorderPolicy.move(controls, source: item.id, target: controls[target.index].id, after: target.after) }
                            onCommit()
                        }
                        finishDrag()
                    }, cancelled: { if dragging == item.id { finishDrag() } },
                                      nudge: { forward in
                        if !autoFill {
                            var updated = pinnedControls()
                            updated[index].position?.row = max(0, min(1000, positions[index].row + (forward ? 1 : -1)))
                            if let resolved = ControlFreeLayout.yielding(updated, source: item.id, position: updated[index].position!) { controls = resolved; onCommit() }
                            else { placementError = "暂时无法放置到该位置。" }
                            return
                        }
                        let to = index + (forward ? 1 : -1)
                        guard controls.indices.contains(to) else { return }
                        withAnimation(.snappy) { controls = ControlReorderPolicy.move(controls, source: item.id, target: controls[to].id, after: forward) }
                        onCommit()
                    }) { size in
                        guard let index = controls.firstIndex(where: { $0.id == item.id }) else { return }
                        var updated = autoFill ? controls : pinnedControls()
                        updated[index].customSize = size
                        if !autoFill {
                            let old = positions[index]
                            updated[index].position = .init(column: min(12 - size.width, old.column + old.width == 12 ? max(0, old.column + old.width - size.width) : old.column), row: old.row)
                            guard let resolved = ControlFreeLayout.yielding(updated, source: item.id, position: updated[index].position!) else { placementError = "无法调整为该尺寸，已保留原尺寸。"; return }
                            updated = resolved
                        }
                        withAnimation(.snappy) { controls = updated }
                        onCommit()
                    }
                    .overlay(alignment: insertAfter ? .bottom : .top) {
                        if hovered == item.id {
                            VStack(spacing: 2) {
                                Text(insertAfter ? "放在后面" : "放在前面").font(.caption2).padding(4).background(.regularMaterial, in: Capsule())
                                Capsule().fill(themeAccent).frame(height: 4)
                            }.allowsHitTesting(false)
                        }
                    }
                    .offset(dragging == item.id ? translation : .zero)
                    .opacity(dragging == item.id ? 0.85 : 1)
                    .zIndex(dragging == item.id ? 20 : 0)
                    .layoutValue(key: ControlTileDimensionsKey.self, value: item.layoutSize())
                    .layoutValue(key: ControlTilePositionKey.self, value: dragging != item.id ? (preview?.first(where: { $0.id == item.id })?.position ?? item.position) : item.position)
                }
            }
            .coordinateSpace(name: canvasSpace)
            .background {
                if !autoFill {
                    Canvas { context, size in
                        var path = Path()
                        for column in 0...12 {
                            let x = CGFloat(column) * (cell + gap) - gap / 2
                            path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height))
                        }
                        for row in 0...canvasRows {
                            let y = CGFloat(row) * (unit + gap) - gap / 2
                            path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        context.stroke(path, with: .color(.secondary.opacity(0.12)), lineWidth: 0.5)
                    }.allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                if !autoFill && dragging != nil {
                    Text(freePlacementValid ? "松手放置 · 碰到的卡片会让位" : "暂时无法放置，松手保留原位")
                        .font(.caption).padding(8).background(.regularMaterial, in: Capsule())
                        .foregroundStyle(freePlacementValid ? themeAccent : Color.orange).allowsHitTesting(false)
                }
            }

        }.frame(height: canvasHeight)
        .alert("无法放置", isPresented: Binding(get: { placementError != nil }, set: { if !$0 { placementError = nil } })) { Button("好") {} } message: { Text(placementError ?? "") }
    }
    private func finishDrag() { dragging = nil; hovered = nil; translation = .zero; preview = nil }
    private var plan: [ControlTilePlacement] {
        let sizes = controls.map { $0.layoutSize() }
        return autoFill ? ControlTileLayout.finePlacements(dimensions: sizes) : ControlFreeLayout.placements(dimensions: sizes, positions: controls.map(\.position))
    }
    private var canvasRows: Int {
        let previewPlan = preview.map { ControlFreeLayout.placements(dimensions: $0.map { $0.layoutSize() }, positions: $0.map(\.position)) } ?? []
        return max(autoFill ? 0 : minimumRows, ((plan + previewPlan).map { $0.row + $0.height }.max() ?? 0) + (autoFill ? 0 : 6))
    }
    private var canvasHeight: CGFloat { max(44, CGFloat(canvasRows) * (unit + gap) - gap) }
    private func pinnedControls() -> [ConfiguredControl] {
        let plan = plan
        return controls.enumerated().map { index, item in
            var item = item; item.position = .init(column: plan[index].column, row: plan[index].row); return item
        }
    }
    private func movedControls(index: Int, offset: CGSize, columnStep: CGFloat) -> [ConfiguredControl] {
        var result = pinnedControls()
        let original = plan[index]
        result[index].position = .init(column: min(12 - original.width, max(0, original.column + Int((offset.width / columnStep).rounded()))),
                                       row: min(1000, max(0, original.row + Int((offset.height / (unit + gap)).rounded()))))
        return result
    }

}

private struct ResizeControlTile: View {
    @Environment(\.appAccent) private var themeAccent
    let item: ConfiguredControl
    let cellWidth, rowHeight, gap: CGFloat
    let appearance: ControlAreaAppearance
    let growLeft: Bool
    let dragSpace: Namespace.ID
    let moving: (CGPoint, CGSize) -> Void
    let moved: (CGPoint, CGSize) -> Void
    let cancelled: () -> Void
    let nudge: (Bool) -> Void
    let resize: (ControlTileDimensions) -> Void
    @GestureState private var reordering = false
    @GestureState private var resizeTranslation: CGSize?
    private var resizing: Bool { resizeTranslation != nil }
    private var span: ControlTileDimensions { item.layoutSize() }
    private var width: CGFloat { CGFloat(span.width) * (cellWidth + gap) - gap }
    private var height: CGFloat { CGFloat(span.height) * (rowHeight + gap) - gap }
    private var snappedSize: ControlTileDimensions { snapped(translation: resizeTranslation ?? .zero) }
    private func snapped(translation: CGSize) -> ControlTileDimensions {
        .resized(start: span, horizontal: translation.width, vertical: translation.height,
                 columnStep: cellWidth + gap, rowStep: rowHeight + gap, growLeft: growLeft)
    }
    var body: some View {
        ControlTileCard(control: item, appearance: appearance)
        .contentShape(RoundedRectangle(cornerRadius: appearance.cornerRadius))
        .highPriorityGesture(LongPressGesture(minimumDuration: 0.3, maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(dragSpace)))
            .updating($reordering) { phase, active, _ in
                if case .second(true, _) = phase { active = true }
            }
            .onChanged { phase in
                if case .second(true, let value?) = phase { moving(value.location, value.translation) }
            }
            .onEnded { phase in
                if case .second(true, let value?) = phase { moved(value.location, value.translation) }
                else { cancelled() }
            })
        .overlay {
            RoundedRectangle(cornerRadius: appearance.cornerRadius).stroke(reordering ? themeAccent : .clear, lineWidth: 2).allowsHitTesting(false)
        }
        .onChange(of: reordering) { old, new in if old && !new { cancelled() } }
        .accessibilityAction(named: "上移") { nudge(false) }
        .accessibilityAction(named: "下移") { nudge(true) }
        .overlay(alignment: growLeft ? .topTrailing : .topLeading) {
            if resizing {
                let preview = snappedSize
                RoundedRectangle(cornerRadius: appearance.cornerRadius).strokeBorder(themeAccent, style: StrokeStyle(lineWidth: 2, dash: [5]))
                    .background(themeAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: appearance.cornerRadius))
                    .frame(width: CGFloat(preview.width) * (cellWidth + gap) - gap, height: CGFloat(preview.height) * (rowHeight + gap) - gap)
                    .overlay(alignment: .topLeading) { Text("\(Int(Double(preview.width) / 12 * 100))% 宽 · \(Int(CGFloat(preview.height) * (rowHeight + gap) - gap))pt 高").font(.caption2).padding(6).background(.ultraThinMaterial, in: Capsule()).padding(4) }
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: growLeft ? .bottomLeading : .bottomTrailing) {
            Image(systemName: growLeft ? "arrow.up.right.and.arrow.down.left" : "arrow.up.left.and.arrow.down.right")
                .font(.caption.weight(.bold)).foregroundStyle(themeAccent)
                .frame(width: min(44, width), height: min(44, height)).contentShape(Rectangle())
                .background(themeAccent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .highPriorityGesture(DragGesture(minimumDistance: 1).updating($resizeTranslation) { value, state, _ in
                    state = value.translation
                }.onEnded { value in
                    resize(snapped(translation: value.translation))
                })
                .accessibilityLabel("调整\(item.title)大小")
                .accessibilityValue("\(Int(Double(span.width) / 12 * 100))% 宽，\(span.height) 格高")
                .accessibilityAdjustableAction { direction in
                    let increment = direction == .increment ? 1 : -1
                    resize(.init(width: span.width + increment, height: span.height + increment).clamped)
                }
        }
        .zIndex(resizing ? 1 : 0)
    }
}
