//
//  RotatingCategories.swift
//  Credit Card Benefit Tracker
//
//  Quarter-rotating bonus categories for cards like the Chase Freedom Flex and
//  Discover it Cash Back. Each calendar quarter a handful of categories earn an
//  elevated flat rate (5%) on up to a combined spend cap ($1,500/quarter, i.e.
//  $75 cash back), after which they drop back to the card's standing rate.
//
//  Two things key off this:
//   • Best Card lifts a card's effective rate for the CURRENT quarter's active
//     categories, so a boosted card rises to the top while the bonus is live.
//   • The card detail shows a progress gauge toward the $75 quarterly cap.
//
//  STACKING: issuers ADD the rotating bonus on top of the card's standing rate
//  (both share a 1% base). The 5% rotating categories are 1% base + 4% bonus, so
//  the bonus is +4 points over whatever the card already earns:
//  Freedom Flex dining 3% → 7%, Chase Travel 5% → 9%, a plain 1% category → 5%.
//
//  Each quarter the schedule below must gain the new quarter's categories. The
//  `rotating-watch` GitHub Action opens a reminder issue when the live quarter
//  isn't covered yet (see monitor/rotating_watch.py).
//

import Foundation

enum RotatingCategoryCatalog {
    /// The rotating category's headline rate (what the issuer advertises).
    static let boostedRate: Double = 5.0
    /// The bonus the rotating category adds ON TOP of the card's standing rate.
    /// The 5% categories are 1% base + 4% bonus, so this stacks as +4 points.
    static let bonusOverBase: Double = boostedRate - 1.0   // +4
    /// Combined spend the elevated rate applies to each quarter, then base rate.
    static let quarterlyCap: Double = 1500
    /// The most cash back the rotating bonus returns in a quarter (5% of $1,500).
    static let maxQuarterlyCashback: Double = quarterlyCap * boostedRate / 100.0  // $75

    struct QuarterKey: Hashable {
        let year: Int
        let quarter: Int   // 1...4
    }

    /// One quarter's data for one card.
    struct QuarterInfo {
        /// Trackable categories the app can rank and total spend for.
        let categories: Set<SpendingCategory>
        /// The issuer's announced category labels, for display (includes ones with
        /// no matching SpendingCategory, e.g. charity donations).
        let displayNames: [String]
    }

    /// cardID → quarter → that quarter's categories.
    static let schedule: [String: [QuarterKey: QuarterInfo]] = [
        // Chase Freedom Flex — chase.com/news quarterly announcements.
        "chase_freedom_flex": [
            QuarterKey(year: 2026, quarter: 1): QuarterInfo(
                categories: [.dining],
                displayNames: ["Dining", "American Heart Association®", "Norwegian Cruise Line®"]),
            QuarterKey(year: 2026, quarter: 2): QuarterInfo(
                categories: [.groceries],
                displayNames: ["Amazon.com", "Whole Foods Market", "Chase Travel℠", "Feeding America®"]),
            QuarterKey(year: 2026, quarter: 3): QuarterInfo(
                categories: [.gas, .transit],
                displayNames: ["Gas Stations & EV Charging", "Public Transit", "Select Live Entertainment", "United Way"]),
            QuarterKey(year: 2026, quarter: 4): QuarterInfo(
                categories: [.groceries, .dining],
                displayNames: ["Grocery Stores (excl. Walmart® & Target®)", "Dining", "American Red Cross®"]),
        ],
        // Discover it Cash Back — discover.com quarterly calendar.
        "discover_it_cash_back": [
            QuarterKey(year: 2026, quarter: 1): QuarterInfo(
                categories: [.groceries, .streaming],
                displayNames: ["Grocery Stores", "Wholesale Clubs", "Select Streaming"]),
            QuarterKey(year: 2026, quarter: 2): QuarterInfo(
                categories: [.dining],
                displayNames: ["Restaurants", "Home Improvement Stores"]),
            QuarterKey(year: 2026, quarter: 3): QuarterInfo(
                categories: [.gas, .transit, .airlines, .drugstores],
                displayNames: ["Gas Stations & EV Charging", "Public Transportation", "Flights", "Drugstores"]),
            QuarterKey(year: 2026, quarter: 4): QuarterInfo(
                categories: [.dining],
                displayNames: ["Restaurants", "Entertainment", "Utilities"]),
        ],
    ]

    /// The quarter containing `date`.
    static func quarter(for date: Date) -> QuarterKey {
        let cal = Calendar.current
        let year = cal.component(.year, from: date)
        let month = cal.component(.month, from: date)
        return QuarterKey(year: year, quarter: (month - 1) / 3 + 1)
    }

    /// The [start, end) date range of the quarter containing `date`.
    static func quarterRange(for date: Date = Date()) -> (start: Date, end: Date) {
        let cal = Calendar.current
        let q = quarter(for: date)
        let startMonth = (q.quarter - 1) * 3 + 1
        let start = cal.date(from: DateComponents(year: q.year, month: startMonth, day: 1)) ?? date
        let end = cal.date(byAdding: .month, value: 3, to: start) ?? date
        return (start, end)
    }

    /// This card's quarter info for the quarter of `date`, if any.
    static func info(for cardID: String, on date: Date = Date()) -> QuarterInfo? {
        schedule[cardID]?[quarter(for: date)]
    }

    /// Categories `cardID` earns the boosted rate on for the quarter of `date`.
    static func activeCategories(for cardID: String, on date: Date = Date()) -> Set<SpendingCategory> {
        info(for: cardID, on: date)?.categories ?? []
    }

    /// Whether `cardID` earns the boosted rate on `category` right now.
    static func isBoosted(cardID: String, category: SpendingCategory, on date: Date = Date()) -> Bool {
        activeCategories(for: cardID, on: date).contains(category)
    }

    /// True if this card ever has rotating categories (so the UI can explain it).
    static func isRotatingCard(_ cardID: String) -> Bool {
        schedule[cardID] != nil
    }

    /// Human label for the active quarter, e.g. "Q4 2026".
    static func quarterLabel(on date: Date = Date()) -> String {
        let q = quarter(for: date)
        return "Q\(q.quarter) \(q.year)"
    }

    /// Short note shown on a boosted Best Card result.
    static func boostNote(on date: Date = Date()) -> String {
        "Rotating 5% category (\(quarterLabel(on: date))) · stacks on base · first $\(Int(quarterlyCap))/qtr"
    }

    // MARK: - Spend progress toward the quarterly cap

    struct QuarterProgress {
        let spend: Double        // combined spend in active categories this quarter
        let earned: Double       // 5% of min(spend, cap)
        let cap: Double          // $1,500 spend cap
        let maxCashback: Double  // $75
        /// 0...1 fraction of the cap reached (by cash back).
        var fraction: Double { maxCashback > 0 ? min(earned / maxCashback, 1) : 0 }
        /// True once the $1,500 cap is reached (categories drop to base after).
        var isMaxed: Bool { spend >= cap }
    }

    /// Progress given the combined spend already made in the active categories.
    static func progress(forSpend spend: Double) -> QuarterProgress {
        let earned = min(spend, quarterlyCap) * boostedRate / 100.0
        return QuarterProgress(spend: spend, earned: earned, cap: quarterlyCap, maxCashback: maxQuarterlyCashback)
    }
}

extension SpendingCategory {
    /// Map a raw statement-row category string (e.g. "Restaurants",
    /// "Supermarkets") to a SpendingCategory, for matching spend against
    /// rotating categories. Returns nil for categories we don't rank.
    static func fromStatementCategory(_ raw: String) -> SpendingCategory? {
        switch raw.lowercased() {
        case "restaurants", "dining":                       return .dining
        case "supermarkets", "groceries", "grocery", "grocery stores": return .groceries
        case "flights", "airlines":                         return .airlines
        case "hotels":                                      return .hotels
        case "car rentals":                                 return .carRentals
        case "gas stations", "gas":                         return .gas
        case "transit", "public transit", "public transportation": return .transit
        case "streaming":                                   return .streaming
        case "drugstore", "drugstores":                     return .drugstores
        default:                                            return nil
        }
    }
}
