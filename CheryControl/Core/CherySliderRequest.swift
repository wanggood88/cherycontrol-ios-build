import Foundation
import CheryVehicleSDK

/// Presentation identity is independent of the opaque proof; never persist or log this request.
public struct CherySliderRequest: Identifiable, Sendable {
    public let id = UUID()
    public let phone: String
    public let miniProgram: Bool
    public let session: SliderSession
    public init(phone: String, miniProgram: Bool) throws {
        self.phone = phone; self.miniProgram = miniProgram
        session = try SliderSession(phone: phone)
    }
    public func matches(id: UUID, phone: String, miniProgram: Bool, provider: VehicleProvider) -> Bool {
        self.id == id && self.phone == phone && self.miniProgram == miniProgram && provider == .chery
    }
}
