import Foundation

/// Presentation only. Never contains executable commands, credentials or cached vehicle data.
public struct HomeCanvasPaint: Codable, Equatable {
    public var background = ""
    public var foreground = ""
    public var border = ""
    public var opacity: Double = 1
    public var hidden = false
    public init() {}
}
public struct HomeCanvasRule: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var source = "battery"
    public var operation = "lt"
    public var expected = "20"
    public var enabled = true
    public var paint = HomeCanvasPaint()
    public init() {}
    public func matches(_ values: [String: String]) -> Bool {
        guard enabled else { return false }
        let actual = values[source] ?? "—"
        let missing = ["", "—", "未知", "未上报", "等待刷新", "状态待确认"].contains(actual)
        if operation == "missing" { return missing }
        if operation == "present" { return !missing }
        guard !missing else { return false }
        if operation == "eq" { return actual == expected }
        if operation == "ne" { return actual != expected }
        guard let a = Double(actual), a.isFinite, let b = Double(expected), b.isFinite else { return false }
        switch operation {
        case "lt": return a < b
        case "le": return a <= b
        case "gt": return a > b
        case "ge": return a >= b
        default: return false
        }
    }
}
public struct HomeCanvasStyle: Codable, Equatable {
    public var base = HomeCanvasPaint()
    public var rules: [HomeCanvasRule] = []
    public init() {}
    public func resolved(_ values: [String: String]) -> HomeCanvasPaint {
        rules.first(where: { $0.matches(values) })?.paint ?? base
    }
}
public struct HomeCanvasTag: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var source = "battery"
    public var prefix = ""
    public var x: Double = 0.05
    public var y: Double = 0.05
    public var width: Double = 0.6
    public var font: Double = 16
    public var locked = false
    public var style = HomeCanvasStyle()
    public init() {}
}
public struct HomeCanvasBlock: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var kind: String
    public var title = ""
    public var span = 12
    public var height: Double = 0
    public var radius: Double = 18
    public var padding: Double = 12
    public var font: Double = 16
    public var style = HomeCanvasStyle()
    public var tags: [HomeCanvasTag] = []
    public init(kind: String, span: Int = 12) { self.kind = kind; self.span = span }
}
public struct HomeCanvasConfiguration: Codable, Equatable {
    public var version = 1
    public var blocks: [HomeCanvasBlock] = []
    public var page = HomeCanvasStyle()
    public init() {}
    public static var defaults: Self {
        var result = Self()
        result.blocks = ["overview", "tyres", "lock", "air", "engine", "find", "windows", "location", "data"].map {
            HomeCanvasBlock(kind: $0, span: ["lock", "air", "engine", "find"].contains($0) ? 6 : 12)
        }
        return result
    }
    public static func moved(_ blocks: [HomeCanvasBlock], source: UUID, target: UUID) -> [HomeCanvasBlock] {
        guard let from = blocks.firstIndex(where: { $0.id == source }), let to = blocks.firstIndex(where: { $0.id == target }), from != to else { return blocks }
        var result = blocks; let item = result.remove(at: from); result.insert(item, at: to); return result
    }
    public func encoded() throws -> Data {
        try validate(); let data = try JSONEncoder().encode(self)
        guard data.count <= 500_000 else { throw CocoaError(.coderInvalidValue) }
        return data
    }
    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 500_000 else { throw CocoaError(.coderReadCorrupt) }
        let result = try JSONDecoder().decode(Self.self, from: data); try result.validate(); return result
    }
    public func validate() throws {
        func valid(_ flag: Bool) throws { if !flag { throw CocoaError(.coderReadCorrupt) } }
        func paint(_ p: HomeCanvasPaint) throws {
            try valid(p.opacity.isFinite && (0...1).contains(p.opacity))
            for color in [p.background, p.foreground, p.border] {
                try valid(color.isEmpty || color.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil)
            }
        }
        func style(_ s: HomeCanvasStyle) throws {
            try paint(s.base); try valid(s.rules.count <= 8 && Set(s.rules.map(\.id)).count == s.rules.count)
            for r in s.rules {
                try valid(r.source.count <= 80 && r.expected.count <= 160 && ["eq", "ne", "lt", "le", "gt", "ge", "present", "missing"].contains(r.operation))
                if ["lt", "le", "gt", "ge"].contains(r.operation) { try valid(Double(r.expected)?.isFinite == true) }
                try paint(r.paint)
            }
        }
        try valid(version == 1 && blocks.count <= 80 && Set(blocks.map(\.id)).count == blocks.count)
        try style(page)
        for b in blocks {
            try valid(!b.kind.isEmpty && b.kind.count <= 100 && b.title.count <= 40 && (3...12).contains(b.span))
            try valid(b.height.isFinite && (0...600).contains(b.height) && b.radius.isFinite && (0...40).contains(b.radius) && b.padding.isFinite && (0...24).contains(b.padding) && b.font.isFinite && (10...32).contains(b.font))
            try style(b.style); try valid(b.tags.count <= 12 && Set(b.tags.map(\.id)).count == b.tags.count)
            for t in b.tags {
                try valid(t.source.count <= 80 && t.prefix.count <= 40 && t.x.isFinite && t.y.isFinite && (0...1).contains(t.x) && (0...1).contains(t.y) && t.width.isFinite && (0.1...1).contains(t.width) && t.font.isFinite && (8...48).contains(t.font)); try style(t.style)
            }
        }
    }
}
