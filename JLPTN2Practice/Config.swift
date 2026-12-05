// AppConfig.swift
// 全局常量：只改这里就能换题库地址 / 轮换基准日。
// 注意：远程题库地址里的仓库名以最终创建的仓库为准，改下面这一处即可。

import Foundation

enum AppConfig {
    /// 远程题库地址（GitHub raw 直链）。
    /// 题库文件在仓库里的位置固定为 Questions/questions.json；
    /// 以后每天新增题目，只需更新仓库里的这个文件，App 下次启动有网时自动取到，无需重装。
    static let remoteQuestionsURLString =
        "https://raw.githubusercontent.com/runatsu/jlpt-n2-ios/main/Questions/questions.json"

    static var remoteQuestionsURL: URL? { URL(string: remoteQuestionsURLString) }

    /// 每日轮换的基准日：2026-11-08 是题库第一套的 setDate。
    /// 今日套数下标 = 距基准日天数 mod 当前题库套数。
    static let baseSetDateString = "2026-11-08"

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
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
