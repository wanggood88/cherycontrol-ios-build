import Foundation

/// Keeps selection order, never replaces it with a family-specific preset.
enum WidgetLayoutPolicy {
    static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
    static func commands(selection: [String], code: String, allowed: Set<String>) -> [String] {
        guard code.utf8.count <= 512 else { return [] }
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if code == "-" { return [] }
        let values = code.isEmpty ? selection : code.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Invalid layout codes fail closed rather than restoring unexpected controls.
        guard values.allSatisfy({ allowed.contains($0) }) else { return [] }
        return unique(values)
    }
    static func capacity(small: Bool, large: Bool) -> Int { small ? 4 : large ? 14 : 8 }
    static func columns(count: Int, small: Bool) -> Int {
        small ? min(2, max(1, count)) : min(4, max(1, count))
    }
}
