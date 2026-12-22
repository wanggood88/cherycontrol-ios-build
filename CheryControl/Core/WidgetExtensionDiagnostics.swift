import Foundation

/// 检查主 App 与内嵌小组件扩展（PlugIns/CheryWidgets.appex）的签名产物：
/// 是否存在 `_CodeSignature/CodeResources`、是否嵌入描述文件、描述文件是否覆盖扩展 Bundle ID。
/// 自签安装时若扩展漏签、缺少描述文件或与主 App 的 Team 不一致，系统不会注册小组件，
/// 长按图标或组件库都不会出现「奇瑞车控」。
struct WidgetExtensionDiagnostics {
    let appBundleID: String
    let appIdentifier: String?
    let appSigned: Bool
    let appexPresent: Bool
    let appexBundleID: String?
    let appexIdentifier: String?
    let appexSigned: Bool
    let appexProfilePresent: Bool
    let issues: [String]
    let verdict: String

    var isHealthy: Bool { issues.isEmpty }

    /// "TEAMID.cn.local.CheryControl" -> "TEAMID"
    private static func teamPrefix(_ identifier: String?) -> String? {
        guard let identifier, !identifier.isEmpty, let dot = identifier.firstIndex(of: ".") else { return nil }
        let prefix = String(identifier[..<dot])
        return prefix.isEmpty ? nil : prefix
    }

    private static func hasCodeSignature(_ bundleURL: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: bundleURL.appendingPathComponent("_CodeSignature/CodeResources").path) { return true }
        if let files = try? fm.contentsOfDirectory(atPath: bundleURL.appendingPathComponent("_CodeSignature").path), !files.isEmpty { return true }
        return false
    }

    private static func profileInfo(in bundleURL: URL) -> (present: Bool, appIdentifier: String?, teamID: String?) {
        let url = bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: url) else { return (false, nil, nil) }
        let startTag = Data("<?xml".utf8)
        let endTag = Data("</plist>".utf8)
        guard let start = data.range(of: startTag),
              let end = data.range(of: endTag, options: .backwards),
              start.lowerBound < end.upperBound else { return (true, nil, nil) }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: xml, options: [], format: nil),
              let dict = plist as? [String: Any] else { return (true, nil, nil) }
        let entitlements = dict["Entitlements"] as? [String: Any]
        let appIdentifier = entitlements?["application-identifier"] as? String
        let teamID = (dict["TeamIdentifier"] as? [Any])?.first as? String
        return (true, appIdentifier, teamID)
    }

    /// 描述文件里的 application-identifier 是否覆盖指定 Bundle ID（支持 `TEAMID.*` 与 `TEAMID.cn.local.*`）。
    private static func profileCovers(_ profileIdentifier: String, bundleID: String) -> Bool {
        guard let dot = profileIdentifier.firstIndex(of: ".") else { return false }
        let pattern = String(profileIdentifier[profileIdentifier.index(after: dot)...])
        if pattern == "*" { return true }
        if pattern.hasSuffix(".*") {
            return bundleID.hasPrefix(String(pattern.dropLast(1)))
        }
        return pattern == bundleID
    }

    static func current() -> WidgetExtensionDiagnostics {
        let appBundleID = Bundle.main.bundleIdentifier ?? "未知"
        let appURL = Bundle.main.bundleURL
        let appSigned = hasCodeSignature(appURL)
        let appProfile = profileInfo(in: appURL)

        let appexURL = appURL.appendingPathComponent("PlugIns/CheryWidgets.appex")
        let present = FileManager.default.fileExists(atPath: appexURL.path)
        let appexBundle = present ? Bundle(url: appexURL) : nil
        let appexBundleID = appexBundle?.bundleIdentifier
        let appexSigned = present ? hasCodeSignature(appexURL) : false
        let appexProfile = present ? profileInfo(in: appexURL) : (present: false, appIdentifier: nil, teamID: nil)

        var issues: [String] = []
        if !appSigned {
            issues.append("主 App 缺少 _CodeSignature（签名异常）")
        }
        if let appID = appProfile.appIdentifier, !profileCovers(appID, bundleID: appBundleID) {
            issues.append("主 App 描述文件（\(appID)）未覆盖 \(appBundleID)")
        }
        if !present {
            issues.append("安装包内缺少 PlugIns/CheryWidgets.appex")
        } else {
            if !appexSigned { issues.append("扩展缺少 _CodeSignature（自签时未签扩展）") }
            if !appexProfile.present {
                issues.append("扩展未嵌入 embedded.mobileprovision（描述文件未覆盖扩展）")
            } else if appexProfile.appIdentifier == nil {
                issues.append("扩展描述文件无法解析 application-identifier")
            }
            if let appexID = appexBundleID, !appexID.hasPrefix(appBundleID + ".") {
                issues.append("扩展 Bundle ID（\(appexID)）不是主 App 的前缀子标识")
            }
            if let extProfileID = appexProfile.appIdentifier, let appexID = appexBundleID,
               !profileCovers(extProfileID, bundleID: appexID) {
                issues.append("扩展描述文件（\(extProfileID)）未覆盖 \(appexID)")
            }
            if let appTeam = teamPrefix(appProfile.appIdentifier), let extTeam = teamPrefix(appexProfile.appIdentifier), appTeam != extTeam {
                issues.append("主 App 与扩展的签名 Team 不一致（\(appTeam) / \(extTeam)）")
            }
            if let appTeam = appProfile.teamID, let extTeam = appexProfile.teamID, appTeam != extTeam {
                issues.append("主 App 与扩展的描述文件 TeamIdentifier 不一致（\(appTeam) / \(extTeam)）")
            }
        }

        let verdict: String
        if issues.isEmpty {
            verdict = "签名产物检查通过。若桌面仍不显示组件，请先在系统组件库搜索「奇瑞车控」确认系统是否已收录；彻底删除旧 App 并重启手机后重新安装再试。"
        } else {
            verdict = "签名检查未通过：系统可能不会注册该小组件。请在签名工具中确认同时签名了主 App 与 CheryWidgets.appex，并使用能覆盖扩展 Bundle ID 的证书/描述文件重新签名安装。"
        }

        return WidgetExtensionDiagnostics(
            appBundleID: appBundleID,
            appIdentifier: appProfile.appIdentifier,
            appSigned: appSigned,
            appexPresent: present,
            appexBundleID: appexBundleID,
            appexIdentifier: appexProfile.appIdentifier,
            appexSigned: appexSigned,
            appexProfilePresent: appexProfile.present,
            issues: issues,
            verdict: verdict
        )
    }

    var reportText: String {
        var lines: [String] = []
        lines.append("奇控小组件签名自检")
        lines.append("主 App Bundle ID：\(appBundleID)")
        lines.append("主 App _CodeSignature：\(appSigned ? "存在" : "缺失")")
        lines.append("主 App 描述文件标识：\(appIdentifier ?? "无")")
        lines.append("扩展是否存在：\(appexPresent ? "是" : "否")")
        lines.append("扩展 Bundle ID：\(appexBundleID ?? "无")")
        lines.append("扩展 _CodeSignature：\(appexSigned ? "存在" : "缺失")")
        lines.append("扩展描述文件：\(appexProfilePresent ? "存在" : "缺失")")
        lines.append("扩展描述文件标识：\(appexIdentifier ?? "无")")
        lines.append("问题：\(issues.isEmpty ? "无" : issues.joined(separator: "；"))")
        lines.append(verdict)
        return lines.joined(separator: "\n")
    }
}
