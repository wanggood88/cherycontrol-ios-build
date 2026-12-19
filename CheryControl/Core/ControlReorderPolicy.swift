import Foundation
import CoreGraphics

public enum ControlReorderPolicy {
    public static func move(_ controls: [ConfiguredControl], source: UUID, target: UUID, after: Bool) -> [ConfiguredControl] {
        guard source != target, let from = controls.firstIndex(where: { $0.id == source }), controls.contains(where: { $0.id == target }) else { return controls }
        var result = controls
        let moved = result.remove(at: from)
        guard let destination = result.firstIndex(where: { $0.id == target }) else { return controls }
        result.insert(moved, at: destination + (after ? 1 : 0))
        return result
    }
    public static func target(at point: CGPoint, frames: [CGRect], sourceIndex: Int, bounds: CGRect) -> (index: Int, after: Bool)? {
        guard point.x.isFinite, point.y.isFinite, bounds.contains(point), frames.indices.contains(sourceIndex), !frames[sourceIndex].contains(point) else { return nil }
        let candidates = frames.indices.filter { $0 != sourceIndex }
        let index = candidates.first(where: { frames[$0].contains(point) }) ?? candidates.min { a, b in
            func distance(_ i: Int) -> CGFloat {
                let rect = frames[i]
                let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
                let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
                return dx * dx + dy * dy
            }
            return distance(a) < distance(b)
        }
        guard let index else { return nil }
        return (index, point.y >= frames[index].midY)
    }
}
