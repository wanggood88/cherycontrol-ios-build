import Foundation
import Security

/// 读取主 App 与内嵌小组件扩展（PlugIns/CheryWidgets.appex）的代码签名状态。
/// 自签安装时，若扩展漏签、签名无效或与主 App 的 Team / Bundle ID 前缀不一致，
/// 系统不会注册该小组件，长按图标或组件库都不会出现「奇瑞车控」。
struct WidgetExtensionDiagnostics {
    let appBundleID: String
    let appIdentifier: String?
    let appSigned: Bool
    let appexPresent: Bool
    let appexBundleID: String?
    let appexIdentifier: String?
    let appexSigned: Bool
    let appexExecutableSigned: Bool
    let issues: [String]
    let verdict: String

    var isHealthy: Bool { issues.isEmpty }

    /// "TEAMID.cn.local.CheryControl" -> "TEAMID"
    private static func teamPrefix(_ identifier: String?) -> String? {
        guard let identifier, !identifier.isEmpty, let dot = identifier.firstIndex(of: ".") else { return nil }
        let prefix = String(identifier[..<dot])
        return prefix.isEmpty ? nil : prefix
    }

    private static func signatureInfo(of url: URL) -> (signed: Bool, identifier: String?, appIdentifier: String?) {
        var code: SecStaticCode?
        let create = SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(rawValue: 0), &code)
        guard create == errSecSuccess, let code else { return (false, nil, nil) }
        let validity = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: 0), nil)
        var info: CFDictionary?
        let infoStatus = SecCodeCopySigningInformation(code, SecCSFlags(rawValue: 2), &info)
        guard infoStatus == errSecSuccess, let info else { return (validity == errSecSuccess, nil, nil) }
        let dict = (info as NSDictionary) as? [String: Any] ?? [:]
        let identifier = dict["identifier"] as? String
        let entitlements = (dict["entitlements-dict"] as? NSDictionary) as? [String: Any]
        let appIdentifier = entitlements?["application-identifier"] as? String
        return (validity == errSecSuccess, identifier, appIdentifier)
    }

    static func current() -> WidgetExtensionDiagnostics {
        let appBundleID = Bundle.main.bundleIdentifier ?? "未知"
        let appURL = Bundle.main.bundleURL
        let appInfo = signatureInfo(of: appURL)

        let appexURL = appURL.appendingPathComponent("PlugIns/CheryWidgets.appex")
        let present = FileManager.default.fileExists(atPath: appexURL.path)
        let appexBundle = present ? Bundle(url: appexURL) : nil
        let appexBundleID = appexBundle?.bundleIdentifier
        let appexExecutable = appexBundle?.executableURL ?? appexURL.appendingPathComponent("CheryWidgets")
        let emptyInfo: (signed: Bool, identifier: String?, appIdentifier: String?) = (false, nil, nil)
        let appexInfo = present ? signatureInfo(of: appexURL) : emptyInfo
        let execInfo = present ? signatureInfo(of: appexExecutable) : emptyInfo

        var issues: [String] = []
        if !present {
            issues.append("安装包内缺少 PlugIns/CheryWidgets.appex")
        } else {
            if !appexInfo.signed { issues.append("扩展签名缺失或校验失败（自签时漏签扩展）") }
            if !execInfo.signed { issues.append("扩展可执行文件签名缺失或校验失败") }
            if appexInfo.appIdentifier == nil { issues.append("扩展签名不含 application-identifier（描述文件未覆盖扩展）") }
            if let appexID = appexBundleID, !appexID.hasPrefix(appBundleID + ".") {
                issues.append("扩展 Bundle ID（\(appexID)）不是主 App 的前缀子标识")
            }
            if let appTeam = teamPrefix(appInfo.appIdentifier), let extTeam = teamPrefix(appexInfo.appIdentifier), appTeam != extTeam {
                issues.append("主 App 与扩展的签名 Team 前缀不一致（\(appTeam) / \(extTeam)）")
            }
            if appexBundleID == nil { issues.append("无法读取扩展 Bundle ID") }
        }

        let verdict: String
        if issues.isEmpty {
            verdict = "签名与标识检查通过。若桌面仍不显示组件，请先在系统组件库搜索「奇瑞车控」确认是否被系统收录；完全退出并重装、重启手机后再试。"
        } else {
            verdict = "签名检查未通过：系统可能不会注册该小组件。建议在签名工具中确认同时签名了主 App 与 CheryWidgets.appex，并使用支持扩展 Bundle ID 的证书/描述文件重新安装。"
        }

        return WidgetExtensionDiagnostics(
            appBundleID: appBundleID,
            appIdentifier: appInfo.appIdentifier,
            appSigned: appInfo.signed,
            appexPresent: present,
            appexBundleID: appexBundleID,
            appexIdentifier: appexInfo.appIdentifier,
            appexSigned: appexInfo.signed,
            appexExecutableSigned: execInfo.signed,
            issues: issues,
            verdict: verdict
        )
    }

    var reportText: String {
        var lines: [String] = []
        lines.append("奇控小组件签名自检")
        lines.append("主 App Bundle ID：\(appBundleID)")
        lines.append("主 App 签名有效：\(appSigned ? "是" : "否")")
        lines.append("主 App application-identifier：\(appIdentifier ?? "无")")
        lines.append("扩展是否存在：\(appexPresent ? "是" : "否")")
        lines.append("扩展 Bundle ID：\(appexBundleID ?? "无")")
        lines.append("扩展签名有效：\(appexSigned ? "是" : "否")")
        lines.append("扩展可执行文件签名有效：\(appexExecutableSigned ? "是" : "否")")
        lines.append("扩展 application-identifier：\(appexIdentifier ?? "无")")
        lines.append("问题：\(issues.isEmpty ? "无" : issues.joined(separator: "；"))")
        lines.append(verdict)
        return lines.joined(separator: "\n")
    }
}
