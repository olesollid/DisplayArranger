//
//  UpdateChecker.swift
//  DisplayArranger
//
// Created by Ole Christian Sollid on 28/11/2026
//

import Foundation

struct AvailableUpdate: Equatable {
    let version: String
    let url: URL
}

/// Asks GitHub for the latest published release and reports it when it is newer than the running app
final class UpdateChecker {
    static let latestReleaseURL = URL(string: "https://api.github.com/repos/olesollid/DisplayArranger/releases/latest")!

    /// How long to wait between checks.
    private let minimumInterval: TimeInterval
    private let session: URLSession
    private var lastCheck: Date?
    private var isChecking = false

    ///  6 hours = 6 * 60 * 60 seconds
    init(minimumInterval: TimeInterval = 21600, session: URLSession = .shared) {
        self.minimumInterval = minimumInterval
        self.session = session
    }

    /// version of the running app
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Checks for an update unless checked recently. Calls `completion`
    /// on the main queue with the newer release or `nil` if  none.
    func checkIfNeeded(completion: @escaping (AvailableUpdate?) -> Void) {
        if isChecking { return }
        if let lastCheck, Date().timeIntervalSince(lastCheck) < minimumInterval { return }
        isChecking = true

        var request = URLRequest(url: Self.latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("DisplayArranger/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        session.dataTask(with: request) { [weak self] data, response, error in
            let result = Self.parse(data: data, response: response, error: error)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isChecking = false
                switch result {
                case .success(let release):
                    self.lastCheck = Date()
                    let update = release.flatMap { release -> AvailableUpdate? in
                        Self.isVersion(release.version, newerThan: Self.currentVersion) ? release : nil
                    }
                    if let update {
                        log("Update available: \(update.version)")
                    }
                    completion(update)
                case .failure(let message):
                    log("Update check failed: \(message)")
                }
            }
        }.resume()
    }

    private enum CheckResult {
        case success(AvailableUpdate?)
        case failure(String)
    }

    private struct Release: Decodable {
        let tag_name: String
        let html_url: URL
    }

    private static func parse(data: Data?, response: URLResponse?, error: Error?) -> CheckResult {
        if let error { return .failure(error.localizedDescription) }
        guard let http = response as? HTTPURLResponse else { return .failure("no response") }
        guard http.statusCode == 200, let data else { return .failure("HTTP \(http.statusCode)") }
        do {
            let release = try JSONDecoder().decode(Release.self, from: data)
            return .success(AvailableUpdate(version: normalized(release.tag_name), url: release.html_url))
        } catch {
            return .failure("could not decode release: \(error)")
        }
    }

    /// Remove 'v' prefix
    static func normalized(_ tag: String) -> String {
        tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
    }

    /// Compares dotted numeric versions (0.10.0 > 0.9.2)
    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        func components(_ version: String) -> [Int] {
            let core = normalized(version).split(whereSeparator: { $0 == "-" || $0 == "+" }).first ?? ""
            return core.split(separator: ".").map { Int($0) ?? 0 }
        }
        let lhs = components(candidate)
        let rhs = components(current)
        for index in 0..<max(lhs.count, rhs.count) {
            let a = index < lhs.count ? lhs[index] : 0
            let b = index < rhs.count ? rhs[index] : 0
            if a != b { return a > b }
        }
        return false
    }
}
