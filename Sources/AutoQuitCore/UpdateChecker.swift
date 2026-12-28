import AppKit
import Foundation

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(current: String)
    case updateAvailable(current: String, latest: String, downloadURL: URL)
    case noReleasePublished(current: String)
    case failed(String)
}

public enum UpdateChecker {
    public static let latestReleaseWebURL = URL(string: "https://github.com/AlaricReed0/auto-quit-scheduler/releases/latest")!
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

    /// Extracts the tag name from a redirected GitHub release URL like
    /// `https://github.com/user/repo/releases/tag/v1.2.3`.
    public static func extractTag(from finalURL: URL) -> String? {
        let components = finalURL.pathComponents
        guard let tagIdx = components.firstIndex(of: "tag"),
              tagIdx + 1 < components.count
        else { return nil }
        let tag = components[tagIdx + 1]
        return tag.isEmpty ? nil : tag
    }

    /// Uses `github.com/.../releases/latest` HTTP redirect instead of `api.github.com`
    /// so shared proxy/VPN IPs never hit GitHub's 60 req/hr unauthenticated API 403 rate limit.
    public static func checkLatestRelease(
        currentVersion: String,
        completion: @escaping (UpdateCheckResult) -> Void
    ) {
        var request = URLRequest(url: latestReleaseWebURL, timeoutInterval: 12)
        request.httpMethod = "HEAD"
        request.setValue("AutoQuitScheduler/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { _, response, error in
            let finish: (UpdateCheckResult) -> Void = { res in
                DispatchQueue.main.async { completion(res) }
            }

            if let error {
                finish(.failed("网络请求失败：\(error.localizedDescription)"))
                return
            }

            guard let http = response as? HTTPURLResponse else {
                finish(.failed("无效的网络响应"))
                return
            }

            if http.statusCode == 404 {
                finish(.noReleasePublished(current: currentVersion))
                return
            }

            guard (200...399).contains(http.statusCode), let finalURL = http.url else {
                finish(.failed("GitHub 返回状态码 \(http.statusCode)"))
                return
            }

            if let tagName = extractTag(from: finalURL) {
                if isVersion(tagName, newerThan: currentVersion) {
                    finish(.updateAvailable(current: currentVersion, latest: tagName, downloadURL: finalURL))
                } else {
                    finish(.upToDate(current: currentVersion))
                }
            } else {
                finish(.noReleasePublished(current: currentVersion))
            }
        }.resume()
    }
}
