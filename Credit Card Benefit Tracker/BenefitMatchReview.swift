//
//  BenefitMatchReview.swift
//  Credit Card Benefit Tracker
//
//  Matching engine + review sheet for auto-checking benefits
//  against imported statement transactions.
//

import SwiftUI
import SwiftData

// MARK: - Match model

struct BenefitMatch: Identifiable {
    let id = UUID()
    let completion: BenefitCompletion
    let matchedRows: [StatementRow]
    let cardName: String
    /// True when the matched transactions fall in the PREVIOUS period window
    /// (the statement covers a period that has already reset).
    let isFromPreviousPeriod: Bool
    /// uploadHash of the statement the matched rows came from — recorded on the
    /// completion so deleting that statement can undo the auto-check-off.
    let sourceStatementHash: String

    /// True when the match came from a statement CREDIT line (a negative amount
    /// that signifies the benefit was actually redeemed) rather than a guessed
    /// purchase — a much stronger signal.
    var fromCredit: Bool { matchedRows.contains { $0.amount < 0 } }

    /// Sum of the matched rows' magnitudes, capped at the benefit's dollarAmount.
    /// Uses absolute value so a credit line (e.g. -$182.72) counts as $182.72 used.
    var totalMatchedAmount: Double {
        min(matchedRows.reduce(0) { $0 + abs($1.amount) }, completion.dollarAmount)
    }

    /// True when the summed matched amount >= the benefit's dollarAmount (full completion);
    /// false means we'll record partial usage instead.
    var isFullMatch: Bool { totalMatchedAmount >= completion.dollarAmount }
}

// MARK: - Matching engine

enum BenefitMatcher {

    /// Finds benefit matches for the given card against the given new statement rows.
    /// Checks both the current period window and the previous period window
    /// (common case: uploading last month's statement after the period rolled over).
    /// Returns at most one match per completion, carrying all matching rows.
    static func findMatches(card: UserCard, in rows: [StatementRow], sourceHash: String) -> [BenefitMatch] {
        var matches: [BenefitMatch] = []

        for completion in card.completions {
            guard !completion.isCompleted,
                  !completion.isIgnored,
                  completion.dollarAmount > 0 else { continue }

            let currentStart = periodStart(before: completion.resetDate, period: completion.benefitPeriod)
            let previousStart = periodStart(before: currentStart, period: completion.benefitPeriod)

            func rowsIn(_ start: Date, _ end: Date, _ test: (StatementRow) -> Bool) -> [StatementRow] {
                rows.filter { $0.transactionDate >= start && $0.transactionDate < end && test($0) }
            }

            // 1) PREFERRED: a statement CREDIT line (negative amount) whose text
            //    matches the benefit — proof the benefit was redeemed.
            let creditCurrent = rowsIn(currentStart, completion.resetDate) { creditMatches(completion: completion, row: $0) }
            if !creditCurrent.isEmpty {
                matches.append(BenefitMatch(completion: completion, matchedRows: creditCurrent, cardName: card.name, isFromPreviousPeriod: false, sourceStatementHash: sourceHash))
                continue
            }
            let creditPrevious = rowsIn(previousStart, currentStart) { creditMatches(completion: completion, row: $0) }
            if !creditPrevious.isEmpty {
                matches.append(BenefitMatch(completion: completion, matchedRows: creditPrevious, cardName: card.name, isFromPreviousPeriod: true, sourceStatementHash: sourceHash))
                continue
            }

            // 2) FALLBACK: a matching purchase (positive charge) suggests the
            //    benefit may have been used.
            let chargeCurrent = rowsIn(currentStart, completion.resetDate) { $0.amount > 0 && rowMatches(completion: completion, row: $0) }
            if !chargeCurrent.isEmpty {
                matches.append(BenefitMatch(completion: completion, matchedRows: chargeCurrent, cardName: card.name, isFromPreviousPeriod: false, sourceStatementHash: sourceHash))
                continue
            }
            let chargePrevious = rowsIn(previousStart, currentStart) { $0.amount > 0 && rowMatches(completion: completion, row: $0) }
            if !chargePrevious.isEmpty {
                matches.append(BenefitMatch(completion: completion, matchedRows: chargePrevious, cardName: card.name, isFromPreviousPeriod: true, sourceStatementHash: sourceHash))
            }
        }

        return matches
    }

    /// Distinctive keywords from a benefit name (drops generic words), used to
    /// tie a statement CREDIT line to the benefit it redeemed.
    private static func benefitKeywords(_ name: String) -> [String] {
        let stop: Set<String> = ["credit", "credits", "annual", "monthly", "quarterly", "semi",
                                 "semiannual", "statement", "cash", "back", "fee", "fees", "up",
                                 "to", "the", "of", "and", "a", "per", "year", "your", "on", "in",
                                 "for", "&", "reimbursement", "membership", "up-to", "value"]
        return name.lowercased()
            .replacingOccurrences(of: "[^a-z0-9 ]", with: " ", options: .regularExpression)
            .split(separator: " ").map(String.init)
            .filter { $0.count >= 3 && !stop.contains($0) }
    }

    /// True when `row` is a CREDIT line (negative) whose description matches the
    /// benefit — e.g. "TRAVEL CREDIT $300/YEAR -182.72" for an "Annual Travel Credit".
    private static func creditMatches(completion: BenefitCompletion, row: StatementRow) -> Bool {
        guard row.amount < 0 else { return false }
        let desc = row.transactionDescription.lowercased()
        let keywords = benefitKeywords(completion.benefitName)
        guard !keywords.isEmpty else { return false }
        return keywords.contains { desc.contains($0) }
    }

    /// True calendar-aligned period start: the period boundary one period-length before `date`.
    private static func periodStart(before date: Date, period: BenefitPeriod) -> Date {
        let calendar = Calendar.current
        let result: Date?
        switch period {
        case .monthly:      result = calendar.date(byAdding: .month, value: -1, to: date)
        case .quarterly:    result = calendar.date(byAdding: .month, value: -3, to: date)
        case .semiAnnually: result = calendar.date(byAdding: .month, value: -6, to: date)
        case .annually:     result = calendar.date(byAdding: .year, value: -1, to: date)
        }
        return result ?? date
    }

    private static func rowMatches(completion: BenefitCompletion, row: StatementRow) -> Bool {
        let text = (completion.benefitName + " " + completion.benefitDescription).lowercased()
        let rowDesc = row.transactionDescription.lowercased()
        let category = row.category

        if text.contains("uber") && rowDesc.contains("uber") { return true }
        if text.contains("lyft") && rowDesc.contains("lyft") { return true }
        if text.contains("dining") && category == "Restaurants" { return true }
        if (text.contains("airline") || text.contains("flight")) && (category == "Flights" || category == "Airlines") { return true }
        if (text.contains("hotel") || text.contains("resort")) && category == "Hotels" { return true }
        if text.contains("streaming") && category == "Streaming" { return true }
        if (text.contains("grocery") || text.contains("supermarket")) && category == "Supermarkets" { return true }
        if text.contains("gas") && category == "Gas Stations" { return true }
        if (text.contains("transit") || text.contains("commut")) && category == "Transit" { return true }

        return false
    }

    /// Distinctive brand tokens that reliably appear in a transaction description,
    /// so a match on them is safe to auto-apply (unlike a broad category guess).
    private static let namedMerchants = [
        "uber", "lyft", "walmart", "disney", "hulu", "espn", "peloton",
        "doordash", "dashpass", "instacart", "clear", "saks", "equinox"
    ]

    /// High-confidence matches are safe to check off automatically: either a
    /// statement CREDIT line posted (proof of redemption) or a charge at a
    /// distinctive named merchant. Broad category-only guesses are NOT high
    /// confidence and keep going through the manual review sheet.
    static func isHighConfidence(_ match: BenefitMatch) -> Bool {
        if match.fromCredit { return true }
        let benefitText = (match.completion.benefitName + " " + match.completion.benefitDescription).lowercased()
        let merchants = namedMerchants.filter { benefitText.contains($0) }
        guard !merchants.isEmpty else { return false }
        return match.matchedRows.contains { row in
            let d = row.transactionDescription.lowercased()
            return merchants.contains { d.contains($0) }
        }
    }

    /// Applies a confirmed or auto-detected match to its completion (full
    /// completion or accumulated partial usage). The caller saves the context.
    @discardableResult
    static func apply(_ match: BenefitMatch) -> AppliedBenefitResult {
        let completion = match.completion
        completion.autoCheckSourceHash = match.sourceStatementHash
        if match.isFullMatch {
            completion.isCompleted = true
            completion.partialUsage = ""
            return AppliedBenefitResult(benefitName: completion.benefitName, outcome: .completed)
        }
        // ADD to any existing partial usage rather than overwriting it.
        let existing = Double(completion.partialUsage) ?? 0
        let newTotal = min(existing + match.totalMatchedAmount, completion.dollarAmount)
        if newTotal >= completion.dollarAmount {
            completion.isCompleted = true
            completion.partialUsage = ""
            return AppliedBenefitResult(benefitName: completion.benefitName, outcome: .completed)
        }
        completion.partialUsage = String(Int(newTotal))
        completion.isCompleted = false
        return AppliedBenefitResult(
            benefitName: completion.benefitName,
            outcome: .partial(used: Int(newTotal), of: Int(completion.dollarAmount))
        )
    }
}

// MARK: - Automatic application of high-confidence matches

enum BenefitAutoApply {
    /// Immediately applies the high-confidence matches, records a revertable
    /// in-app notification + fires a local alert for each, and returns the
    /// matches that were NOT auto-applied (to hand to the manual review sheet).
    @discardableResult
    static func applyHighConfidence(
        _ matches: [BenefitMatch],
        context: ModelContext
    ) -> (remaining: [BenefitMatch], applied: [AppliedBenefitResult]) {
        var remaining: [BenefitMatch] = []
        var applied: [AppliedBenefitResult] = []

        // Avoid duplicate notifications for the same benefit/cycle.
        let existingKeys = Set(((try? context.fetch(FetchDescriptor<AppNotification>())) ?? []).map(\.dedupKey))

        for match in matches {
            // The user already said "not this one" for the current cycle.
            if match.completion.autoCheckReverted { continue }
            // Previous-period or low-confidence matches stay in the review sheet.
            guard !match.isFromPreviousPeriod, BenefitMatcher.isHighConfidence(match) else {
                remaining.append(match)
                continue
            }

            let result = BenefitMatcher.apply(match)
            applied.append(result)

            let completion = match.completion
            let dedupKey = "autoDetected|\(completion.cardID)|\(completion.benefitName)|\(completion.resetDate.timeIntervalSince1970)"
            guard !existingKeys.contains(dedupKey) else { continue }

            let verb = result.isCompleted ? "checked off" : "recorded usage toward"
            let note = AppNotification(
                kind: "autoDetected",
                title: "Benefit \(result.isCompleted ? "auto-checked" : "usage detected")",
                message: "We \(verb) \"\(completion.benefitName)\" on \(match.cardName) from a matching transaction. Tap Revert if that's wrong.",
                cardName: match.cardName,
                dedupKey: dedupKey,
                benefitCardID: completion.cardID,
                benefitName: completion.benefitName
            )
            context.insert(note)
            NotificationScheduler.postImmediate(title: note.title, body: note.message)
        }

        try? context.save()
        return (remaining, applied)
    }
}

// MARK: - Review sheet

struct BenefitMatchReviewSheet: View {
    let matches: [BenefitMatch]
    /// Called with the benefits that were actually checked off (empty on Skip).
    let onDone: ([AppliedBenefitResult]) -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var approved: Set<UUID>

    init(matches: [BenefitMatch], onDone: @escaping ([AppliedBenefitResult]) -> Void) {
        self.matches = matches
        self.onDone = onDone
        // Previous-period matches default to OFF — the completion has already reset,
        // so confirming them requires explicit user intent.
        _approved = State(initialValue: Set(matches.filter { !$0.isFromPreviousPeriod }.map(\.id)))
    }

    var body: some View {
        NavigationStack {
            Group {
                if matches.isEmpty {
                    ContentUnavailableView(
                        "No Matches",
                        systemImage: "checkmark.circle",
                        description: Text("No statement transactions matched your unclaimed benefits.")
                    )
                } else {
                    List {
                        Section {
                            ForEach(matches) { match in
                                matchRow(match)
                            }
                        } header: {
                            Text("We found transactions in this statement that match your unclaimed benefits. Confirm to mark them off.")
                                .textCase(nil)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Benefits Found")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                bottomButtons
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled()
    }

    private func matchRow(_ match: BenefitMatch) -> some View {
        Toggle(isOn: binding(for: match.id)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(match.completion.benefitName)
                    .font(.body.weight(.semibold))
                Text(match.cardName)
                    .font(.caption)
                    .foregroundStyle(Color.appCoral)
                if let first = match.matchedRows.first {
                    let extra = match.matchedRows.count - 1
                    let merchant = extra > 0
                        ? "\(first.transactionDescription) +\(extra) more"
                        : first.transactionDescription
                    Text("\(merchant) • \(match.totalMatchedAmount, format: .currency(code: "USD")) • \(first.transactionDate, format: .dateTime.month(.abbreviated).day())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if match.fromCredit {
                    Label("Credit posted to your statement", systemImage: "checkmark.seal.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.appLeaf)
                }
                if match.isFromPreviousPeriod {
                    Text("(from last period — confirm you used it before the reset)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                badge(for: match)
            }
        }
    }

    @ViewBuilder
    private func badge(for match: BenefitMatch) -> some View {
        if match.isFullMatch {
            badgeLabel("Will complete", color: .appLeaf)
        } else {
            badgeLabel("Partial: $\(Int(match.totalMatchedAmount)) of $\(Int(match.completion.dollarAmount))", color: .appGiraffe)
        }
    }

    private func badgeLabel(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private var bottomButtons: some View {
        VStack(spacing: 10) {
            Button {
                confirmSelected()
            } label: {
                Text("Confirm Selected")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(approved.isEmpty || matches.isEmpty)

            Button {
                onDone([])
            } label: {
                Text("Skip")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .background(.bar)
    }

    private func binding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { approved.contains(id) },
            set: { isOn in
                if isOn { approved.insert(id) } else { approved.remove(id) }
            }
        )
    }

    private func confirmSelected() {
        var applied: [AppliedBenefitResult] = []

        for match in matches where approved.contains(match.id) {
            // Previous-period matches must NOT mark the current period complete —
            // the completion has already reset for the new period.
            if match.isFromPreviousPeriod { continue }
            applied.append(BenefitMatcher.apply(match))
        }
        try? modelContext.save()
        onDone(applied)
    }
}

/// What actually happened to a benefit the user confirmed in the review sheet —
/// reported back so the upload success popup can list the checked-off benefits.
struct AppliedBenefitResult {
    enum Outcome {
        case completed
        case partial(used: Int, of: Int)
    }
    let benefitName: String
    let outcome: Outcome

    var isCompleted: Bool {
        if case .completed = outcome { return true }
        return false
    }

    var summaryLine: String {
        switch outcome {
        case .completed:
            return "✓ \(benefitName) — marked complete"
        case .partial(let used, let of):
            return "◐ \(benefitName) — $\(used) of $\(of) recorded"
        }
    }
}
