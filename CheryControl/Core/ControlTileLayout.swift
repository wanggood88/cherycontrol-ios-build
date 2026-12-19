import Foundation

public enum ControlTileSize: String, Codable, CaseIterable, Sendable {
    case compact, standard, wide, tall, large, fullWidth, wideCompact, fullCompact, fullTall
    public var title: String {
        switch self {
        case .compact: return "小号"
        case .standard: return "标准"
        case .wide: return "横向宽卡"
        case .tall: return "纵向高卡"
        case .large: return "大卡片"
        case .fullWidth: return "整行"
        case .wideCompact: return "横向小卡"
        case .fullCompact: return "整行小卡"
        case .fullTall: return "整行大卡"
        }
    }
    public func span(columns: Int) -> (width: Int, height: Int) {
        let width: Int
        switch self { case .wide, .large, .wideCompact: width = 2; case .fullWidth, .fullCompact, .fullTall: width = columns; default: width = 1 }
        let height: Int
        switch self { case .compact, .wideCompact, .fullCompact: height = 1; case .tall, .large, .fullTall: height = 3; default: height = 2 }
        return (min(max(1, columns), max(1, width)), height)
    }
    public static func snapped(widthCells: Int, heightCells: Int, columns: Int) -> Self {
        let width = min(min(3, max(1, columns)), max(1, widthCells))
        let height = min(3, max(1, heightCells))
        switch (width, height) {
        case (1, 1): return .compact
        case (1, 2): return .standard
        case (1, _): return .tall
        case (2, 1): return .wideCompact
        case (2, 2): return .wide
        case (2, _): return .large
        case (_, 1): return .fullCompact
        case (_, 2): return .fullWidth
        default: return .fullTall
        }
    }

}

public struct ControlTilePlacement: Equatable, Sendable {
    public let column, row, width, height: Int
}

/// Ordered grid packing. Never moves a later button before an earlier button's anchor.
public enum ControlTileLayout {
    public static func placements(sizes: [ControlTileSize], columns: Int) -> [ControlTilePlacement] {
        let columns = min(3, max(1, columns))
        var occupied = Set<Int>(), cursor = 0
        return sizes.map { size in
            let span = size.span(columns: columns)
            while true {
                let x = cursor % columns, y = cursor / columns
                let cells = (0..<span.height).flatMap { dy in (0..<span.width).map { dx in (y + dy) * columns + x + dx } }
                if x + span.width <= columns && cells.allSatisfy({ !occupied.contains($0) }) {
                    occupied.formUnion(cells)
                    cursor += 1
                    return ControlTilePlacement(column: x, row: y, width: span.width, height: span.height)
                }
                cursor += 1
            }
        }
    }
}

/// Fine grid dimensions. Width is a fraction of a 12-column canvas, not a fixed preset.
public struct ControlTileDimensions: Codable, Equatable, Sendable {
    public var width: Int
    public var height: Int
    public init(width: Int, height: Int) { self.width = width; self.height = height }
    public var clamped: Self { .init(width: min(12, max(1, width)), height: min(12, max(1, height))) }
    public static func resized(start: Self, horizontal: Double, vertical: Double, columnStep: Double, rowStep: Double, growLeft: Bool) -> Self {
        guard horizontal.isFinite, vertical.isFinite, columnStep.isFinite, rowStep.isFinite, columnStep > 0, rowStep > 0 else { return start.clamped }
        // Clamp before Int conversion so an interrupted/invalid gesture cannot overflow.
        let w = min(12, max(1, (Double(start.width) + (growLeft ? -horizontal : horizontal) / columnStep).rounded()))
        let h = min(12, max(1, (Double(start.height) + vertical / rowStep).rounded()))
        return .init(width: Int(w), height: Int(h))
    }
}

public extension ControlTileLayout {
    static func finePlacements(dimensions: [ControlTileDimensions]) -> [ControlTilePlacement] {
        var occupied = Set<Int>(), cursor = 0
        return dimensions.map { size in
            let size = size.clamped
            while true {
                let x = cursor % 12, y = cursor / 12
                let cells = (0..<size.height).flatMap { dy in (0..<size.width).map { dx in (y + dy) * 12 + x + dx } }
                if x + size.width <= 12 && cells.allSatisfy({ !occupied.contains($0) }) {
                    occupied.formUnion(cells); cursor += 1
                    return .init(column: x, row: y, width: size.width, height: size.height)
                }
                cursor += 1
            }
        }
    }
}
