import Foundation
import CheryVehicleSDK

public struct VehicleWindowReading: Equatable, Sendable, Identifiable {
    public enum Position: String, CaseIterable, Sendable {
        case frontLeft, frontRight, backLeft, backRight
        public var title: String {
            switch self {
            case .frontLeft: return "左前"
            case .frontRight: return "右前"
            case .backLeft: return "左后"
            case .backRight: return "右后"
            }
        }
        var field: String { rawValue + "WindowState" }
    }
    public enum State: Equatable, Sendable { case closed, notClosed, open, vent, unknown }
    public let position: Position
    public let state: State
    public let rawValue: String
    public var id: String { position.rawValue }
    public var label: String {
        switch state {
        case .closed: return "已关闭"
        case .notClosed: return "未关闭"
        case .open: return "已打开"
        case .vent: return "通风中"
        case .unknown: return rawValue.isEmpty ? "未上报" : "未识别（\(rawValue)）"
        }
    }
    /// Chery per-window telemetry: 2 = closed; 1 = not closed, confirmed by
    /// closed-window and successful ventilation logs. This does not mean fully open.
    /// These enums are independent of controlType and aggregate windowStatus.
    static func parse(_ raw: String) -> State {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1": return .notClosed
        // Compatibility default explicitly requested for cars returning 0;
        // unlike 2, this is an app display policy, not a verified protocol enum.
        case "0", "2", "closed", "close", "已关闭", "关闭": return .closed
        case "3", "open", "opened", "已打开", "打开": return .open
        case "vent", "ventilation", "通风中", "通风": return .vent
        default: return .unknown
        }
    }
    static func readings(_ json: JSON) -> [Self] {
        let values = Position.allCases.map { position in
            let raw = String(json[position.field].text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
            return Self(position: position, state: parse(raw), rawValue: raw)
        }
        return values.contains { !$0.rawValue.isEmpty } ? values : []
    }
    static func summary(_ readings: [Self]) -> String? {
        guard readings.count == 4 else { return nil }
        // Unknown/missing windows can never establish an all-closed/all-open state.
        guard readings.allSatisfy({ $0.state != .unknown }) else { return "部分状态未知" }
        if readings.allSatisfy({ $0.state == .closed }) { return "已关闭" }
        if readings.allSatisfy({ $0.state == .notClosed }) { return "未关闭" }
        if readings.allSatisfy({ $0.state == .open }) { return "已打开" }
        if readings.allSatisfy({ $0.state == .vent }) { return "通风中" }
        return "部分开启"
    }
}
