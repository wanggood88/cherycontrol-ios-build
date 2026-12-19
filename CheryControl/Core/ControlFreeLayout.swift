import Foundation

public struct ControlTilePosition: Codable, Equatable, Sendable {
    public var column: Int
    public var row: Int
    public init(column: Int, row: Int) { self.column = column; self.row = row }
}

public enum ControlFreeLayout {
    public static func placements(dimensions: [ControlTileDimensions], positions: [ControlTilePosition?]) -> [ControlTilePlacement] {
        let sizes = dimensions.map(\.clamped)
        var bottom = positions.enumerated().compactMap { i, p -> Int? in
            guard let p, sizes.indices.contains(i) else { return nil }
            return min(10000, max(0, p.row)) + sizes[i].height
        }.max() ?? 0
        return sizes.enumerated().map { i, size in
            if positions.indices.contains(i), let p = positions[i] {
                return .init(column: min(12 - size.width, max(0, p.column)), row: min(10000, max(0, p.row)), width: size.width, height: size.height)
            }
            defer { bottom += size.height }
            return .init(column: 0, row: bottom, width: size.width, height: size.height)
        }
    }
    public static func initialized(_ controls: [ConfiguredControl]) -> [ConfiguredControl] {
        let dimensions = controls.map { $0.layoutSize() }
        let plan = controls.allSatisfy { $0.position == nil }
            ? ControlTileLayout.finePlacements(dimensions: dimensions)
            : placements(dimensions: dimensions, positions: controls.map(\.position))
        return controls.enumerated().map { index, item in
            var item = item
            if item.position == nil { item.position = .init(column: plan[index].column, row: plan[index].row) }
            return item
        }
    }
    /// Give the edited card priority; only colliding cards are pushed down, never globally packed.
    public static func yielding(_ controls: [ConfiguredControl], source: UUID, position: ControlTilePosition) -> [ConfiguredControl]? {
        guard let movedIndex = controls.firstIndex(where: { $0.id == source }) else { return nil }
        var result = initialized(controls)
        let original = placements(dimensions: result.map { $0.layoutSize() }, positions: result.map(\.position))
        let size = result[movedIndex].layoutSize()
        let moved = ControlTilePlacement(column: min(12 - size.width, max(0, position.column)), row: min(1000, max(0, position.row)), width: size.width, height: size.height)
        result[movedIndex].position = .init(column: moved.column, row: moved.row)
        var occupied = [moved]
        let others = result.indices.filter { $0 != movedIndex }.sorted {
            if original[$0].row != original[$1].row { return original[$0].row < original[$1].row }
            if original[$0].column != original[$1].column { return original[$0].column < original[$1].column }
            return $0 < $1
        }
        for index in others {
            var tile = original[index]
            while true {
                let blockers = occupied.filter { overlaps(tile, $0) }
                guard let bottom = blockers.map({ $0.row + $0.height }).max() else { break }
                tile = .init(column: tile.column, row: bottom, width: tile.width, height: tile.height)
            }
            result[index].position = .init(column: tile.column, row: tile.row)
            occupied.append(tile)
        }
        return valid(result) ? result : nil
    }
    public static func overlaps(_ a: ControlTilePlacement, _ b: ControlTilePlacement) -> Bool {
        a.column < b.column + b.width && b.column < a.column + a.width && a.row < b.row + b.height && b.row < a.row + a.height
    }
    public static func valid(_ controls: [ConfiguredControl]) -> Bool {
        let plan = placements(dimensions: controls.map { $0.layoutSize() }, positions: controls.map(\.position))
        for i in plan.indices {
            for j in plan.indices where j > i { if overlaps(plan[i], plan[j]) { return false } }
        }
        return true
    }
}
