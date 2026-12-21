//
//  RotatingCategories.swift
//  Credit Card Benefit Tracker
//
//  Quarter-rotating bonus categories for cards like the Chase Freedom Flex and
//  Discover it Cash Back. Each calendar quarter a handful of categories earn an
//  elevated flat rate (5%) on up to $1,500 in combined spend.
//
//  Best Card uses this to lift a card's effective rate for the CURRENT quarter's
//  active categories, so a boosted card rises to the top while the bonus is live.
//  (The $75 cash-back cap itself is surfaced as a normal Quarterly benefit —
//  "5% Quarterly Rotating Categories" in the catalog — not a separate UI.)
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

    struct QuarterKey: Hashable {
        let year: Int
        let quarter: Int   // 1...4
    }

    /// cardID → quarter → the app SpendingCategories boosted that quarter.
    ///
    /// Only categories the app can rank are listed; announced bonuses with no
    /// matching SpendingCategory (charity donations, wholesale clubs,
    /// "entertainment", etc.) are intentionally omitted.
    static let schedule: [String: [QuarterKey: Set<SpendingCategory>]] = [
        // Chase Freedom Flex — chase.com/news quarterly announcements.
        "chase_freedom_flex": [
            QuarterKey(year: 2026, quarter: 1): [.dining],
            QuarterKey(year: 2026, quarter: 2): [.groceries],          // Whole Foods (Amazon/Chase Travel/charity omitted)
            QuarterKey(year: 2026, quarter: 3): [.gas, .transit],
            QuarterKey(year: 2026, quarter: 4): [.groceries, .dining],
        ],
        // Discover it Cash Back — discover.com quarterly calendar.
        "discover_it_cash_back": [
            QuarterKey(year: 2026, quarter: 1): [.groceries, .streaming],
            QuarterKey(year: 2026, quarter: 2): [.dining],             // + home improvement (no category)
            QuarterKey(year: 2026, quarter: 3): [.gas, .transit, .airlines, .drugstores],
            QuarterKey(year: 2026, quarter: 4): [.dining],             // + entertainment, utilities (no category)
        ],
    ]

    /// The quarter containing `date`.
    static func quarter(for date: Date) -> QuarterKey {
        let cal = Calendar.current
        let year = cal.component(.year, from: date)
        let month = cal.component(.month, from: date)
        return QuarterKey(year: year, quarter: (month - 1) / 3 + 1)
    }

    /// Categories `cardID` earns the boosted rate on for the quarter of `date`.
    static func activeCategories(for cardID: String, on date: Date = Date()) -> Set<SpendingCategory> {
        schedule[cardID]?[quarter(for: date)] ?? []
    }

    /// Whether `cardID` earns the boosted rate on `category` right now.
    static func isBoosted(cardID: String, category: SpendingCategory, on date: Date = Date()) -> Bool {
        activeCategories(for: cardID, on: date).contains(category)
    }

    /// True if this card ever has rotating categories.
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
        "Rotating 5% category (\(quarterLabel(on: date))) · stacks on base · first $1,500/qtr"
    }
}
