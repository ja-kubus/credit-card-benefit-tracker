//
//  CatalogUpdateService.swift
//  Credit Card Benefit Tracker
//
//  Lets the benefits catalog update WITHOUT an App Store release.
//
//  How it works:
//    • The app ships with a bundled catalog (CreditCardCatalog.bundled).
//    • On launch, if the last successful fetch was > `refreshInterval` ago, we
//      fetch a versioned JSON file from `remoteCatalogURL` in the background.
//    • If that file parses and its `version` is newer than what we have, we
//      swap it in (in memory) and cache the raw bytes on disk so the next
//      launch uses it immediately — even offline.
//    • Any network/parse failure is swallowed: the app keeps using whatever
//      catalog it already had (cached remote, else bundled). Benefit data is
//      PUBLIC and non-sensitive, so this never touches the secure backend or
//      any user data.
//
//  To go live: host a JSON file matching `BenefitsCatalog.sample.json` on a CDN,
//  Cloud Storage bucket, or a GitHub raw URL, and set `remoteCatalogURL` below.
//  Bump its `version` integer each time you publish an update.
//

import Foundation

/// Decodes the remote catalog file and maps it onto the app's domain types.
/// Kept separate from CatalogCard/CatalogBenefit so the remote format is
/// explicit and the domain types stay free of networking concerns.
private struct RemoteCatalogFile: Decodable {
    let version: Int
    let cards: [RemoteCard]

    struct RemoteCard: Decodable {
        let name: String
        let issuer: String
        let annualFee: Double
        let imageName: String
        let accentColor: String
        let benefits: [RemoteBenefit]

        func toCatalogCard() -> CatalogCard {
            CatalogCard(
                name: name,
                issuer: issuer,
                annualFee: annualFee,
                imageName: imageName,
                accentColor: accentColor,
                benefits: benefits.map { $0.toCatalogBenefit() }
            )
        }
    }

    struct RemoteBenefit: Decodable {
        let name: String
        let description: String
        let dollarAmount: Double
        let period: String        // BenefitPeriod raw value, e.g. "Monthly"
        let category: String?     // BenefitCategory raw value, e.g. "Travel"

        func toCatalogBenefit() -> CatalogBenefit {
            CatalogBenefit(
                name: name,
                description: description,
                dollarAmount: dollarAmount,
                period: BenefitPeriod(rawValue: period) ?? .annually,
                category: BenefitCategory(rawValue: category ?? "") ?? .miscellaneous
            )
        }
    }
}

final class CatalogUpdateService {
    static let shared = CatalogUpdateService()

    /// The active catalog. Reads return a value-type copy, so background readers
    /// are safe; writes happen on the main thread after a successful fetch.
    private(set) var cards: [CatalogCard]

    // MARK: Configuration

    /// Hosted catalog JSON. Leave nil to keep using the bundled catalog only.
    /// Set this to your CDN / Cloud Storage / GitHub-raw URL to go live.
    static let remoteCatalogURL: URL? = nil
    // Example once hosted:
    // static let remoteCatalogURL = URL(string: "https://raw.githubusercontent.com/ja-kubus/credit-card-benefit-tracker/main/catalog.json")

    private let refreshInterval: TimeInterval = 30 * 24 * 60 * 60   // ~monthly
    private let versionKey = "catalogRemoteVersion"
    private let lastFetchKey = "catalogLastFetchDate"

    private let cacheURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("remote_catalog.json")
    }()

    private init() {
        // Start from the bundled catalog, then override with a cached remote
        // copy if we have one on disk.
        cards = CreditCardCatalog.bundled
        if let data = try? Data(contentsOf: cacheURL),
           let remote = try? JSONDecoder().decode(RemoteCatalogFile.self, from: data) {
            cards = remote.cards.map { $0.toCatalogCard() }
        }
    }

    /// Call on launch. Fetches a newer catalog in the background if the last
    /// successful fetch is older than `refreshInterval`. No-op when no remote
    /// URL is configured.
    func refreshIfNeeded() {
        guard let url = Self.remoteCatalogURL else { return }
        if let last = UserDefaults.standard.object(forKey: lastFetchKey) as? Date,
           Date().timeIntervalSince(last) < refreshInterval {
            return
        }
        Task.detached(priority: .utility) { [weak self] in
            await self?.fetch(from: url)
        }
    }

    private func fetch(from url: URL) async {
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return }
            let remote = try JSONDecoder().decode(RemoteCatalogFile.self, from: data)

            // Record the successful fetch even if the version isn't newer, so we
            // don't re-hit the network until the next interval.
            await MainActor.run {
                UserDefaults.standard.set(Date(), forKey: self.lastFetchKey)
            }

            let storedVersion = UserDefaults.standard.integer(forKey: versionKey)
            guard remote.version > storedVersion else { return }

            let newCards = remote.cards.map { $0.toCatalogCard() }
            guard !newCards.isEmpty else { return }

            try? data.write(to: cacheURL, options: .atomic)
            await MainActor.run {
                self.cards = newCards
                UserDefaults.standard.set(remote.version, forKey: self.versionKey)
            }
        } catch {
            // Keep the current catalog on any failure.
        }
    }
}
