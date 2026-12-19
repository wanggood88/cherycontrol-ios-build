import Foundation
#if os(iOS)
import LocalAuthentication
#endif

public enum VehicleControlAuthentication {
    public static let preferenceKey = "chery.vehicleControlAuthentication"
    public static var enabled: Bool { UserDefaults.standard.object(forKey: preferenceKey) as? Bool ?? true }
    public static func verify() async throws {
        #if os(iOS)
        let context = LAContext()
        context.localizedCancelTitle = "取消操作"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw VehicleShortcutError("无法完成设备验证，请先设置设备密码或面容 ID。未发送车控指令。")
        }
        do {
            guard try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "验证身份后发送车辆控制指令") else {
                throw VehicleShortcutError("身份验证未通过，未发送车控指令。")
            }
            try Task.checkCancellation()
        } catch {
            throw VehicleShortcutError("身份验证已取消或未通过，未发送车控指令。")
        }
        #endif
    }
}
