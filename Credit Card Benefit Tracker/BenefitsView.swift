//
//  BenefitsView.swift
//  Credit Card Benefit Tracker
//
//  Created by Jacob Michalik on 4/20/26.
//

import SwiftUI
import SwiftData

struct BenefitsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var userCards: [UserCard]
    @Query private var completions: [BenefitCompletion]

    // nil = "All" (every period shown together). Seeded from the shared store so
    // the Overview and Benefits tabs stay in sync across tab switches this session.
    @State private var selectedPeriod: BenefitPeriod? = ValueFilterStore.shared.selectedPeriod
    // Collapsed by default to reduce on-screen clutter; the user expands a
    // category to see its benefits. Search auto-expands matching categories.
    @State private var expandedCategories: Set<BenefitCategory> = []
    @State private var selectedCardIds: Set<PersistentIdentifier> = ValueFilterStore.shared.selectedCardIds
    @State private var showCardFilter = false
    // Search and filter both live in the nav bar; tapping search reveals an
    // inline field below the bar.
    @State private var searchText = ""
    @State private var isSearching = false
    @FocusState private var searchFocused: Bool
    // The tab switcher scrolls with the list as its first row.
    @Binding var selectedTab: DashboardTab
    // Precomputed statement match cache: "cardCatalogID|benefitName" -> Bool
    @State private var statementMatchCache: Set<String> = []

    // MARK: - Computed Properties

    var totalValueRemaining: Double {
        let cardsToShow = selectedCardIds.isEmpty ? Set<PersistentIdentifier>() : selectedCardIds
        var total: Double = 0
        for card in userCards {
            guard cardsToShow.contains(card.persistentModelID) else { continue }
            guard let catalog = CreditCardCatalog.all.first(where: { $0.id == card.catalogCardID }) else { continue }
            let periodBenefits = catalog.benefits.filter { selectedPeriod == nil || $0.period == selectedPeriod }
            for benefit in periodBenefits {
                guard benefit.dollarAmount > 0 else { continue }
                let comp = card.completions.first(where: { $0.benefitName == benefit.name && $0.benefitPeriod == benefit.period })
                if let comp = comp {
                    if !comp.isCompleted && !comp.isIgnored {
                        total += benefit.dollarAmount
                    }
                } else {
                    total += benefit.dollarAmount
                }
            }
        }
        return total
    }

    struct ExpiringItem {
        let cardName: String
        let completion: BenefitCompletion
    }

    var expiringBenefits: [ExpiringItem] {
        let cardsToShow = selectedCardIds.isEmpty ? Set<PersistentIdentifier>() : selectedCardIds
        let now = Date()
        let sevenDaysLater = now.addingTimeInterval(7 * 24 * 60 * 60)
        var items: [ExpiringItem] = []
        for card in userCards {
            guard cardsToShow.contains(card.persistentModelID) else { continue }
            for comp in card.completions {
                guard !comp.isCompleted,
                      !comp.isIgnored,
                      comp.dollarAmount > 0,
                      comp.resetDate > now,
                      comp.resetDate <= sevenDaysLater else { continue }
                items.append(ExpiringItem(cardName: card.name, completion: comp))
            }
        }
        return items.sorted { $0.completion.resetDate < $1.completion.resetDate }
    }

    var body: some View {
            // The List is the root scroll view so the large "Value" title
            // collapses on scroll. The tab switcher and value signals ride as
            // the list's first rows, scrolling away with the content.
            benefitsList
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !isSearching {
                        Button {
                            withAnimation { isSearching = true }
                            searchFocused = true
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.appCoral)
                        }
                    }
                    benefitsFilterMenu
                }
            }
            .sheet(isPresented: $showCardFilter) {
                CardFilterSheet(selectedCardIds: $selectedCardIds, userCards: userCards, isPresented: $showCardFilter)
            }
            .onAppear {
                ensureCompletionsExist()
                resetExpiredCompletions()
                rebuildStatementMatchCache()
                // Restore the session-shared Value filters, seeding the card
                // selection with every card the first time any Value tab appears.
                selectedPeriod = ValueFilterStore.shared.selectedPeriod
                if ValueFilterStore.shared.didInitCardSelection {
                    selectedCardIds = ValueFilterStore.shared.selectedCardIds
                } else {
                    selectedCardIds = Set(userCards.map { $0.persistentModelID })
                    ValueFilterStore.shared.selectedCardIds = selectedCardIds
                    ValueFilterStore.shared.didInitCardSelection = true
                }
            }
            .onChange(of: selectedPeriod) { _, new in ValueFilterStore.shared.selectedPeriod = new }
            .onChange(of: selectedCardIds) { _, new in ValueFilterStore.shared.selectedCardIds = new }
            // Observe a fingerprint including statement counts — @Query arrays compare
            // by identity, so appending a Statement alone wouldn't trigger onChange.
            .onChange(of: userCards.map { "\($0.persistentModelID)|\($0.statements.count)" }) { _, _ in
                rebuildStatementMatchCache()
            }
    }

    // MARK: - Period Picker

    private var valueRemainingBanner: some View {
        let itemsByCategory = benefitItemsByCategory(for: selectedPeriod)
        // Count only unclaimed benefits that contribute to the dollar figure
        let benefitCount = itemsByCategory.values.reduce(0) { sum, items in
            sum + items.filter { $0.benefit.dollarAmount > 0 && !$0.completion.isCompleted && !$0.completion.isIgnored }.count
        }

        return HStack(spacing: 12) {
            Image(systemName: "dollarsign.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.appLeaf)

            VStack(alignment: .leading, spacing: 2) {
                Text("$\(Int(totalValueRemaining)) remaining\(selectedPeriod == nil ? "" : " this period")")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(Color.appLeaf)
                Text("across \(benefitCount) benefit\(benefitCount == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var expiringSoonStrip: some View {
        Group {
            if !expiringBenefits.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Expiring Soon")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal)
                        .padding(.top, 8)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(expiringBenefits.indices, id: \.self) { index in
                                let item = expiringBenefits[index]
                                expiringChip(item: item)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                    }
                }
                .background(Color.orange.opacity(0.07))
            }
        }
    }

    private func expiringChip(item: ExpiringItem) -> some View {
        let now = Date()
        let days = Calendar.current.dateComponents([.day], from: now, to: item.completion.resetDate).day ?? 0
        let countdownText = days == 0 ? "Today" : (days == 1 ? "1 day" : "\(days) days")

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "clock.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                Text(countdownText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
            }
            Text(item.completion.benefitName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Text(item.cardName)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }

    // Inline search field revealed when the nav-bar search button is tapped.
    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search benefits…", text: $searchText)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .focused($searchFocused)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(.tertiarySystemFill))
            .clipShape(Capsule())

            Button("Cancel") {
                withAnimation { isSearching = false }
                searchText = ""
            }
            .foregroundStyle(Color.appCoral)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    // Card filter + benefit period behind a single nav-bar filter button,
    // mirroring the Wallet screen's filter control.
    private var benefitsFilterMenu: some View {
        Menu {
            Picker("Period", selection: $selectedPeriod) {
                Text("All").tag(BenefitPeriod?.none)
                ForEach(BenefitPeriod.allCases, id: \.self) { period in
                    Text(period.rawValue).tag(BenefitPeriod?.some(period))
                }
            }
            Divider()
            Button {
                showCardFilter = true
            } label: {
                Label(cardFilterLabel, systemImage: "creditcard")
            }
        } label: {
            Image(systemName: isFilterActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .fontWeight(.semibold)
                .foregroundStyle(Color.appCoral)
        }
    }

    private var cardFilterLabel: String {
        let selectedCount = selectedCardIds.isEmpty ? userCards.count : selectedCardIds.count
        return "Cards: \(selectedCount) of \(userCards.count)"
    }

    // Filled icon signals a non-default filter (card subset or non-monthly period).
    private var isFilterActive: Bool {
        let cardSubset = !selectedCardIds.isEmpty && selectedCardIds.count < userCards.count
        return cardSubset || selectedPeriod != .monthly
    }

    // MARK: - Benefits List

    private var benefitsList: some View {
        let itemsByCategory = benefitItemsByCategory(for: selectedPeriod)
        // Only categories that actually have benefits for the current period and
        // filter — empty categories are hidden rather than shown as blank rows.
        let visibleCategories = BenefitCategory.allCases.filter { !(itemsByCategory[$0] ?? []).isEmpty }
        let searching = !searchText.isEmpty

        return List {
            // Leading/trailing 0 keeps the picker at the section edge (~16pt
            // from screen) to match the other tabs' width; top 8 matches the
            // ScrollView tabs' .padding(.top, 8) so the picker sits at the same
            // vertical spot (a List starts its content slightly higher).
            DashboardTabPicker(selection: $selectedTab)
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 0, trailing: 0))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            if isSearching {
                searchBar
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            expiringSoonStrip
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            if totalValueRemaining > 0 {
                valueRemainingBanner
                    // Vertical insets add breathing room above (from the tab
                    // picker) and below (to the category list); leading/trailing
                    // stay 0 so it keeps the section-margin width.
                    .listRowInsets(EdgeInsets(top: 14, leading: 0, bottom: 16, trailing: 0))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if visibleCategories.isEmpty {
                emptyBenefits
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(visibleCategories, id: \.self) { category in
                        let items = itemsByCategory[category] ?? []
                        DisclosureGroup(
                            isExpanded: Binding(
                                // While searching, keep matching categories open so
                                // results aren't hidden behind a collapsed header.
                                get: { searching || expandedCategories.contains(category) },
                                set: { isExpanded in
                                    if isExpanded {
                                        expandedCategories.insert(category)
                                    } else {
                                        expandedCategories.remove(category)
                                    }
                                }
                            )
                        ) {
                            ForEach(items, id: \.completion.id) { item in
                                BenefitRow(
                                    card: item.card,
                                    cardName: item.cardName,
                                    catalogBenefit: item.benefit,
                                    completion: item.completion,
                                    hasStatementMatch: hasStatementMatch(for: item.completion, card: item.card)
                                )
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(category.color)
                                    .frame(width: 12, height: 12)
                                Text(category.rawValue)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(items.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
    }

    private var emptyBenefits: some View {
        ContentUnavailableView(
            selectedPeriod.map { "No \($0.rawValue) Benefits" } ?? "No Benefits",
            systemImage: "checkmark.seal",
            description: Text(selectedPeriod.map { "Add cards with \($0.rawValue.lowercased()) benefits to see them here." } ?? "Add cards with benefits to see them here.")
        )
    }

    // MARK: - Data Helpers

    struct BenefitItem {
        let cardName: String
        let benefit: CatalogBenefit
        let completion: BenefitCompletion
        let card: UserCard
    }

    // MARK: - Statement Match Detection

    // O(1) lookup during render — rebuilt only when cards/statements change
    func hasStatementMatch(for completion: BenefitCompletion, card: UserCard) -> Bool {
        statementMatchCache.contains("\(card.catalogCardID)|\(completion.benefitName)")
    }

    private func rebuildStatementMatchCache() {
        var cache: Set<String> = []

        for card in userCards {
            for completion in card.completions {
                if StatementBenefitMatcher.hasMatch(card: card, completion: completion) {
                    cache.insert("\(card.catalogCardID)|\(completion.benefitName)")
                }
            }
        }
        statementMatchCache = cache
    }

    private func benefitItemsByCategory(for period: BenefitPeriod?) -> [BenefitCategory: [BenefitItem]] {
        var result: [BenefitCategory: [BenefitItem]] = [:]
        
        // Initialize all categories
        for category in BenefitCategory.allCases {
            result[category] = []
        }
        
        // If no cards selected, show nothing. Otherwise show selected cards.
        let cardsToShow = selectedCardIds.isEmpty ? Set<PersistentIdentifier>() : selectedCardIds
        
        for card in userCards {
            guard cardsToShow.contains(card.persistentModelID) else { continue }
            guard let catalog = CreditCardCatalog.all.first(where: { $0.id == card.catalogCardID }) else { continue }
            let periodBenefits = catalog.benefits.filter { period == nil || $0.period == period }
            for benefit in periodBenefits {
                guard let comp = card.completions.first(where: { $0.benefitName == benefit.name && $0.benefitPeriod == benefit.period }) else { continue }
                let item = BenefitItem(cardName: card.name, benefit: benefit, completion: comp, card: card)
                result[benefit.category, default: []].append(item)
            }
        }
        
        // Sort within each category by card name
        for (key, var items) in result {
            items.sort { $0.cardName < $1.cardName }
            result[key] = items
        }

        // Apply search filter
        if !searchText.isEmpty {
            let query = searchText.lowercased()
            for (key, items) in result {
                result[key] = items.filter { item in
                    item.benefit.name.lowercased().contains(query) ||
                    item.benefit.description.lowercased().contains(query) ||
                    item.cardName.lowercased().contains(query)
                }
            }
        }

        return result
    }

    private func ensureCompletionsExist() {
        for card in userCards {
            guard let catalog = CreditCardCatalog.all.first(where: { $0.id == card.catalogCardID }) else { continue }
            for benefit in catalog.benefits {
                let exists = card.completions.contains { $0.benefitName == benefit.name && $0.benefitPeriod == benefit.period }
                if !exists {
                    let newCompletion = BenefitCompletion(cardID: card.catalogCardID, benefit: benefit)
                    modelContext.insert(newCompletion)
                    card.completions.append(newCompletion)
                }
            }
        }
    }

    private func resetExpiredCompletions() {
        for completion in completions {
            completion.resetIfNeeded()
        }
    }
}

/// Compact benefit row: checkbox + name + card + amount, plus condensed value
/// signals (a transaction-detected icon and a partial-usage chip). Tapping the
/// row opens `BenefitDetailSheet` with the full description, reset date,
/// anniversary editor and partial-usage controls — moved off the list to cut
/// clutter while keeping the value signals visible at a glance.
struct BenefitRow: View {
    let card: UserCard
    let cardName: String
    let catalogBenefit: CatalogBenefit
    @Bindable var completion: BenefitCompletion
    var hasStatementMatch: Bool = false
    @State private var showDetail = false

    private var transactionDetected: Bool {
        hasStatementMatch && !completion.isCompleted && !completion.isIgnored
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            // Checkbox or locked icon (independent tap target).
            if completion.isIgnored {
                Image(systemName: "lock.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    completion.isCompleted.toggle()
                    completion.partialUsage = ""  // Clear partial usage when toggling completed
                } label: {
                    Image(systemName: completion.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(completion.isCompleted ? Color.appLeaf : .secondary)
                }
                .buttonStyle(.plain)
            }

            // Tapping the rest of the row opens the detail sheet.
            Button {
                showDetail = true
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(catalogBenefit.name)
                                .font(.subheadline.weight(.semibold))
                                .strikethrough(completion.isCompleted || completion.isIgnored, color: .secondary)
                                .foregroundStyle(.primary)
                            if transactionDetected {
                                Image(systemName: "doc.text.magnifyingglass")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                        HStack(spacing: 6) {
                            Text(cardName)
                                .font(.caption)
                                .foregroundStyle(Color.appCoral)
                            if !completion.partialUsage.isEmpty {
                                Text("$\(completion.partialUsage)/$\(Int(catalogBenefit.dollarAmount)) used")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.appGiraffe)
                            }
                        }
                    }
                    .opacity(completion.isIgnored ? 0.5 : 1.0)

                    Spacer()

                    if catalogBenefit.dollarAmount > 0 {
                        Text(catalogBenefit.dollarAmount, format: .currency(code: "USD"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(completion.hasAnyUsage ? Color.appLeaf : .secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .opacity(completion.isIgnored ? 0.6 : 1.0)
        .background(completion.isIgnored ? Color.gray.opacity(0.1) : .clear)
        .cornerRadius(8)
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                withAnimation {
                    completion.isIgnored.toggle()
                }
            } label: {
                Label(
                    completion.isIgnored ? "Track" : "Ignore",
                    systemImage: completion.isIgnored ? "bell" : "bell.slash"
                )
            }
            .tint(completion.isIgnored ? Color.appCoral : Color.orange)
        }
        .sheet(isPresented: $showDetail) {
            BenefitDetailSheet(
                card: card,
                cardName: cardName,
                catalogBenefit: catalogBenefit,
                completion: completion,
                hasStatementMatch: hasStatementMatch
            )
        }
    }
}

// MARK: - Benefit Detail Sheet

/// Full detail for one benefit — everything that used to live inline in the
/// list row: description, mark-used, partial usage, anniversary (annual), reset
/// date, and the ignore/track toggle.
struct BenefitDetailSheet: View {
    let card: UserCard
    let cardName: String
    let catalogBenefit: CatalogBenefit
    @Bindable var completion: BenefitCompletion
    var hasStatementMatch: Bool = false

    @Environment(\.dismiss) private var dismiss
    @State private var showPartialUsageInput = false
    @State private var showAnniversaryDatePicker = false

    /// The statement transaction(s) the app thinks satisfied this benefit.
    private var matchedRows: [StatementRow] {
        StatementBenefitMatcher.matchingRows(card: card, completion: completion)
            .sorted { $0.transactionDate > $1.transactionDate }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(cardName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.appCoral)
                        if catalogBenefit.dollarAmount > 0 {
                            Text(catalogBenefit.dollarAmount, format: .currency(code: "USD"))
                                .font(.title2.weight(.bold))
                                .foregroundStyle(completion.hasAnyUsage ? Color.appLeaf : .primary)
                        }
                        Text(catalogBenefit.description)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        // Show exactly which transaction(s) the app matched, so
                        // the user can judge whether this benefit was really used.
                        if !matchedRows.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Transaction detected — did you use this?", systemImage: "doc.text.magnifyingglass")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.orange)
                                ForEach(matchedRows.prefix(5), id: \.persistentModelID) { row in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(row.transactionDescription)
                                                .font(.caption)
                                                .lineLimit(1)
                                            Text(row.transactionDate, format: .dateTime.month().day().year())
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(row.amount, format: .currency(code: "USD"))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if !completion.isIgnored {
                    Section {
                        Button {
                            completion.isCompleted.toggle()
                            completion.partialUsage = ""
                        } label: {
                            Label(
                                completion.isCompleted ? "Marked used — tap to undo" : "Mark as used",
                                systemImage: completion.isCompleted ? "checkmark.circle.fill" : "circle"
                            )
                            .foregroundStyle(completion.isCompleted ? Color.appLeaf : .primary)
                        }

                        if catalogBenefit.dollarAmount > 0 {
                            if !completion.partialUsage.isEmpty {
                                HStack {
                                    Label("Used $\(completion.partialUsage)/$\(Int(catalogBenefit.dollarAmount))", systemImage: "square.and.pencil")
                                        .font(.subheadline)
                                        .foregroundStyle(Color.appGiraffe)
                                    Spacer()
                                    Button("Clear") { completion.partialUsage = "" }
                                        .font(.caption)
                                        .buttonStyle(.borderless)
                                }
                            }
                            Button {
                                showPartialUsageInput = true
                            } label: {
                                Label(
                                    completion.partialUsage.isEmpty ? "Add partial usage" : "Edit partial usage",
                                    systemImage: "plus.circle"
                                )
                            }
                        }
                    }
                }

                if completion.benefitPeriod == .annually && !completion.isIgnored {
                    Section("Anniversary") {
                        if let startDate = completion.benefitStartDate {
                            HStack {
                                Label(startDate.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                                    .font(.subheadline)
                                    .foregroundStyle(.purple)
                                Spacer()
                                Button("Clear") { completion.benefitStartDate = nil }
                                    .font(.caption)
                                    .buttonStyle(.borderless)
                            }
                        }
                        Button {
                            showAnniversaryDatePicker = true
                        } label: {
                            Label(
                                completion.benefitStartDate == nil ? "Set anniversary date" : "Edit anniversary date",
                                systemImage: completion.benefitStartDate == nil ? "plus.circle" : "pencil.circle"
                            )
                        }
                    }
                }

                Section {
                    HStack {
                        Label("Resets", systemImage: "arrow.clockwise")
                        Spacer()
                        Text(completion.resetDate, style: .date)
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)

                    Button {
                        withAnimation { completion.isIgnored.toggle() }
                    } label: {
                        Label(
                            completion.isIgnored ? "Track this benefit" : "Ignore this benefit",
                            systemImage: completion.isIgnored ? "bell" : "bell.slash"
                        )
                        .foregroundStyle(completion.isIgnored ? Color.appCoral : Color.orange)
                    }
                }
            }
            .navigationTitle(catalogBenefit.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.appCoral)
                }
            }
            .sheet(isPresented: $showPartialUsageInput) {
                PartialUsageInputView(
                    completion: completion,
                    maxAmount: Int(catalogBenefit.dollarAmount),
                    isPresented: $showPartialUsageInput
                )
            }
            .sheet(isPresented: $showAnniversaryDatePicker) {
                AnniversaryDatePickerView(
                    completion: completion,
                    isPresented: $showAnniversaryDatePicker
                )
            }
        }
    }
}

// MARK: - Partial Usage Input Sheet

struct PartialUsageInputView: View {
    @Bindable var completion: BenefitCompletion
    let maxAmount: Int
    @Binding var isPresented: Bool
    @State private var inputValue: String = ""
    @FocusState private var isInputFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Partial Usage") {
                    HStack {
                        Text("$")
                            .font(.headline)
                        TextField("Amount used", text: $inputValue)
                            .keyboardType(.decimalPad)
                            .focused($isInputFocused)
                        Text("/ $\(maxAmount)")
                            .foregroundStyle(.secondary)
                    }
                    
                    if !inputValue.isEmpty, let amount = Double(inputValue), amount > 0 {
                        HStack {
                            Text("Usage: \(Int(amount * 100.0 / Double(maxAmount)))%")
                                .font(.caption)
                            Spacer()
                            if amount >= Double(maxAmount) {
                                Label("Full credit available!", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(Color.appLeaf)
                                    .font(.caption)
                            } else {
                                Label("Partial usage recorded", systemImage: "info.circle")
                                    .foregroundStyle(Color.appGiraffe)
                                    .font(.caption)
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                
                Section {
                    Text("Any amount of usage will prevent this benefit from being marked as missed. You can track partial redemption here for reference.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Record Usage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if !inputValue.isEmpty {
                            completion.partialUsage = inputValue
                            completion.isCompleted = false
                        }
                        isPresented = false
                    }
                    .disabled(inputValue.isEmpty || (Double(inputValue) ?? 0) <= 0)
                }
            }
            .onAppear {
                inputValue = completion.partialUsage
                isInputFocused = true
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Anniversary Date Picker

struct AnniversaryDatePickerView: View {
    @Bindable var completion: BenefitCompletion
    @Binding var isPresented: Bool
    @State private var selectedDate: Date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("Set Anniversary Date") {
                    DatePicker(
                        "Anniversary Date",
                        selection: $selectedDate,
                        displayedComponents: .date
                    )
                    
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(Color.appGiraffe)
                            .font(.caption)
                        Text("Benefits renew on this date each year")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                }
                
                Section("Example") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("If anniversary is Dec 15:")
                            .font(.caption.weight(.semibold))
                        Text("• Current year: Dec 15")
                            .font(.caption)
                        Text("• Next year: Dec 15")
                            .font(.caption)
                        Text("• And so on...")
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Annual Benefit Anniversary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        completion.benefitStartDate = selectedDate
                        // Recalculate the reset date based on the new anniversary
                        if completion.benefitPeriod == .annually {
                            completion.resetDate = completion.getNextAnniversaryDate()
                        }
                        isPresented = false
                    }
                }
            }
            .onAppear {
                selectedDate = completion.benefitStartDate ?? Date()
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Card Filter Sheet

struct CardFilterSheet: View {
    @Binding var selectedCardIds: Set<PersistentIdentifier>
    let userCards: [UserCard]
    @Binding var isPresented: Bool
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Select All / Deselect All buttons at top
                HStack(spacing: 12) {
                    Button(action: {
                        selectedCardIds = Set(userCards.map { $0.persistentModelID })
                    }) {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption.weight(.semibold))
                            Text("Select All")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.appCoral)
                        .foregroundStyle(.white)
                        .cornerRadius(8)
                    }
                    
                    Button(action: {
                        selectedCardIds.removeAll()
                    }) {
                        HStack {
                            Image(systemName: "circle")
                                .font(.caption.weight(.semibold))
                            Text("Deselect All")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.gray.opacity(0.3))
                        .foregroundStyle(.gray)
                        .cornerRadius(8)
                    }
                }
                .padding(12)
                
                Divider()
                
                // Card list
                List {
                    // Group cards by issuer
                    let cardsByIssuer = Dictionary(grouping: userCards) { $0.issuer }
                    let sortedIssuers = cardsByIssuer.keys.sorted()
                    
                    ForEach(sortedIssuers, id: \.self) { issuer in
                        Section(issuer) {
                            ForEach(cardsByIssuer[issuer] ?? [], id: \.persistentModelID) { card in
                                let isSelected = selectedCardIds.contains(card.persistentModelID)
                                
                                Button(action: {
                                    if isSelected {
                                        selectedCardIds.remove(card.persistentModelID)
                                    } else {
                                        selectedCardIds.insert(card.persistentModelID)
                                    }
                                }) {
                                    HStack {
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(isSelected ? Color.appCoral : Color.gray)
                                        Text(card.name)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                    }
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("Filter by Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        isPresented = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    BenefitsView(selectedTab: .constant(.benefits))
        .modelContainer(for: [UserCard.self, BenefitCompletion.self], inMemory: true)
}
