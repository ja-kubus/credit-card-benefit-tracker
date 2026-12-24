//
//  RecommendationsView.swift
//  Credit Card Benefit Tracker
//
//  Created by Jacob Michalik on 4/20/26.
//

import SwiftUI
import SwiftData

// MARK: - Spending Category

enum SpendingCategory: String, CaseIterable {
    case dining = "Dining"
    case groceries = "Groceries"
    case airlines = "Airlines"
    case hotels = "Hotels"
    case carRentals = "Car Rentals"
    case gas = "Gas Stations"
    case transit = "Transit"
    case streaming = "Streaming"
    case drugstores = "Drugstores"
    case other = "All Other"

    var systemImage: String {
        switch self {
        case .dining:     return "fork.knife"
        case .groceries:  return "cart.fill"
        case .airlines:   return "airplane"
        case .hotels:     return "bed.double.fill"
        case .carRentals: return "car.fill"
        case .gas:        return "fuelpump.fill"
        case .transit:    return "bus.fill"
        case .streaming:  return "play.tv.fill"
        case .drugstores: return "cross.vial.fill"
        case .other:      return "sparkles"
        }
    }
}

// MARK: - Card Recommendation Engine

struct CardRecommendationEngine {

    // Maps cardID -> (program display name, cents per point)
    static let programs: [String: (name: String, cpp: Double)] = [
        "american_express_platinum_card":                         ("Amex MR", 2.0),
        "american_express_gold_card":                             ("Amex MR", 2.0),
        "american_express_green_card":                            ("Amex MR", 2.0),
        "american_express_blue_cash_preferred":                   ("Cash Back", 1.0),
        "american_express_hilton_honors_aspire_card":             ("Hilton Honors", 0.5),
        "american_express_hilton_honors_surpass_card":            ("Hilton Honors", 0.5),
        "american_express_hilton_honors_card":                    ("Hilton Honors", 0.5),
        "chase_sapphire_reserve":                                 ("Chase UR", 2.0),
        "chase_sapphire_preferred":                               ("Chase UR", 2.0),
        "chase_freedom_unlimited":                                ("Cash Back", 1.0),
        "chase_freedom_flex":                                     ("Cash Back", 1.0),
        "chase_amazon_prime_visa":                                ("Cash Back", 1.0),
        "capital_one_venture_x":                                  ("Capital One Miles", 1.7),
        "capital_one_venture":                                    ("Capital One Miles", 1.7),
        "capital_one_savorone":                                   ("Cash Back", 1.0),
        "citi_strata_premier":                                    ("Citi ThankYou", 1.7),
        "citi_double_cash":                                       ("Cash Back", 1.0),
        "citi_custom_cash":                                       ("Cash Back", 1.0),
        "citi_aadvantage_platinum_select": ("AAdvantage", 1.5),
        "citi_aadvantage_mileup":                    ("AAdvantage", 1.5),
        "discover_it_cash_back":                                  ("Cash Back", 1.0),
        "wells_fargo_autograph_journey":                                   ("Wells Fargo Points", 1.0),
        "bank_of_america_premium_rewards_elite":                              ("Cash Back", 1.0),
        "u.s._bank_altitude_reserve":                                   ("US Bank Points", 1.5),
        "chase_united_explorer":                                  ("United MileagePlus", 1.3),
        "chase_united_quest":                                     ("United MileagePlus", 1.3),
        "chase_united_gateway":                                   ("United MileagePlus", 1.3),
        "chase_united_club":                                      ("United MileagePlus", 1.3),
        "chase_southwest_rapid_rewards_plus":                     ("Southwest Rapid Rewards", 1.5),
        "chase_southwest_rapid_rewards_priority":                 ("Southwest Rapid Rewards", 1.5),
        "chase_southwest_rapid_rewards_premier":                  ("Southwest Rapid Rewards", 1.5),
        "chase_ihg_one_rewards_premier":                          ("IHG One Rewards", 0.5),
        "chase_ihg_one_rewards_traveler":                         ("IHG One Rewards", 0.5),
        "chase_world_of_hyatt":                                   ("Hyatt", 1.7),
        "chase_disney_inspire_visa":                              ("Disney Dollars", 1.0),
        "chase_disney_premier_visa":                              ("Disney Dollars", 1.0),
        "chase_disney_visa":                                      ("Disney Dollars", 1.0),
    ]

    // Maps cardID -> category multipliers
    static let rates: [String: [SpendingCategory: Double]] = [
        "american_express_platinum_card": [
            .airlines: 5, .hotels: 5, .other: 1
        ],
        "american_express_gold_card": [
            .dining: 4, .groceries: 4, .airlines: 3, .other: 1
        ],
        "american_express_green_card": [
            .dining: 3, .airlines: 3, .hotels: 3, .transit: 3, .other: 1
        ],
        "american_express_blue_cash_preferred": [
            .groceries: 6, .streaming: 6, .gas: 3, .transit: 3, .other: 1
        ],
        "american_express_hilton_honors_aspire_card": [
            .hotels: 14, .airlines: 7, .carRentals: 7, .other: 3
        ],
        "american_express_hilton_honors_surpass_card": [
            .hotels: 12, .dining: 6, .groceries: 6, .gas: 6, .other: 3
        ],
        "american_express_hilton_honors_card": [
            .hotels: 7, .dining: 5, .groceries: 5, .gas: 5, .other: 3
        ],
        "chase_sapphire_reserve": [
            // Portal (Chase Travel) rates for travel; direct rates live in nonPortalRates.
            // (2026 refresh removed the former 3x transit category.)
            .airlines: 8, .hotels: 8, .dining: 3, .other: 1
        ],
        "chase_sapphire_preferred": [
            // 5x travel via Chase Travel (portal); 2x on direct travel (nonPortalRates).
            .dining: 3, .gas: 3, .airlines: 5, .hotels: 5, .other: 1
        ],
        "chase_freedom_unlimited": [
            .airlines: 5, .dining: 3, .drugstores: 3, .other: 1.5
        ],
        "chase_freedom_flex": [
            .airlines: 5, .dining: 3, .drugstores: 3, .other: 1
        ],
        "chase_amazon_prime_visa": [
            .groceries: 5, .gas: 2, .dining: 2, .transit: 2, .other: 1
        ],
        "capital_one_venture_x": [
            .hotels: 10, .carRentals: 10, .airlines: 5, .other: 2
        ],
        "capital_one_venture": [
            .hotels: 5, .carRentals: 5, .other: 2
        ],
        "capital_one_savorone": [
            .dining: 3, .groceries: 3, .streaming: 3, .other: 1
        ],
        "citi_strata_premier": [
            .hotels: 10, .carRentals: 10, .airlines: 3, .dining: 3, .groceries: 3, .gas: 3, .other: 1
        ],
        "citi_double_cash": [
            .other: 2
        ],
        "citi_custom_cash": [
            .dining: 5, .other: 1
        ],
        "citi_aadvantage_platinum_select": [
            .dining: 2, .gas: 2, .other: 1
        ],
        "citi_aadvantage_mileup": [
            .groceries: 2, .other: 1
        ],
        "discover_it_cash_back": [
            .other: 1
        ],
        "wells_fargo_autograph_journey": [
            .hotels: 5, .airlines: 4, .dining: 3, .gas: 3, .transit: 3, .streaming: 3, .other: 1
        ],
        "bank_of_america_premium_rewards_elite": [
            .airlines: 2, .hotels: 2, .dining: 2, .other: 1.5
        ],
        "u.s._bank_altitude_reserve": [
            .hotels: 5, .carRentals: 5, .airlines: 5, .other: 1
        ],
        "chase_united_explorer": [
            .airlines: 2, .dining: 2, .hotels: 2, .other: 1
        ],
        "chase_united_quest": [
            .airlines: 3, .dining: 2, .hotels: 2, .transit: 2, .streaming: 2, .other: 1
        ],
        "chase_united_gateway": [
            .airlines: 2, .gas: 2, .transit: 2, .other: 1
        ],
        "chase_united_club": [
            .airlines: 4, .dining: 2, .hotels: 2, .other: 1
        ],
        "chase_southwest_rapid_rewards_plus": [
            .other: 1
        ],
        "chase_southwest_rapid_rewards_priority": [
            .dining: 2, .gas: 2, .other: 1
        ],
        "chase_southwest_rapid_rewards_premier": [
            .transit: 2, .other: 1
        ],
        "chase_ihg_one_rewards_premier": [
            .hotels: 10, .airlines: 5, .gas: 5, .dining: 5, .other: 3
        ],
        "chase_ihg_one_rewards_traveler": [
            .hotels: 5, .airlines: 2, .gas: 2, .dining: 2, .other: 1
        ],
        "chase_world_of_hyatt": [
            .hotels: 4, .transit: 2, .other: 1
        ],
        "chase_disney_inspire_visa": [
            .streaming: 10, .gas: 3, .dining: 2, .groceries: 2, .other: 1
        ],
        "chase_disney_premier_visa": [
            .streaming: 5, .airlines: 2, .other: 1
        ],
        "chase_disney_visa": [
            .streaming: 3, .other: 1
        ],
    ]

    // Portal caveats: cardID + category -> note shown beneath the top recommendation
    // Only populated when the elevated rate requires booking through a specific portal
    static let portalNotes: [String: [SpendingCategory: String]] = [
        "american_express_platinum_card": [
            .airlines: "5x on flights booked through Amex Travel or directly with airlines",
            .hotels:   "5x on hotels booked through Amex Travel"
        ],
        "american_express_gold_card": [
            .airlines: "3x on flights booked directly with airlines or through Amex Travel"
        ],
        "chase_sapphire_reserve": [
            .airlines: "8x through Chase Travel · 4x booked direct with the airline",
            .hotels:   "8x through Chase Travel · 4x booked direct with the hotel"
        ],
        "chase_sapphire_preferred": [
            .airlines: "5x through Chase Travel · 2x booked direct",
            .hotels:   "5x through Chase Travel · 2x booked direct"
        ],
        "chase_freedom_unlimited": [
            .airlines: "5x on travel purchased through Chase Travel"
        ],
        "chase_freedom_flex": [
            .airlines: "5x on travel purchased through Chase Travel"
        ],
        "capital_one_venture_x": [
            .hotels:   "10x on hotels booked through Capital One Travel",
            .carRentals: "10x on car rentals booked through Capital One Travel",
            .airlines: "5x on flights booked through Capital One Travel"
        ],
        "capital_one_venture": [
            .hotels:   "5x on hotels & rental cars booked through Capital One Travel"
        ],
        "citi_strata_premier": [
            .hotels:   "10x on hotels booked through CitiTravel.com",
            .carRentals: "10x on car rentals booked through CitiTravel.com"
        ],
        "u.s._bank_altitude_reserve": [
            .hotels:   "5x on hotels, airlines, and car rentals via the Rewards Center Travel portal",
            .airlines: "5x on hotels, airlines, and car rentals via the Rewards Center Travel portal",
            .carRentals: "5x on hotels, airlines, and car rentals via the Rewards Center Travel portal"
        ],
        "chase_ihg_one_rewards_premier": [
            .hotels: "10x on IHG hotel stays booked through IHG.com or the IHG app"
        ],
        "chase_ihg_one_rewards_traveler": [
            .hotels: "5x on IHG hotel stays booked through IHG.com or the IHG app"
        ],
        "chase_world_of_hyatt": [
            .hotels: "4x on Hyatt hotel stays (must be a Hyatt property)"
        ],
        "american_express_hilton_honors_aspire_card": [
            .hotels: "14x at Hilton properties worldwide"
        ],
        "american_express_hilton_honors_surpass_card": [
            .hotels: "12x at Hilton properties worldwide"
        ],
        "american_express_hilton_honors_card": [
            .hotels: "7x at Hilton properties worldwide"
        ],
        "chase_united_explorer": [
            .airlines: "2x on United purchases"
        ],
        "chase_united_quest": [
            .airlines: "3x on United purchases"
        ],
        "chase_united_gateway": [
            .airlines: "2x on United purchases"
        ],
        "chase_united_club": [
            .airlines: "4x on United purchases"
        ],
        "chase_disney_inspire_visa": [
            .streaming: "10x on Disney purchases"
        ],
    ]

    // Non-portal (direct booking) fallback rates.
    // Only populated for (cardID, category) pairs that have a portalNote — i.e. where the
    // elevated rate is portal-gated. When portals are excluded, these direct-booking
    // multipliers are used instead. Cards that earn their rate directly are NOT listed here.
    static let nonPortalRates: [String: [SpendingCategory: Double]] = [
        "chase_sapphire_reserve": [
            // Booked direct with the airline/hotel (not via Chase Travel): 4x.
            .hotels: 4, .airlines: 4
        ],
        "chase_sapphire_preferred": [
            // Direct travel earns 2x.
            .hotels: 2, .airlines: 2
        ],
        "capital_one_venture_x": [
            .hotels: 2, .carRentals: 2, .airlines: 2
        ],
        "capital_one_venture": [
            .hotels: 2, .carRentals: 2
        ],
        "citi_strata_premier": [
            .hotels: 3, .carRentals: 3
        ],
        "chase_freedom_unlimited": [
            .airlines: 1.5
        ],
        "chase_freedom_flex": [
            .airlines: 1
        ],
        "american_express_platinum_card": [
            // Airlines is earned directly with the airline (not truly portal-gated) → keep 5x
            .airlines: 5, .hotels: 1
        ],
        "american_express_gold_card": [
            .airlines: 3
        ],
        "u.s._bank_altitude_reserve": [
            .hotels: 1, .airlines: 1, .carRentals: 1
        ],
    ]

    // MARK: - Points Valuation

    /// Whether a program pays exact cash back (value is face value, no range).
    static func isCashBack(_ programName: String) -> Bool {
        programName == "Cash Back"
    }

    /// A rewards program's realistic per-point value range in cents. Cash back is
    /// exact (1¢ floor = target). Points programs carry a range: redeem well and
    /// you approach `target` (the program's typical/aspirational value we use for
    /// the headline rate); redeem poorly — cash out, merchandise, gift cards — and
    /// you fall toward `low`, which for many programs dips below 1¢. The floor is a
    /// conservative estimate, not a guarantee, and is surfaced only alongside an
    /// asterisk/explanation so the headline rate is never read as a promise.
    static func cppRange(programName: String, target: Double) -> (low: Double, target: Double) {
        if isCashBack(programName) { return (1.0, 1.0) }
        // Round the floor to one decimal cent for display.
        func floor(_ factor: Double) -> Double { (target * factor * 10).rounded() / 10 }
        // Hotel loyalty points are worth the least and swing the most.
        if target <= 0.8 { return (floor(0.6), target) }   // e.g. Hilton 0.5 → 0.3–0.5
        // Transferable bank points & airline miles: a poor redemption can dip below 1¢.
        return (floor(0.5), target)                        // e.g. Amex 2.0 → 1.0–2.0
    }

    /// The program (name + target cpp) backing a card, if any.
    static func program(for card: UserCard) -> (name: String, cpp: Double)? {
        programs[card.catalogCardID]
    }

    // MARK: - Best Cards Logic

    struct CardResult {
        let card: UserCard
        let multiplier: Double
        let effectiveReturnPct: Double
        let programName: String
        let cpp: Double
        let portalNote: String?
        /// Set when this card's rate is lifted by an active rotating quarterly
        /// bonus (e.g. Freedom Flex / Discover it this quarter).
        var rotatingNote: String? = nil
    }

    static func bestCards(
        for category: SpendingCategory,
        from userCards: [UserCard],
        excludePortal: Bool = false
    ) -> [CardResult] {
        var results: [CardResult] = []

        for card in userCards {
            let cardID = card.catalogCardID
            guard let program = programs[cardID] else { continue }

            let cardRates = rates[cardID] ?? [:]
            var portalNote = portalNotes[cardID]?[category]

            var multiplier: Double
            if excludePortal, portalNote != nil {
                // This card's elevated rate for this category is portal-gated.
                // Use the direct-booking (non-portal) rate instead, falling back to .other.
                multiplier = nonPortalRates[cardID]?[category]
                    ?? cardRates[SpendingCategory.other]
                    ?? 1.0
                portalNote = nil
            } else {
                multiplier = cardRates[category] ?? cardRates[SpendingCategory.other] ?? 1.0
            }

            // Rotating quarterly bonus (Freedom Flex, Discover it): Chase/Discover
            // ADD the rotating bonus on top of the standing category rate (both
            // share the same 1% base), rather than paying the higher of the two.
            // The bonus is (5% − 1% base) = +4 points over the card's base rate:
            // dining 3% → 7%, Chase Travel 5% → 9%, a plain 1% category → 5%.
            var rotatingNote: String? = nil
            if RotatingCategoryCatalog.isBoosted(cardID: cardID, category: category) {
                multiplier += RotatingCategoryCatalog.bonusOverBase
                rotatingNote = RotatingCategoryCatalog.boostNote()
            }

            let effectiveReturnPct = multiplier * program.cpp / 100.0

            results.append(CardResult(
                card: card,
                multiplier: multiplier,
                effectiveReturnPct: effectiveReturnPct,
                programName: program.name,
                cpp: program.cpp,
                portalNote: portalNote,
                rotatingNote: rotatingNote
            ))
        }

        return results.sorted { $0.effectiveReturnPct > $1.effectiveReturnPct }
    }
}

// MARK: - Recommendations View

struct RecommendationsView: View {
    @Query private var userCards: [UserCard]
    @State private var excludePortalRates = false
    @State private var cardTypeFilter: CardTypeFilter = .all
    // Tapping a category tile opens its full ranking (winner + runner-ups).
    @State private var detailSelection: CategorySelection?

    enum CardTypeFilter: String, CaseIterable, Identifiable {
        case all = "All cards"
        case points = "Points cards"
        case cashBack = "Cash back cards"
        var id: String { rawValue }
    }

    /// Cards narrowed to the selected type (points vs cash back).
    private var filteredCards: [UserCard] {
        switch cardTypeFilter {
        case .all: return userCards
        case .points: return userCards.filter { !isCashBackCard($0) }
        case .cashBack: return userCards.filter { isCashBackCard($0) }
        }
    }

    private func isCashBackCard(_ card: UserCard) -> Bool {
        CardRecommendationEngine.isCashBack(CardRecommendationEngine.program(for: card)?.name ?? "")
    }

    var body: some View {
        NavigationStack {
            Group {
                if userCards.isEmpty {
                    ContentUnavailableView(
                        "No Cards in Wallet",
                        systemImage: "creditcard.slash",
                        description: Text("Add credit cards to your wallet to see which card gives the best return for each spending category.")
                    )
                } else {
                    cardList
                }
            }
            .navigationTitle("Best Card")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Card type", selection: $cardTypeFilter) {
                            ForEach(CardTypeFilter.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        Image(systemName: cardTypeFilter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.appCoral)
                    }
                }
            }
        }
    }

    private var cardList: some View {
        ScrollView {
            VStack(spacing: 16) {
                Toggle(isOn: $excludePortalRates) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Exclude restricted rates")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Text("Hide rates that need a travel portal or specific loyalty program.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Color.appCoral)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))

                if filteredCards.isEmpty {
                    ContentUnavailableView(
                        cardTypeFilter == .points ? "No Points Cards" : "No Cash Back Cards",
                        systemImage: "creditcard",
                        description: Text("None of your cards match this filter. Change the filter to see recommendations.")
                    )
                    .padding(.top, 24)
                } else {
                    // Two category tiles per row (square-ish) instead of one
                    // full-width section each.
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(SpendingCategory.allCases, id: \.self) { category in
                            let results = CardRecommendationEngine.bestCards(for: category, from: filteredCards, excludePortal: excludePortalRates)
                            if !results.isEmpty {
                                categoryTile(for: category, results: results)
                            }
                        }
                    }
                }

                Text("\(Image(systemName: "asterisk")) Points cards show the return at the program's target redemption value (e.g. 2¢/pt). Actual value varies — redeemed poorly, some points are worth less than 1¢. Tap a category for the full range. Cash back values are exact.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .sheet(item: $detailSelection) { sel in
            CategoryRankingSheet(
                category: sel.category,
                results: CardRecommendationEngine.bestCards(for: sel.category, from: filteredCards, excludePortal: excludePortalRates),
                multiplierText: multiplierString
            )
        }
    }

    private func categoryTile(for category: SpendingCategory, results: [CardRecommendationEngine.CardResult]) -> some View {
        let top = results[0]
        let extra = max(0, results.count - 1)
        return Button {
            detailSelection = CategorySelection(category: category)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: category.systemImage)
                        .foregroundStyle(Color.appCoral)
                    Text(category.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 4)

                Text(top.card.name)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(alignment: .firstTextBaseline) {
                    let topIsCashBack = CardRecommendationEngine.isCashBack(top.programName)
                    Text(multiplierString(top.multiplier, isCashBack: topIsCashBack))
                        .font(.title3.bold())
                        .foregroundStyle(.primary)
                    Spacer()
                    // For cash back the headline % already is the return, so the
                    // green line only adds value for points cards (and flags the
                    // estimate with an asterisk).
                    if !topIsCashBack {
                        Text(String(format: "%.1f%%*", top.effectiveReturnPct * 100))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }

                HStack(spacing: 4) {
                    if top.rotatingNote != nil {
                        HStack(spacing: 2) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("rotating 5%")
                        }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.appCoral)
                    } else if top.portalNote != nil {
                        Image(systemName: "info.circle")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    if extra > 0 {
                        Text("+\(extra) more")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))
        }
        .buttonStyle(.plain)
    }

    // Cash back earns a flat percentage, so show "6%" rather than a "6x"
    // points multiplier. (For cash back the multiplier equals the percent,
    // since its points are worth exactly 1¢.)
    private func multiplierString(_ multiplier: Double, isCashBack: Bool) -> String {
        // Format the number FIRST, then append the unit. Interpolating "%" into
        // the String(format:) pattern (e.g. "%.0f%") makes the trailing % an
        // incomplete format specifier, which is dropped — so "6%" rendered as "6".
        let number = multiplier == multiplier.rounded()
            ? String(format: "%.0f", multiplier)
            : String(format: "%.1f", multiplier)
        return number + (isCashBack ? "%" : "x")
    }
}

// Identifiable wrapper so a tapped category can drive `.sheet(item:)`.
private struct CategorySelection: Identifiable {
    let category: SpendingCategory
    var id: String { category.rawValue }
}

/// Full ranking for one category — the winner plus runner-ups — shown when a
/// grid tile is tapped.
struct CategoryRankingSheet: View {
    let category: SpendingCategory
    let results: [CardRecommendationEngine.CardResult]
    let multiplierText: (Double, Bool) -> String
    @Environment(\.dismiss) private var dismiss

    private var hasPointsCard: Bool {
        results.contains { !CardRecommendationEngine.isCashBack($0.programName) }
    }

    /// Format a cents-per-point value, e.g. 2.0 → "2¢", 0.5 → "0.5¢".
    private func cents(_ value: Double) -> String {
        value == value.rounded()
            ? String(format: "%.0f¢", value)
            : String(format: "%.1f¢", value)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(results.indices, id: \.self) { idx in
                        let r = results[idx]
                        let isPoints = !CardRecommendationEngine.isCashBack(r.programName)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.card.name)
                                        .font(.body.weight(idx == 0 ? .semibold : .regular))
                                    Text(r.card.issuer)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(multiplierText(r.multiplier, !isPoints))
                                        .font(.headline)
                                    // Cash back's headline % is already the return,
                                    // so only points cards need the return line.
                                    if isPoints {
                                        Text(String(format: "%.1f%% return*", r.effectiveReturnPct * 100))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.green)
                                    }
                                }
                            }
                            Text(r.programName)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            // Active rotating quarterly bonus (Freedom Flex, Discover it).
                            if let rotating = r.rotatingNote {
                                Label(rotating, systemImage: "arrow.triangle.2.circlepath")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.appCoral)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            // For points cards, spell out the value range so the
                            // headline % reads as a target, not a guarantee.
                            if isPoints {
                                let range = CardRecommendationEngine.cppRange(programName: r.programName, target: r.cpp)
                                let lowPct = r.multiplier * range.low
                                let highPct = r.multiplier * range.target
                                Text("Est. \(cents(range.low))–\(cents(range.target))/pt · \(String(format: "%.1f", lowPct))–\(String(format: "%.1f", highPct))% back")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            if let note = r.portalNote {
                                Label(note, systemImage: "info.circle")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .listRowBackground(idx == 0 ? Color.appCoral.opacity(0.08) : Color.clear)
                    }
                } footer: {
                    if hasPointsCard {
                        Text("* Points value is an estimate. The headline % uses the program's target redemption value; redeemed poorly, some points are worth less than 1¢ each. Cash back is exact.")
                    }
                }
            }
            .navigationTitle(category.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    RecommendationsView()
        .modelContainer(for: [UserCard.self, BenefitCompletion.self, NotificationSettings.self], inMemory: true)
}
