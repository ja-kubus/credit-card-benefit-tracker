
//
//  CardTabsView.swift
//  Credit Card Benefit Tracker
//
//  Created by Jacob Michalik on 5/20/26.
//

import SwiftUI
import SwiftData

struct CardTabsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    
    let card: UserCard
    var onDelete: (() -> Void)? = nil
    
    @State private var selectedTab: TabSelection = .earnings
    @State private var showStatementUpload = false
    @State private var scrollToTarget: String?
    @State private var showTransferPartners = false

    private var transferProgram: TransferProgram? {
        TransferPartnerCatalog.program(for: card)
    }
    
    enum TabSelection {
        case earnings
        case points
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // ── Tab selector ──
                HStack(spacing: 16) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedTab = .earnings
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "percent")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Earning Rates")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(selectedTab == .earnings ? Color.appCoral : Color.clear)
                        .foregroundStyle(selectedTab == .earnings ? .white : .secondary)
                        .cornerRadius(8)
                    }
                    
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedTab = .points
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chart.bar.fill")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Points & Statements")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(selectedTab == .points ? Color.appCoral : Color.clear)
                        .foregroundStyle(selectedTab == .points ? .white : .secondary)
                        .cornerRadius(8)
                    }
                }
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground))
                
                Divider()
                
                // ── Content ──
                if selectedTab == .earnings {
                    EarningsTabContent(card: card, onDelete: onDelete, scrollToTarget: $scrollToTarget)
                } else {
                    PointsTabContent(card: card, showStatementUpload: $showStatementUpload)
                }
            }
            .navigationTitle("\(card.issuer) \(card.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                if transferProgram != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showTransferPartners = true
                        } label: {
                            Label("Transfer Partners", systemImage: "arrow.left.arrow.right.circle")
                        }
                        .tint(Color.appCoral)
                    }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button(role: .destructive) {
                        onDelete?()
                        dismiss()
                    } label: {
                        Label("Remove", systemImage: "trash")
                    }
                }
            }
            .sheet(isPresented: $showStatementUpload) {
                StatementUploadSheet(userCards: [card]) {
                    // Callback on successful upload
                }
            }
            .sheet(isPresented: $showTransferPartners) {
                if let program = transferProgram {
                    TransferPartnersSheet(program: program)
                }
            }
        }
    }
}

// MARK: - Earnings Tab Content

struct EarningsTabContent: View {
    let card: UserCard
    var onDelete: (() -> Void)? = nil
    @Binding var scrollToTarget: String?
    
    private var catalog: CatalogCard? {
        CreditCardCatalog.all.first { $0.id == card.catalogCardID }
    }
    
    private var benefitsByPeriod: [(period: BenefitPeriod, benefits: [(CatalogBenefit, BenefitCompletion?)])] {
        guard let catalog else { return [] }
        return BenefitPeriod.allCases.compactMap { period in
            let periodBenefits = catalog.benefits.filter { $0.period == period }
            guard !periodBenefits.isEmpty else { return nil }
            let pairs: [(CatalogBenefit, BenefitCompletion?)] = periodBenefits.map { benefit in
                let comp = card.completions.first {
                    $0.benefitName == benefit.name && $0.benefitPeriod == period
                }
                return (benefit, comp)
            }
            return (period: period, benefits: pairs)
        }
    }
    
    private var totalAnnualValue: Double {
        guard let catalog else { return 0 }
        return catalog.benefits.reduce(0) { sum, b in
            let multiplier: Double
            switch b.period {
            case .monthly:      multiplier = 12
            case .quarterly:    multiplier = 4
            case .semiAnnually: multiplier = 2
            case .annually:     multiplier = 1
            }
            return sum + b.dollarAmount * multiplier
        }
    }

    @State private var showManualValueSheet = false
    @State private var showFeeDateSheet = false

    /// Label depends on whether the card has an annual fee.
    private var feeDateTitle: String {
        card.annualFee > 0 ? "Annual fee date" : "Card opened date"
    }

    private var feeDateRow: some View {
        Button {
            showFeeDateSheet = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "calendar")
                    .foregroundStyle(Color.appCoral)
                VStack(alignment: .leading, spacing: 2) {
                    Text(feeDateTitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    if let date = card.feeAnniversaryDate {
                        Text(date, format: .dateTime.month().day().year())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(card.annualFee > 0
                             ? "Set so recoup is measured over your real fee year"
                             : "Set the date you opened this card")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: card.feeAnniversaryDate == nil ? "plus.circle" : "pencil.circle")
                    .foregroundStyle(Color.appCoral)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showFeeDateSheet) {
            FeeDateSheet(card: card, title: feeDateTitle)
        }
    }

    // Dollar value of benefits marked complete or with partial usage
    private var benefitsClaimedValue: Double {
        card.completions.reduce(0.0) { sum, comp in
            if comp.isCompleted {
                return sum + comp.dollarAmount
            }
            let partial = comp.partialUsage.trimmingCharacters(in: .whitespaces)
            if !partial.isEmpty {
                return sum + (Double(partial) ?? 0)
            }
            return sum
        }
    }

    // Dollar value of points earned from uploaded statements over the CURRENT
    // fee year (from the fee anniversary), not a flat trailing 12 months.
    private var pointsDollarValue: Double {
        PointsValuer.dollarValue(for: card, since: card.currentFeeYearStart)
    }

    private var claimedValue: Double {
        // benefitsClaimedValue is the current in-progress period; add the value
        // banked from periods that already reset this fee year.
        card.feeYearBenefitUsage + benefitsClaimedValue + pointsDollarValue + card.manualClaimedValue
    }

    /// Month + year the current fee year started (points are counted from here).
    private var feeYearStartText: String {
        card.currentFeeYearStart.formatted(.dateTime.month(.abbreviated).year())
    }

    private var feeVsValueRow: some View {
        let potential = totalAnnualValue
        let claimed = claimedValue
        let progress = potential > 0 ? min(claimed / potential, 1.0) : 0.0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Value Claimed")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(claimed.formatted(.currency(code: "USD").precision(.fractionLength(0)))) / \(potential.formatted(.currency(code: "USD").precision(.fractionLength(0)))) potential")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Green once the annual fee is fully recouped (or, for no-fee cards,
            // once all potential value is claimed); coral while still in progress.
            let fullyClaimed = card.annualFee > 0 ? claimed >= card.annualFee : progress >= 1.0
            ProgressView(value: progress, total: 1.0)
                .tint(fullyClaimed ? Color.appLeaf : Color.appCoral)

            // Breakdown — every piece of `claimedValue` is shown so the rows add
            // up to the "Value Claimed" total. Benefits used = value banked from
            // periods that already reset this fee year + the current in-progress
            // period. Points are always shown (even $0) so it's clear they count
            // toward recoup; the date clarifies why a $0 can appear.
            let benefitsUsed = card.feeYearBenefitUsage + benefitsClaimedValue
            VStack(alignment: .leading, spacing: 4) {
                breakdownRow(label: "Benefits used (this fee year)", value: benefitsUsed, icon: "checkmark.circle.fill", color: .appLeaf)
                breakdownRow(label: "Points earned (since \(feeYearStartText))", value: pointsDollarValue, icon: "sparkles", color: .purple)
                if card.manualClaimedValue > 0 {
                    breakdownRow(label: "Prior history", value: card.manualClaimedValue, icon: "clock.fill", color: .orange)
                }
            }

            Divider()

            // Prior history button
            Button {
                showManualValueSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: card.manualClaimedValue > 0 ? "pencil.circle" : "plus.circle")
                        .font(.caption)
                    Text(card.manualClaimedValue > 0 ? "Edit prior history value" : "Add value claimed before using this app")
                        .font(.caption)
                }
                .foregroundStyle(Color.appCoral)
            }

            if card.annualFee > 0 {
                let recouped = claimed >= card.annualFee
                HStack(spacing: 6) {
                    Image(systemName: recouped ? "checkmark.circle.fill" : "circle.fill")
                        .foregroundStyle(recouped ? Color.appLeaf : Color.orange)
                        .font(.caption)
                    Text(recouped
                         ? "Annual fee recouped ✓"
                         : "Need \((card.annualFee - claimed).formatted(.currency(code: "USD").precision(.fractionLength(0)))) more to break even")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .sheet(isPresented: $showManualValueSheet) {
            ManualValueSheet(card: card)
        }
    }

    private func breakdownRow(label: String, value: Double, icon: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .font(.caption2)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value.formatted(.currency(code: "USD").precision(.fractionLength(0))))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
    
    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(spacing: 24) {
                    // ── Stats Row ─────────────────────────────────────────
                    HStack(spacing: 12) {
                        statTile(
                            label: "Annual Fee",
                            value: card.annualFee == 0
                                ? "No Fee"
                                : card.annualFee.formatted(.currency(code: "USD").precision(.fractionLength(0))),
                            icon: "dollarsign.circle.fill",
                            color: card.annualFee == 0 ? .appLeaf : .orange
                        )
                        
                        // Benefits tile - tappable to scroll
                        Button {
                            scrollToTarget = "benefits"
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    scrollProxy.scrollTo("benefits", anchor: .top)
                                }
                            }
                        } label: {
                            statTile(
                                label: "Benefits",
                                value: "\(catalog?.benefits.count ?? 0)",
                                icon: "checkmark.seal.fill",
                                color: .pink
                            )
                        }
                        .buttonStyle(PlainButtonStyle())
                        
                        statTile(
                            label: "Annual Value",
                            value: totalAnnualValue == 0
                                ? "—"
                                : totalAnnualValue.formatted(.currency(code: "USD").precision(.fractionLength(0))),
                            icon: "gift.fill",
                            color: .appLeaf
                        )
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)

                    // ── Annual fee / card-open date ──
                    feeDateRow
                        .padding(.horizontal, 20)

                    // ── Fee vs Value ──
                    if totalAnnualValue > 0 {
                        feeVsValueRow
                            .padding(.horizontal, 20)
                    }

                    // ── Earning Rates ──
                    earningSection
                        .padding(.horizontal, 20)
                    
                    if benefitsByPeriod.isEmpty {
                        noBenefitsPlaceholder
                    } else {
                        // ── Benefits by Period ────────────────────────
                        VStack(spacing: 16) {
                            ForEach(benefitsByPeriod, id: \.period) { group in
                                benefitSection(period: group.period, items: group.benefits)
                            }
                        }
                        .padding(.horizontal, 20)
                        .id("benefits")
                    }
                    
                    Spacer().frame(height: 20)
                }
            }
        }
    }
    
    /// Format a cents-per-point value, e.g. 2.0 → "2¢", 0.5 → "0.5¢".
    private func cents(_ value: Double) -> String {
        value == value.rounded() ? String(format: "%.0f¢", value) : String(format: "%.1f¢", value)
    }

    /// Point-value (CPP) card: the program's target value plus a realistic range,
    /// with a plain-English explainer. Cash back is shown as an exact 1¢.
    @ViewBuilder
    private func cppInfoBlock(program: (name: String, cpp: Double)) -> some View {
        let isCash = CardRecommendationEngine.isCashBack(program.name)
        let range = CardRecommendationEngine.cppRange(programName: program.name, target: program.cpp)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Point value (CPP)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(program.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(isCash ? "1¢" : cents(range.target))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(Color.appCoral)
                    Text(isCash ? "exact" : "target")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if !isCash {
                Text("Typical range \(cents(range.low))–\(cents(range.target)) per point, depending on how you redeem.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("CPP = cents per point: what one point is worth when redeemed. Cash back is a flat 1¢. Points vary — transferring to airline/hotel partners usually gets the most; cashing out or gift cards get the least.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    /// Combined spend in this quarter's active rotating categories for this card.
    private func rotatingSpend() -> Double {
        let (start, end) = RotatingCategoryCatalog.quarterRange()
        let active = RotatingCategoryCatalog.activeCategories(for: card.catalogCardID)
        guard !active.isEmpty else { return 0 }
        var total = 0.0
        for statement in card.statements {
            for row in statement.rows where row.transactionDate >= start && row.transactionDate < end {
                if let cat = SpendingCategory.fromStatementCategory(row.category), active.contains(cat) {
                    total += row.amount
                }
            }
        }
        return total
    }

    /// This quarter's rotating categories plus a gauge toward the $75 (5% of
    /// $1,500) quarterly cash-back cap.
    @ViewBuilder
    private func rotatingProgressCard(info: RotatingCategoryCatalog.QuarterInfo) -> some View {
        let spend = rotatingSpend()
        let progress = RotatingCategoryCatalog.progress(forSpend: spend)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(Color.appCoral)
                Text("Rotating 5% · \(RotatingCategoryCatalog.quarterLabel())")
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }

            Text(info.displayNames.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ProgressView(value: progress.fraction)
                .tint(Color.appCoral)

            HStack(alignment: .firstTextBaseline) {
                Text("\(progress.earned, format: .currency(code: "USD")) earned")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.appCoral)
                Spacer()
                Text("of \(progress.maxCashback, format: .currency(code: "USD")) · $\(Int(progress.spend.rounded())) / $\(Int(progress.cap)) spent")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if progress.isMaxed {
                Label("Cap reached — these categories now earn the base rate.", systemImage: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("Tracked from your uploaded statements. Activate the quarter in your issuer's app to earn it.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var earningSection: some View {
        let highlights = catalog.map { CreditCardCatalog.earningHighlights(for: $0) } ?? []
        let program = CardRecommendationEngine.program(for: card)

        return VStack(alignment: .leading, spacing: 10) {
            Label("Earning Rates", systemImage: "percent")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 4)

            // Rotating 5% cards: show this quarter's categories + progress to cap.
            if let info = RotatingCategoryCatalog.info(for: card.catalogCardID) {
                rotatingProgressCard(info: info)
            }

            if let program {
                cppInfoBlock(program: program)
            }

            VStack(alignment: .leading, spacing: 8) {
                if highlights.isEmpty {
                    Text("No recurring points multiplier or cashback rate listed for this card.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                } else {
                    ForEach(Array(highlights.enumerated()), id: \.offset) { index, highlight in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 7))
                                .foregroundStyle(.secondary)
                                .padding(.top, 7)
                            Text(highlight)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 2)

                        if index < highlights.count - 1 {
                            Divider().padding(.leading, 38)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }
    
    private var noBenefitsPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No tracked benefits for this card.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 40)
    }
    
    private func statTile(label: String, value: String, icon: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
            Text(value)
                .font(.subheadline.weight(.bold))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func benefitSection(period: BenefitPeriod, items: [(CatalogBenefit, BenefitCompletion?)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(period.rawValue, systemImage: periodIcon(period))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(periodColor(period))
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, pair in
                    let (benefit, completion) = pair
                    DetailBenefitRow(benefit: benefit, completion: completion)

                    if index < items.count - 1 {
                        Divider().padding(.leading, 56)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }
    
    private func periodIcon(_ period: BenefitPeriod) -> String {
        switch period {
        case .monthly:      return "calendar"
        case .quarterly:    return "calendar.badge.clock"
        case .semiAnnually: return "calendar.badge.checkmark"
        case .annually:     return "star.circle"
        }
    }

    private func periodColor(_ period: BenefitPeriod) -> Color {
        switch period {
        case .monthly:      return .appCoral
        case .quarterly:    return .orange
        case .semiAnnually: return .purple
        case .annually:     return .appLeaf
        }
    }
}

// MARK: - Points Tab Content

struct PointsTabContent: View {
    let card: UserCard
    @Binding var showStatementUpload: Bool
    @State private var isPresentedDummy = true
    
    var body: some View {
        PointsBreakdownView(card: card, isPresented: $isPresentedDummy, showStatementUploadButton: false)
    }
}

// MARK: - Manual Value Sheet

struct ManualValueSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var card: UserCard
    @State private var inputValue: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("$")
                            .font(.headline)
                        TextField("0", text: $inputValue)
                            .keyboardType(.decimalPad)
                            .focused($focused)
                    }
                } header: {
                    Text("Value claimed before using this app")
                } footer: {
                    Text("Enter an estimate of what you received from this card's benefits BEFORE you started using this app — credits used, perks redeemed, etc. Do not include benefits you've already checked off in the app, or they will be counted twice in your fee vs. value tracker.")
                }
            }
            .navigationTitle("Prior History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        card.manualClaimedValue = Double(inputValue) ?? 0
                        try? modelContext.save()
                        dismiss()
                    }
                }
            }
            .onAppear {
                if card.manualClaimedValue > 0 {
                    inputValue = String(format: "%.0f", card.manualClaimedValue)
                }
                focused = true
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Fee / Card-Open Date Sheet

struct FeeDateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Bindable var card: UserCard
    let title: String
    @State private var date: Date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(title, selection: $date, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                } footer: {
                    Text(card.annualFee > 0
                         ? "The date your annual fee is charged each year. Fee-recoup analysis is measured over the 12 months from this date — not the calendar year — so a card opened mid-year is judged fairly."
                         : "The date you opened this card. Used to anchor the yearly window in the spending analyzer.")
                }

                if card.feeAnniversaryDate != nil {
                    Section {
                        Button(role: .destructive) {
                            card.feeAnniversaryDate = nil
                            try? modelContext.save()
                            dismiss()
                        } label: {
                            Text("Clear date")
                        }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        card.feeAnniversaryDate = date
                        try? modelContext.save()
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let existing = card.feeAnniversaryDate { date = existing }
            }
        }
    }
}

#Preview {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: UserCard.self, BenefitCompletion.self, Statement.self, StatementRow.self, configurations: config)
    let card = UserCard(from: CreditCardCatalog.all[0])
    container.mainContext.insert(card)
    for benefit in CreditCardCatalog.all[0].benefits {
        let c = BenefitCompletion(cardID: card.catalogCardID, benefit: benefit)
        container.mainContext.insert(c)
        card.completions.append(c)
    }
    return CardTabsView(card: card)
        .modelContainer(container)
}

// MARK: - Benefit Row

struct DetailBenefitRow: View {
    let benefit: CatalogBenefit
    let completion: BenefitCompletion?

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                if let completion {
                    Button {
                        completion.isCompleted.toggle()
                        if completion.isCompleted { completion.partialUsage = "" }
                    } label: {
                        Image(systemName: completion.isCompleted ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(completion.isCompleted ? Color.appLeaf : Color(.tertiaryLabel))
                    }
                    .buttonStyle(.plain)
                } else {
                    Image(systemName: "circle")
                        .font(.title3)
                        .foregroundStyle(Color(.quaternaryLabel))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(benefit.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(completion?.isCompleted == true ? .secondary : .primary)
                        .strikethrough(completion?.isCompleted == true)

                    Text(benefit.dollarAmount.formatted(.currency(code: "USD").precision(.fractionLength(0))) + " / \(benefit.period.rawValue.lowercased())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    withAnimation(.spring(duration: 0.25)) { expanded.toggle() }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if expanded {
                Text(benefit.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}
