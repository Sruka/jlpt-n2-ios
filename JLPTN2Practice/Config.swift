// AppConfig.swift
// 全局常量：只改这里就能换题库地址。
// 注意：远程题库地址里的仓库名以最终创建的仓库为准，改下面这一处即可。

import Foundation
import UIKit

enum AppConfig {
    /// 远程题库地址（按序尝试）。
    /// 题库按周拆分：Questions/manifest.json 列出各周文件
    /// （如 "2026/11/week-2026-11-09.json"，见 docs/questions-schema.md），
    /// App 先拉 manifest，再并行拉各周文件合并。以后每天新增题目，
    /// 只需更新仓库里的当周文件（新一周开始时再加一个文件并更新 manifest），
    /// App 下次拉取时自动取到，无需重装。
    /// 第 1 个是 GitHub raw 直链；第 2 个是 jsDelivr 镜像，仅作回退——
    /// jsDelivr 有缓存延迟，新题推送后可能要等一段时间才可见；
    /// 如需固定版本，可把 @main 换成 tag 或 commit。
    static let remoteManifestURLStrings = [
        "https://raw.githubusercontent.com/Sruka/jlpt-n2-ios/main/Questions/manifest.json",
        "https://cdn.jsdelivr.net/gh/Sruka/jlpt-n2-ios@main/Questions/manifest.json",
    ]

    static var remoteManifestURLs: [URL] {
        remoteManifestURLStrings.compactMap(URL.init(string:))
    }

    /// 每周题库文件的地址：manifest 在 Questions/ 下，
    /// 文件路径（如 "2026/11/week-2026-11-09.json"）相对它解析。
    static func weeklyFileURL(relativePath: String, baseManifestURL: URL) -> URL? {
        baseManifestURL.deletingLastPathComponent().appendingPathComponent(relativePath)
    }

    /// 真题远程地址（按序尝试）：Questions/pastpapers.json，单文件，
    /// 30 场 2,202 题（2010-07 至 2025-07，笔试部分）。
    /// 第 1 个是 GitHub raw 直链；第 2 个是 jsDelivr 镜像，仅作回退——
    /// jsDelivr 有缓存延迟，新题推送后可能要等一段时间才可见。
    static let remotePastPapersURLStrings = [
        "https://raw.githubusercontent.com/Sruka/jlpt-n2-ios/main/Questions/pastpapers.json",
        "https://cdn.jsdelivr.net/gh/Sruka/jlpt-n2-ios@main/Questions/pastpapers.json",
    ]

    static var remotePastPapersURLs: [URL] {
        remotePastPapersURLStrings.compactMap(URL.init(string:))
    }

    /// GitHub 可达性探测地址：同步拉取失败时用它判断是不是 GitHub 访问问题。
    /// 轻量接口，GET 只返回一小段 JSON。
    static let githubProbeURLString = "https://api.github.com"

    // MARK: - Moji辞書跳转

    /// Moji辞書 App 的 URL scheme（与 App Store 上的应用名 MOJisho 一致）。
    /// 查词格式：mojisho://?search=<词>。
    static let mojiAppScheme = "mojisho"

    /// Moji辞書网页版搜索地址：https://www.mojidict.com/searchText/<词>。
    static let mojiWebSearchBaseURLString = "https://www.mojidict.com/searchText"

    /// 生成在 Moji辞書 App 内查词的 URL（未安装时由调用方改用网页版）。
    /// scheme 与网页地址格式来自公开的词典跳转配置（Anki 用户配置），
    /// 未在真机上验证过，首次使用请在手机上确认。
    static func mojiAppSearchURL(for word: String) -> URL? {
        let encoded = word.addingPercentEncoding(withAllowedCharacters: mojiQueryAllowed) ?? ""
        return URL(string: "\(mojiAppScheme)://?search=\(encoded)")
    }

    /// 生成 Moji辞書网页版搜索 URL（Safari 打开）。
    static func mojiWebSearchURL(for word: String) -> URL? {
        let encoded = word.addingPercentEncoding(withAllowedCharacters: mojiPathAllowed) ?? ""
        return URL(string: "\(mojiWebSearchBaseURLString)/\(encoded)")
    }

    /// 在 Moji辞書中打开一个词：先尝试已安装的 Moji辞書 App，
    /// 未安装则用 Safari 打开 Moji 网页版搜索。
    /// 查词卡片失败 / 未找到时的回落、卡片内「在 Moji 打开」都走这里。
    /// 返回是否成功发起了打开（App 或网页）；都打不开时返回 false，
    /// 调用方据此在卡片里显示错误，而不是静默失败。
    @discardableResult
    static func openWordInMoji(_ word: String) -> Bool {
        if let appURL = mojiAppSearchURL(for: word),
           UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL, options: [:], completionHandler: nil)
            return true
        }
        if let webURL = mojiWebSearchURL(for: word) {
            UIApplication.shared.open(webURL, options: [:], completionHandler: nil)
            return true
        }
        return false
    }

    // MARK: - Moji辞書 API（弹窗卡片用）

    /// Moji Parse 接口地址。
    static let mojiAPIBaseURLString = "https://api.mojidict.com/parse/functions"

    /// Moji 接口的 Application Id：Moji 自己开源插件代码里公开的值，不是用户凭证。
    static let mojiAPIApplicationId = "E62VyFVLMiW7kvbtVq3p"

    /// 查询参数值用的编码集：去掉 ? & = +，避免截断参数。
    private static let mojiQueryAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "?&=+")
        return set
    }()

    /// 路径段用的编码集：去掉 / ? #，避免破坏路径。
    private static let mojiPathAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#")
        return set
    }()

    /// 远程题库在本地的缓存文件名（Application Support 目录）。
    static let remoteCacheFileName = "questions-remote.json"

    /// 远程真题在本地的缓存文件名（与每日题库分开存）。
    static let pastPapersCacheFileName = "pastpapers-remote.json"

    /// App 内显示用的日期格式（zh_CN）。
    static let displayDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日 EEEE"
        return f
    }()

    /// setDate（yyyy-MM-dd）解析 / 格式化，共用一个 formatter。
    static let setDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current                         // 本地时区：与“今天”的本地日历一致
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
