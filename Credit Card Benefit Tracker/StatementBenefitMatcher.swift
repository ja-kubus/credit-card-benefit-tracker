//
//  StatementBenefitMatcher.swift
//  Credit Card Benefit Tracker
//
//  Shared heuristic for "did a statement transaction likely use this benefit?"
//  Used by both the Benefits list (BenefitsView) and the Overview card detail
//  sheet (OverviewCardDetailSheet) so the "Transaction detected" hint appears
//  consistently in both places from one source of truth.
//

import Foundation

enum StatementBenefitMatcher {
    /// Whether any transaction in the benefit's current period plausibly matches
    /// the benefit (by merchant keyword or detected category). Returns false for
    /// completed/ignored benefits and ones with no dollar value.
    static func hasMatch(card: UserCard, completion: BenefitCompletion) -> Bool {
        !matchingRows(card: card, completion: completion).isEmpty
    }

    /// The statement rows in the benefit's current period that plausibly used it.
    /// This is the single source of truth: `hasMatch` is just "is this non-empty".
    /// Exposed so the UI can show the user exactly which transaction(s) the app
    /// thinks satisfied the benefit.
    static func matchingRows(card: UserCard, completion: BenefitCompletion) -> [StatementRow] {
        guard !completion.isCompleted, !completion.isIgnored, completion.dollarAmount > 0 else { return [] }
        guard !card.statements.isEmpty else { return [] }
        let allRows = card.statements.flatMap { $0.rows }
        guard !allRows.isEmpty else { return [] }

        let periodDays: Double
        switch completion.benefitPeriod {
        case .monthly:      periodDays = 30
        case .quarterly:    periodDays = 90
        case .semiAnnually: periodDays = 180
        case .annually:     periodDays = 365
        }
        let periodStart = completion.resetDate.addingTimeInterval(-periodDays * 86400)
        let rows = allRows.filter { $0.transactionDate >= periodStart && $0.transactionDate < completion.resetDate }
        guard !rows.isEmpty else { return [] }

        let nameLower = completion.benefitName.lowercased()
        let descLower = completion.benefitDescription.lowercased()
        let catalogBenefit = CreditCardCatalog.all
            .first(where: { $0.id == card.catalogCardID })?
            .benefits.first(where: { $0.name == completion.benefitName })

        return rows.filter { row in
            let txDesc = row.transactionDescription.lowercased()
            let txCat  = row.category
            if (nameLower.contains("uber") || descLower.contains("uber")) && txDesc.contains("uber") { return true }
            if (nameLower.contains("lyft") || descLower.contains("lyft")) && txDesc.contains("lyft") { return true }
            if nameLower.contains("dining") || descLower.contains("dining") || catalogBenefit?.category == .dining {
                if txCat == "Restaurants" { return true }
            }
            if nameLower.contains("airline") || nameLower.contains("flight") ||
               descLower.contains("airline") || descLower.contains("flight") ||
               catalogBenefit?.category == .travel {
                if txCat == "Flights" || txCat == "Airlines" { return true }
            }
            if (nameLower.contains("hotel") || nameLower.contains("resort") ||
                descLower.contains("hotel") || descLower.contains("resort")) && txCat == "Hotels" { return true }
            if (nameLower.contains("streaming") || descLower.contains("streaming")) && txCat == "Streaming" { return true }
            if (nameLower.contains("grocery") || nameLower.contains("supermarket") ||
                descLower.contains("grocery") || descLower.contains("supermarket")) && txCat == "Supermarkets" { return true }
            if (nameLower.contains("gas") || descLower.contains("gas")) && txCat == "Gas Stations" { return true }
            if (nameLower.contains("transit") || nameLower.contains("commut") ||
                descLower.contains("transit") || descLower.contains("commut")) && txCat == "Transit" { return true }
            return false
        }
    }
}
