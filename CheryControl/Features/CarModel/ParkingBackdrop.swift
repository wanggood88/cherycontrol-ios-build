import SwiftUI
import MapKit
import UIKit

/// 主页 3D 车模舞台的「上次停车位置」背景：
/// 缓存车辆最近一次上报的定位坐标，并用 MapKit 生成静态地图快照作为舞台背景。
final class ParkingBackdropStore: ObservableObject {
    static let shared = ParkingBackdropStore()

    @Published private(set) var images: [String: UIImage] = [:]
    @Published private(set) var coordinates: [String: CLLocationCoordinate2D] = [:]

    private var refreshing: Set<String> = []
    private let defaults = UserDefaults.standard
    private let refreshInterval: TimeInterval = 300

    private init() {}

    private func latKey(_ vin: String) -> String { "chery.parking.lat." + vin }
    private func lonKey(_ vin: String) -> String { "chery.parking.lon." + vin }
    private func timeKey(_ vin: String) -> String { "chery.parking.time." + vin }

    private func cacheURL(for vin: String) -> URL? {
        let fm = FileManager.default
        guard let dir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let folder = dir.appendingPathComponent("ParkingBackdrop", isDirectory: true)
        if !fm.fileExists(atPath: folder.path) {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let safe = vin.replacingOccurrences(of: "/", with: "_")
        return folder.appendingPathComponent("parking-" + safe + ".jpg")
    }

    @MainActor
    func image(for vin: String) -> UIImage? {
        if let cached = images[vin] { return cached }
        guard let url = cacheURL(for: vin),
              let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else { return nil }
        images[vin] = image
        return image
    }

    @MainActor
    func coordinate(for vin: String) -> CLLocationCoordinate2D? {
        if let cached = coordinates[vin] { return cached }
        let lat = defaults.double(forKey: latKey(vin))
        let lon = defaults.double(forKey: lonKey(vin))
        guard lat != 0 || lon != 0 else { return nil }
        let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        coordinates[vin] = coord
        return coord
    }

    /// 位置缓存过期时向车辆服务拉取最新位置并重绘地图背景；离线时继续使用上次缓存。
    @MainActor
    func refreshIfNeeded(vin: String, model: AppModel) async {
        guard !vin.isEmpty else { return }
        let last = defaults.object(forKey: timeKey(vin)) as? Date ?? .distantPast
        if Date().timeIntervalSince(last) < refreshInterval, image(for: vin) != nil { return }
        if let coord = coordinate(for: vin), image(for: vin) == nil {
            await renderSnapshot(vin: vin, coordinate: coord)
        }
        guard !refreshing.contains(vin), !model.isBusy else { return }
        refreshing.insert(vin)
        defer { refreshing.remove(vin) }

        var fetched: CLLocationCoordinate2D?
        for attempt in 0..<2 {
            if let coord = await model.fetchLocation() { fetched = coord; break }
            if model.isDemo { break }
            if attempt == 0 { try? await Task.sleep(nanoseconds: 2_500_000_000) }
        }
        guard let coordinate = fetched else { return }
        defaults.set(coordinate.latitude, forKey: latKey(vin))
        defaults.set(coordinate.longitude, forKey: lonKey(vin))
        defaults.set(Date(), forKey: timeKey(vin))
        coordinates[vin] = coordinate
        await renderSnapshot(vin: vin, coordinate: coordinate)
    }

    @MainActor
    private func renderSnapshot(vin: String, coordinate: CLLocationCoordinate2D) async {
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(
            center: coordinate,
            latitudinalMeters: 460,
            longitudinalMeters: 460
        )
        options.size = CGSize(width: 900, height: 620)
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        options.pointOfInterestFilter = .excludingAll
        options.showsBuildings = true
        let snapshotter = MKMapSnapshotter(options: options)
        guard let snapshot = try? await snapshotter.start() else { return }
        guard let data = snapshot.image.jpegData(compressionQuality: 0.82) else { return }
        if let url = cacheURL(for: vin) { try? data.write(to: url, options: .atomic) }
        if let image = UIImage(data: data) { images[vin] = image }
    }
}

/// 主页车模舞台背景层：显示上次停车位置的地图快照；无缓存时保持透明（HUD 背景仍可见）。
struct ParkingBackdropView: View {
    let vin: String
    let palette: HudPalette
    @ObservedObject private var store = ParkingBackdropStore.shared

    var body: some View {
        GeometryReader { geo in
            if let image = store.image(for: vin) {
                backdrop(image, size: geo.size)
            }
        }
        .allowsHitTesting(false)
    }

    private func backdrop(_ image: UIImage, size: CGSize) -> some View {
        ZStack(alignment: .bottomLeading) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
                .saturation(0.82)
                .overlay(shade)
                .mask(fadeMask)
                .overlay(border)
            tag
        }
    }

    private var shade: some View {
        LinearGradient(
            colors: [
                palette.bgTop.opacity(0.92),
                palette.bgTop.opacity(0.34),
                palette.bgBottom.opacity(0.62),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var fadeMask: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .white.opacity(0.9), location: 0.18),
                        .init(color: .white, location: 0.70),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
    }

    private var border: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .strokeBorder(palette.stroke.opacity(0.65), lineWidth: 0.8)
    }

    private var tag: some View {
        HStack(spacing: 4) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 9, weight: .semibold))
            Text("上次停车位置")
                .font(.system(size: 9.5, weight: .semibold))
        }
        .foregroundStyle(palette.subtext)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule(style: .continuous).fill(palette.panelStrong))
        .overlay(Capsule(style: .continuous).strokeBorder(palette.stroke, lineWidth: 0.8))
        .padding(.leading, 10)
        .padding(.bottom, 10)
    }
}
