//
//  RotatingCategories.swift
//  Credit Card Benefit Tracker
//
//  Quarter-rotating bonus categories for cards like the Chase Freedom Flex and
//  Discover it Cash Back. Each calendar quarter a handful of categories earn an
//  elevated flat rate (5%) on up to a spend cap ($1,500/quarter), after which
//  they drop back to the card's standing rate.
//
//  The Best Card engine uses this to lift a card's effective rate for the
//  CURRENT quarter's active categories, so a boosted card naturally rises to the
//  top for that category while the bonus is live.
//
//  NOTE ON STACKING: issuers pay the HIGHER of the standing rate or the rotating
//  bonus — they do not add. e.g. Freedom Flex dining is 3% normally; when dining
//  is the active rotating category it earns 5% (not 8%). We therefore take
//  max(standingRate, 5%).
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
    /// Both cards pay a 1% base everywhere, and the 5% rotating categories are
    /// 1% base + 4% bonus — so the bonus stacks as +4 points over whatever the
    /// card already earns (dining 3% → 7%, a plain 1% category → 5%).
    static let bonusOverBase: Double = boostedRate - 1.0   // +4
    /// The spend the elevated rate applies to each quarter, before dropping to base.
    static let quarterlyCap: Double = 1500
    /// The most cash back the rotating bonus can return in a quarter
    /// (5% of the $1,500 cap).
    static let maxQuarterlyCashback: Double = quarterlyCap * boostedRate / 100.0  // $75

    struct QuarterKey: Hashable {
        let year: Int
        let quarter: Int   // 1...4
    }

    /// cardID → quarter → the app SpendingCategories boosted that quarter.
    ///
    /// Only categories the app can rank are listed; announced bonuses with no
    /// matching SpendingCategory (e.g. charity donations, wholesale clubs,
    /// "entertainment") are intentionally omitted.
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
}
