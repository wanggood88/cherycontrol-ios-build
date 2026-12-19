import XCTest
@testable import CheryCore

final class ControlTileLayoutTests: XCTestCase {
    func testMixedSizesNeverOverlapOrExceedColumnsAndKeepOrder() {
        let sizes = Array(repeating: ControlTileSize.allCases, count: 10).flatMap { $0 }
        for columns in 1...3 {
            let tiles = ControlTileLayout.placements(sizes: sizes, columns: columns)
            XCTAssertEqual(tiles.count, sizes.count)
            for (i, a) in tiles.enumerated() {
                XCTAssertGreaterThan(a.width, 0); XCTAssertGreaterThan(a.height, 0)
                XCTAssertLessThanOrEqual(a.column + a.width, columns)
                if i > 0 {
                    let previous = tiles[i - 1]
                    XCTAssertGreaterThan(a.row * columns + a.column, previous.row * columns + previous.column)
                }
                for b in tiles.dropFirst(i + 1) {
                    let separated = a.column + a.width <= b.column || b.column + b.width <= a.column || a.row + a.height <= b.row || b.row + b.height <= a.row
                    XCTAssertTrue(separated)
                }
            }
        }
    }
    func testWideTileClampsAndFullWidthStartsNewRow() {
        let tiles = ControlTileLayout.placements(sizes: [.compact, .fullWidth, .large], columns: 3)
        XCTAssertEqual(tiles[1].column, 0)
        XCTAssertEqual(tiles[1].width, 3)
        XCTAssertGreaterThan(tiles[1].row, tiles[0].row)
        XCTAssertEqual(ControlTileLayout.placements(sizes: [.large], columns: 1)[0].width, 1)
        XCTAssertTrue(ControlTileLayout.placements(sizes: [], columns: 3).isEmpty)
    }
    func testResizeSnapsToEveryGridShapeAndClampsBounds() {
        for columns in 1...3 {
            for width in 1...columns {
                for height in 1...3 {
                    let result = ControlTileSize.snapped(widthCells: width, heightCells: height, columns: columns).span(columns: columns)
                    XCTAssertEqual(result.width, width)
                    XCTAssertEqual(result.height, height)
                }
            }
        }
        let small = ControlTileSize.snapped(widthCells: -4, heightCells: 0, columns: 3).span(columns: 3)
        XCTAssertEqual(small.width, 1); XCTAssertEqual(small.height, 1)
        let big = ControlTileSize.snapped(widthCells: 99, heightCells: 99, columns: 2).span(columns: 2)
        XCTAssertEqual(big.width, 2); XCTAssertEqual(big.height, 3)
    }
    func testFineResizeGrowsFromBothScreenEdgesAndKeepsIntermediateWidths() {
        let start = ControlTileDimensions(width: 6, height: 4)
        let leftCard = ControlTileDimensions.resized(start: start, horizontal: 28, vertical: 30, columnStep: 28, rowStep: 30, growLeft: false)
        let rightCard = ControlTileDimensions.resized(start: start, horizontal: -28, vertical: 30, columnStep: 28, rowStep: 30, growLeft: true)
        XCTAssertEqual(leftCard, .init(width: 7, height: 5))
        XCTAssertEqual(rightCard, leftCard)
        XCTAssertEqual(ControlTileDimensions.resized(start: start, horizontal: 28, vertical: -30, columnStep: 28, rowStep: 30, growLeft: true), .init(width: 5, height: 3))
        XCTAssertEqual(ControlTileDimensions.resized(start: start, horizontal: .infinity, vertical: 0, columnStep: 28, rowStep: 30, growLeft: false), start)
    }
    func testFineGridMixedWidthsPersistAndNeverOverlap() throws {
        let sizes = (1...12).flatMap { width in (1...12).map { ControlTileDimensions(width: width, height: $0) } }
        let tiles = ControlTileLayout.finePlacements(dimensions: sizes)
        for (i, a) in tiles.enumerated() {
            XCTAssertLessThanOrEqual(a.column + a.width, 12)
            XCTAssertEqual(a.width, sizes[i].width)
            XCTAssertEqual(a.height, sizes[i].height)
            for b in tiles.dropFirst(i + 1) {
                XCTAssertTrue(a.column + a.width <= b.column || b.column + b.width <= a.column || a.row + a.height <= b.row || b.row + b.height <= a.row)
            }
        }
        let control = ConfiguredControl(title: "锁车", action: "basic:lock", tileSize: .wide, customSize: .init(width: 7, height: 5))
        let restored = try JSONDecoder().decode(ConfiguredControl.self, from: JSONEncoder().encode(control))
        XCTAssertEqual(restored.layoutSize(columns: 2), .init(width: 7, height: 5))
        XCTAssertEqual(restored, control)
    }
    func testNoRowCountLimitAndLegacyColumnPreferenceMigratesOnlyOnce() throws {
        let tiles = ControlTileLayout.finePlacements(dimensions: Array(repeating: .init(width: 1, height: 1), count: 12))
        XCTAssertTrue(tiles.allSatisfy { $0.row == 0 })
        XCTAssertEqual(tiles.map(\.column), Array(0..<12))
        let suite = "independent-layout-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        let car = try Vehicle(vin: "LAAAAAAAAAAAAAAAA", name: "测试", platform: "0")
        let storageKey = "chery.controlArea.v1.0." + car.controlID
        let legacyKey = "chery.controlArea.columns.0." + car.controlID
        let old = [ConfiguredControl(title: "锁车", action: "basic:lock"), ConfiguredControl(title: "解锁", action: "basic:unlock", customSize: .init(width: 7, height: 5))]
        defaults.set(try JSONEncoder().encode(old), forKey: storageKey)
        defaults.set(3, forKey: legacyKey)
        let store = ControlAreaStore(defaults: defaults)
        let migrated = store.load(for: car)
        XCTAssertEqual(migrated[0].layoutSize(), .init(width: 4, height: 4))
        XCTAssertEqual(migrated[1].layoutSize(), .init(width: 7, height: 5))
        XCTAssertEqual(migrated.map(\.id), old.map(\.id))
        defaults.set(1, forKey: legacyKey)
        XCTAssertEqual(store.load(for: car), migrated)
        try store.save([ConfiguredControl(title: "锁车", action: "basic:lock")], for: car)
        XCTAssertEqual(store.load(for: car)[0].layoutSize(), .init(width: 6, height: 4))
    }
    func testOldConfigurationsRetainDefaultSizeAndNewSizeRoundTrips() throws {
        let id = UUID()
        let legacy = Data("{\"id\":\"\(id)\",\"title\":\"锁车\",\"action\":\"basic:lock\",\"parameters\":{}}".utf8)
        let decoded = try JSONDecoder().decode(ConfiguredControl.self, from: legacy)
        XCTAssertEqual(decoded.tileSize, .standard)
        var modified = decoded; modified.tileSize = .large
        XCTAssertEqual(try JSONDecoder().decode(ConfiguredControl.self, from: JSONEncoder().encode(modified)), modified)
    }
}
