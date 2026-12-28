import AppKit
import Foundation

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(current: String)
    case updateAvailable(current: String, latest: String, downloadURL: URL)
    case noReleasePublished(current: String)
    case failed(String)
}

public enum UpdateChecker {
    public static let repoReleasesAPI = URL(string: "https://api.github.com/repos/AlaricReed0/auto-quit-scheduler/releases/latest")!
    public static let repoReleasesPage = URL(string: "https://github.com/AlaricReed0/auto-quit-scheduler/releases")!

    public static func normalizeVersion(_ raw: String) -> [Int] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let noPrefix = trimmed.hasPrefix("v") || trimmed.hasPrefix("V") ? String(trimmed.dropFirst()) : trimmed
        let core = noPrefix.split(separator: "-", maxSplits: 1).first.map(String.init) ?? noPrefix
        return core.split(separator: ".").map { Int($0) ?? 0 }
    }

    public static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let r = normalizeVersion(remote)
        let l = normalizeVersion(local)
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv {
                return rv > lv
            }
        }
        return false
    }

    public static func checkLatestRelease(
        currentVersion: String,
        completion: @escaping (UpdateCheckResult) -> Void
    ) {
        var request = URLRequest(url: repoReleasesAPI, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AutoQuitScheduler/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, response, error in
            let finish: (UpdateCheckResult) -> Void = { res in
                DispatchQueue.main.async { completion(res) }
            }

            if let error {
                finish(.failed("网络请求失败：\(error.localizedDescription)"))
                return
            }

            if let http = response as? HTTPURLResponse {
                if http.statusCode == 404 {
                    finish(.noReleasePublished(current: currentVersion))
                    return
                }
                guard (200...299).contains(http.statusCode) else {
                    finish(.failed("GitHub 返回状态码 \(http.statusCode)"))
                    return
                }
            }

            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tagName = json["tag_name"] as? String
            else {
                finish(.failed("无法解析 GitHub Release 信息"))
                return
            }

            let htmlURL = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? repoReleasesPage
            if isVersion(tagName, newerThan: currentVersion) {
                finish(.updateAvailable(current: currentVersion, latest: tagName, downloadURL: htmlURL))
            } else {
                finish(.upToDate(current: currentVersion))
            }
        }.resume()
    }
}
