//
//  CatalogUpdateService.swift
//  Credit Card Benefit Tracker
//
//  Lets the benefits catalog update WITHOUT an App Store release, using an
//  OVERLAY model: the hosted JSON only needs the cards/benefits you're
//  changing. Those overrides are layered on top of the bundled catalog.
//
//  How it works:
//    • The app ships with a bundled catalog (CreditCardCatalog.bundled).
//    • On launch, if the last successful fetch was > `refreshInterval` ago, we
//      fetch a versioned JSON overlay from `remoteCatalogURL` in the background.
//    • If it parses and its `version` is newer than what we have, we apply it
//      over the bundled catalog and cache the raw bytes on disk so the next
//      launch uses it immediately — even offline.
//    • Any network/parse failure is swallowed: the app keeps whatever catalog
//      it already had. Benefit data is PUBLIC and non-sensitive, so this never
//      touches the secure backend or any user data.
//
//  Overlay semantics (see catalog.sample.json):
//    • A card is matched to a bundled card by issuer+name.
//    • Card-level fields (annualFee, imageName, accentColor) override when
//      present; omit them to keep the bundled values.
//    • Each listed benefit is matched by name within that card:
//        – present + matched  → its listed fields replace the bundled ones
//          (omitted fields keep their bundled value),
//        – present + no match → added as a new benefit,
//        – "remove": true     → deletes that benefit.
//    • A card not in the bundled set is added as a brand-new card; a card with
//      "remove": true is deleted. Benefits you don't list are left untouched.
//
//  To go live: host a JSON overlay, set `remoteCatalogURL` below, and bump its
//  `version` integer each time you publish an update.
//

import Foundation

// MARK: - Remote overlay format

private struct RemoteCatalogFile: Decodable {
    let version: Int
    let cards: [RemoteCard]
}

private struct RemoteCard: Decodable {
    let name: String
    let issuer: String
    let annualFee: Double?
    let imageName: String?
    let accentColor: String?
    let benefits: [RemoteBenefit]?
    let remove: Bool?
}

private struct RemoteBenefit: Decodable {
    let name: String
    let description: String?
    let dollarAmount: Double?
    let period: String?        // BenefitPeriod raw value, e.g. "Monthly"
    let category: String?      // BenefitCategory raw value, e.g. "Travel"
    let remove: Bool?
}

final class CatalogUpdateService {
    static let shared = CatalogUpdateService()

    /// The active catalog (bundled with any remote overlay applied). Reads return
    /// a value-type copy, so background readers are safe; writes happen on the
    /// main thread after a successful fetch.
    private(set) var cards: [CatalogCard]

    // MARK: Configuration

    /// Hosted catalog overlay JSON. Leave nil to keep using the bundled catalog
    /// only. Set this to your CDN / Cloud Storage / GitHub-raw URL to go live.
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
        cards = CreditCardCatalog.bundled
        // Apply a cached remote overlay from disk if we have one.
        if let data = try? Data(contentsOf: cacheURL),
           let overlay = try? JSONDecoder().decode(RemoteCatalogFile.self, from: data) {
            cards = Self.apply(overlay, to: CreditCardCatalog.bundled)
        }
    }

    /// Call on launch. Fetches a newer overlay in the background if the last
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
            let overlay = try JSONDecoder().decode(RemoteCatalogFile.self, from: data)

            // Record the successful fetch even if the version isn't newer, so we
            // don't re-hit the network until the next interval.
            await MainActor.run {
                UserDefaults.standard.set(Date(), forKey: self.lastFetchKey)
            }

            let storedVersion = UserDefaults.standard.integer(forKey: versionKey)
            guard overlay.version > storedVersion else { return }

            let newCards = Self.apply(overlay, to: CreditCardCatalog.bundled)
            guard !newCards.isEmpty else { return }

            try? data.write(to: cacheURL, options: .atomic)
            await MainActor.run {
                self.cards = newCards
                UserDefaults.standard.set(overlay.version, forKey: self.versionKey)
            }
        } catch {
            // Keep the current catalog on any failure.
        }
    }

    // MARK: - Overlay application

    private static func derivedID(issuer: String, name: String) -> String {
        "\(issuer)_\(name)".lowercased().replacingOccurrences(of: " ", with: "_")
    }

    /// Layers the overlay's changes on top of the bundled catalog.
    private static func apply(_ overlay: RemoteCatalogFile, to bundled: [CatalogCard]) -> [CatalogCard] {
        var result = bundled

        for rc in overlay.cards {
            let id = derivedID(issuer: rc.issuer, name: rc.name)

            if let idx = result.firstIndex(where: { $0.id == id }) {
                if rc.remove == true { result.remove(at: idx); continue }
                let base = result[idx]
                result[idx] = CatalogCard(
                    name: base.name,
                    issuer: base.issuer,
                    annualFee: rc.annualFee ?? base.annualFee,
                    imageName: rc.imageName ?? base.imageName,
                    accentColor: rc.accentColor ?? base.accentColor,
                    benefits: mergeBenefits(base.benefits, overrides: rc.benefits ?? [])
                )
            } else if rc.remove != true {
                // Brand-new card.
                result.append(CatalogCard(
                    name: rc.name,
                    issuer: rc.issuer,
                    annualFee: rc.annualFee ?? 0,
                    imageName: rc.imageName ?? "",
                    accentColor: rc.accentColor ?? "#888888",
                    benefits: mergeBenefits([], overrides: rc.benefits ?? [])
                ))
            }
        }
        return result
    }

    /// Merges benefit overrides into a card's bundled benefits (match by name).
    private static func mergeBenefits(_ base: [CatalogBenefit], overrides: [RemoteBenefit]) -> [CatalogBenefit] {
        var result = base
        for ob in overrides {
            if let idx = result.firstIndex(where: { $0.name.caseInsensitiveCompare(ob.name) == .orderedSame }) {
                if ob.remove == true { result.remove(at: idx); continue }
                let existing = result[idx]
                result[idx] = CatalogBenefit(
                    id: existing.id,
                    name: existing.name,
                    description: ob.description ?? existing.description,
                    dollarAmount: ob.dollarAmount ?? existing.dollarAmount,
                    period: ob.period.flatMap { BenefitPeriod(rawValue: $0) } ?? existing.period,
                    category: ob.category.flatMap { BenefitCategory(rawValue: $0) } ?? existing.category
                )
            } else if ob.remove != true {
                result.append(CatalogBenefit(
                    name: ob.name,
                    description: ob.description ?? "",
                    dollarAmount: ob.dollarAmount ?? 0,
                    period: BenefitPeriod(rawValue: ob.period ?? "") ?? .annually,
                    category: BenefitCategory(rawValue: ob.category ?? "") ?? .miscellaneous
                ))
            }
        }
        return result
    }
}
