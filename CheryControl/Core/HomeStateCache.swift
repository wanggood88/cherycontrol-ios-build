import Foundation

/// Display-only cache. It contains no account tokens or command journal.
public struct HomeStateCache {
    private struct Record: Codable {
        var vin: String; var name: String; var platform: String; var powertrain: String
        var range: String; var fuel: String; var mileage: String; var average: String
        var battery: String; var electricRange: String; var updated: String
    }
    private let url: URL
    public init(provider: String, directory: URL? = nil) {
        let directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        url = directory.appendingPathComponent("home-state-" + provider + ".json")
    }
    public func save(car: Vehicle, snapshot: VehicleSnapshot) {
        let r = Record(vin: car.vin, name: car.cloudName, platform: car.platform, powertrain: car.powertrain,
            range: snapshot.rangeKm, fuel: snapshot.fuelPercent, mileage: snapshot.odometerKm,
            average: snapshot.averageFuelConsumption, battery: snapshot.batteryPercent,
            electricRange: snapshot.electricRangeKm, updated: snapshot.updatedAt)
        guard let data = try? JSONEncoder().encode(r) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    public func load() -> (Vehicle, VehicleSnapshot)? {
        guard let data = try? Data(contentsOf: url), data.count < 65536,
              let r = try? JSONDecoder().decode(Record.self, from: data),
              var car = try? Vehicle(vin: r.vin, name: r.name, platform: r.platform) else { return nil }
        car.powertrain = r.powertrain
        var s = VehicleSnapshot.empty
        s.rangeKm = r.range; s.fuelPercent = r.fuel; s.odometerKm = r.mileage
        s.averageFuelConsumption = r.average; s.batteryPercent = r.battery; s.electricRangeKm = r.electricRange
        s.updatedAt = r.updated; s.freshnessNotice = "上次缓存 · 当前状态尚未确认，以刷新结果为准"
        return (car, s)
    }
    public func clear() { try? FileManager.default.removeItem(at: url) }
}
