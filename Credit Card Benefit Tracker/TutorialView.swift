//
//  TutorialView.swift
//  Credit Card Benefit Tracker
//
//  Created by Jacob Michalik on 5/20/26.
//

import SwiftUI
import SwiftData

// MARK: - Spotlight Registry
//
// Toolbar buttons report their actual on-screen frames (global coordinates)
// here so the tutorial spotlight lands exactly on them instead of relying on
// hardcoded estimates that break across devices and safe areas.
@Observable
final class TutorialSpotlightRegistry {
    static let shared = TutorialSpotlightRegistry()
    var frames: [String: CGRect] = [:]
    private init() {}
}

extension View {
    /// Reports this view's global frame to the tutorial spotlight registry
    /// under the given key, so the tutorial can highlight it precisely.
    func reportSpotlightFrame(_ key: String) -> some View {
        onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            TutorialSpotlightRegistry.shared.frames[key] = frame
        }
    }
}

// MARK: - Spotlight Cutout

/// Shape of the hole the tutorial punches in its dimming overlay.
enum SpotlightShapeKind {
    case circle        // round controls, e.g. toolbar buttons
    case roundedRect   // a whole section of the screen
}

/// A dimming overlay with an animated cut-out "spotlight" over `frame` (in
/// GLOBAL coordinates). The hole grows from small to full each time it appears
/// and carries a glowing ring, so the highlighted area is unmistakable and the
/// rest of the screen is clearly darkened.
private struct SpotlightCutout: View {
    let frame: CGRect
    let kind: SpotlightShapeKind
    let padding: CGFloat
    let screenSize: CGSize
    var dim: Double = 0.78

    @State private var reveal: CGFloat = 0.12

    /// The cut-out rect: a true circle (square bounds, sized to the longer edge
    /// so it clears a pill-shaped control) for `.circle`, or the padded element
    /// bounds for `.roundedRect`. Section rects are clamped to stay inside the
    /// screen (with a margin) so the ring's side lines are always visible.
    private var rect: CGRect {
        switch kind {
        case .circle:
            let side = max(frame.width, frame.height) + padding * 2
            return CGRect(x: frame.midX - side / 2, y: frame.midY - side / 2,
                          width: side, height: side)
        case .roundedRect:
            let margin: CGFloat = 12
            let padded = frame.insetBy(dx: -padding, dy: -padding)
            let left = max(padded.minX, margin)
            let right = min(padded.maxX, screenSize.width - margin)
            return CGRect(x: left, y: padded.minY,
                          width: max(0, right - left), height: padded.height)
        }
    }

    private var cutoutShape: AnyShape {
        switch kind {
        case .circle:      return AnyShape(Circle())
        case .roundedRect: return AnyShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    var body: some View {
        // Positioned from the top-leading corner in a safe-area-ignoring stack,
        // so offsets map directly to the reported global coordinates.
        ZStack(alignment: .topLeading) {
            Color.black.opacity(dim)

            cutoutShape
                .fill(Color.black)
                .frame(width: rect.width, height: rect.height)
                .scaleEffect(reveal)
                .offset(x: rect.minX, y: rect.minY)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .overlay(alignment: .topLeading) {
            cutoutShape
                .stroke(Color.white, lineWidth: 2.5)
                .frame(width: rect.width, height: rect.height)
                .scaleEffect(reveal)
                .offset(x: rect.minX, y: rect.minY)
                .shadow(color: Color.appCoral.opacity(0.9), radius: 10)
        }
        .ignoresSafeArea()
        .onAppear {
            reveal = 0.12
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                reveal = 1
            }
        }
    }
}

struct TutorialView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @AppStorage("hasCompletedTutorial") private var hasCompletedTutorial = false
    @AppStorage("isRedoingTutorial") private var isRedoingTutorial = false
    
    @State private var currentStep = 0
    @State private var dummyCards: [UserCard] = []
    @State private var showAddCard = false
    @State private var showGridView = false
    @State private var selectedCard: UserCard?
    @State private var selectedAddedCard: UserCard?
    @State private var cardCountBeforeTutorial = 0
    
    var body: some View {
        ZStack {
            // Main content based on step
            contentForStep(currentStep)
                .zIndex(0)
            
            // Tutorial overlay with highlight and instructions (not shown on final step)
            if currentStep != 17 {
                TutorialOverlay(
                    step: currentStep,
                    onContinue: handleContinue,
                    onSkip: skipTutorial,
                    dummyCards: dummyCards,
                    selectedCard: selectedCard,
                    selectedAddedCard: selectedAddedCard,
                    canContinue: canContinueStep(),
                    cardHasTransferPartners: selectedAddedCard.map { TransferPartnerCatalog.program(for: $0) != nil } ?? false
                )
                .zIndex(1)
            }
        }
        .onAppear {
            // Track how many cards existed before tutorial started
            let allCardsBefore = try? modelContext.fetch(FetchDescriptor<UserCard>())
            cardCountBeforeTutorial = allCardsBefore?.count ?? 0
        }
        .interactiveDismissDisabled(currentStep < 17) // Prevent swipe-to-dismiss during tutorial
    }
    
    @ViewBuilder
    private func contentForStep(_ step: Int) -> some View {
        switch step {
        case 0:
            // Welcome - Wallet tab with no cards
            CardsView()
        case 1:
            // Tap the plus - Wallet tab (bottom overlay, spotlight add button)
            CardsView()
        case 2:
            // Select a Card - Add card page
            AddCardView()
        case 3:
            // Switch to Grid View - Wallet tab (bottom overlay, spotlight toggle)
            CardsView()
        case 4:
            // Managing Your Cards - Wallet tab
            CardsView()
        case 5, 6, 7, 8:
            // Card detail: Earning Rates (5), Point value/CPP (6),
            // Transfer Partners (7), and Benefits by period (8) all live on the
            // same card-detail screen. Scroll it to the section each step
            // describes so the highlight is on screen.
            if let card = selectedAddedCard {
                let target: String? = {
                    switch step {
                    case 5: return "earnRates"
                    case 6: return "cpp"
                    case 8: return "benefits"
                    default: return nil
                    }
                }()
                CardTabsView(card: card, onDelete: nil, tutorialScrollTarget: target)
            } else {
                CardsView()
            }
        case 9:
            // Upload Statements - Wallet tab (bottom overlay, spotlight upload)
            CardsView()
        case 10:
            // Value tab - Overview (annual fee vs value recoup)
            DashboardView(initialTab: .overview)
        case 11:
            // Value tab - Benefits segment
            DashboardView(initialTab: .benefits)
        case 12:
            // Value tab - Spending segment
            DashboardView(initialTab: .spending)
        case 13:
            // Best Card Recommendations
            RecommendationsView()
        case 14:
            // Subscriptions - recurring charges
            SubscriptionsView()
        case 15:
            // Settings & Notifications
            SettingsView()
        case 16:
            // Linked Accounts & Plans (both live in Settings)
            SettingsView()
        case 17:
            // Thank you screen (no overlay)
            ThankYouView(onDone: {
                completeTutorial()
            })
        default:
            CardsView()
        }
    }
    
    /// Determines if the Continue button should be enabled for the current step
    private func canContinueStep() -> Bool {
        switch currentStep {
        case 2:
            // For step 2 (AddCardView), check if at least one card was added during tutorial
            let currentCardCount = (try? modelContext.fetch(FetchDescriptor<UserCard>()))?.count ?? 0
            
            if isRedoingTutorial {
                // If redoing from settings, allow continue if there are already cards OR if one was just added
                return currentCardCount > cardCountBeforeTutorial || currentCardCount > 0
            } else {
                // On first run, force user to add a card
                return currentCardCount > cardCountBeforeTutorial
            }
        default:
            return true
        }
    }
    
    private func handleContinue() {
        // Special logic for certain steps
        if currentStep == 2 {
            // After adding card, get the newly added card (sorted so .last is the newest)
            let allCards = try? modelContext.fetch(
                FetchDescriptor<UserCard>(sortBy: [SortDescriptor(\.dateAdded)])
            )
            if let cards = allCards, !cards.isEmpty {
                selectedAddedCard = cards.last
                dummyCards = cards
            }
        }
        
        currentStep += 1

        if currentStep > 17 {
            completeTutorial()
        }
    }
    
    private func skipTutorial() {
        completeTutorial()
    }
    
    private func completeTutorial() {
        hasCompletedTutorial = true
        isRedoingTutorial = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            dismiss()
        }
    }
}

// MARK: - Tutorial Overlay

struct TutorialOverlay: View {
    let step: Int
    let onContinue: () -> Void
    let onSkip: () -> Void
    let dummyCards: [UserCard]
    let selectedCard: UserCard?
    let selectedAddedCard: UserCard?
    let canContinue: Bool
    let cardHasTransferPartners: Bool

    // Drag state so the user can move the instruction card out of the way
    @State private var cardOffset: CGSize = .zero
    @State private var dragTranslation: CGSize = .zero

    private struct SpotlightTarget {
        let key: String
        let shape: SpotlightShapeKind
        let padding: CGFloat
    }

    /// Which on-screen region each step points at. Toolbar buttons get a circle;
    /// sections of a screen get a rounded square. Steps with no target just show
    /// the instruction card with no dimming.
    private func spotlightTarget(for step: Int) -> SpotlightTarget? {
        switch step {
        case 1: return SpotlightTarget(key: "addCard", shape: .circle, padding: 16)
        case 3: return SpotlightTarget(key: "gridToggle", shape: .circle, padding: 16)
        case 5: return SpotlightTarget(key: "tut.earnRates", shape: .roundedRect, padding: 6)
        case 6: return SpotlightTarget(key: "tut.cpp", shape: .roundedRect, padding: 6)
        case 7: return SpotlightTarget(key: "transferPartners", shape: .circle, padding: 16)
        case 8: return SpotlightTarget(key: "tut.benefits", shape: .roundedRect, padding: 6)
        case 9: return SpotlightTarget(key: "upload", shape: .circle, padding: 16)
        default: return nil
        }
    }

    /// The spotlight to draw for the current step, if a frame is available.
    /// Prefers the element's measured global frame (reported via
    /// `reportSpotlightFrame`); for the top toolbar buttons it falls back to a
    /// safe-area estimate. Section highlights only appear once measured, so a
    /// missing frame degrades to "instruction card only" rather than a blank
    /// dark screen.
    private func activeSpotlight(screenWidth: CGFloat, screenHeight: CGFloat, safeAreaTop: CGFloat)
        -> (rect: CGRect, shape: SpotlightShapeKind, padding: CGFloat)? {
        guard let target = spotlightTarget(for: step) else { return nil }

        // Transfer Partners (7): this conditional toolbar item doesn't report a
        // reliable frame, so use a fixed top-leading estimate — and only when
        // the card actually has transfer partners, so we never point at nothing.
        if step == 7 {
            guard cardHasTransferPartners,
                  let fallback = toolbarFallbackFrame(screenWidth: screenWidth, safeAreaTop: safeAreaTop)
            else { return nil }
            return (fallback, target.shape, target.padding)
        }

        if let measured = TutorialSpotlightRegistry.shared.frames[target.key],
           !measured.isEmpty,
           isOnScreen(measured, screenWidth: screenWidth, screenHeight: screenHeight) {
            return (measured, target.shape, target.padding)
        }
        // Fallback estimate only for the always-present top toolbar buttons
        // (1/3/9). Section steps show no spotlight until measured.
        if let fallback = toolbarFallbackFrame(screenWidth: screenWidth, safeAreaTop: safeAreaTop) {
            return (fallback, target.shape, target.padding)
        }
        return nil
    }

    /// Whether a reported frame actually sits within the screen. Toolbar items
    /// occasionally report stale/detached coordinates; reject those.
    private func isOnScreen(_ rect: CGRect, screenWidth: CGFloat, screenHeight: CGFloat) -> Bool {
        rect.midX >= 0 && rect.midX <= screenWidth &&
        rect.midY >= 0 && rect.midY <= screenHeight
    }

    /// Nav-bar estimates for the three toolbar-button steps, used only until the
    /// button reports its real frame. (center ≈ safeAreaTop + 22)
    private func toolbarFallbackFrame(screenWidth: CGFloat, safeAreaTop: CGFloat) -> CGRect? {
        let centerY = safeAreaTop + 22
        let size: CGFloat = 36
        func frame(centerX: CGFloat) -> CGRect {
            CGRect(x: centerX - size / 2, y: centerY - size / 2, width: size, height: size)
        }
        switch step {
        case 1: return frame(centerX: screenWidth - 30)
        case 3: return frame(centerX: 76)
        case 7: return frame(centerX: 36)   // Transfer Partners (top-leading)
        case 9: return frame(centerX: screenWidth - 78)
        default: return nil
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let screenWidth = geometry.size.width
            let screenHeight = geometry.size.height
            let safeAreaTop = geometry.safeAreaInsets.top
            // Read the frame during body evaluation so @Observable registry
            // updates trigger a re-render.
            let spot = activeSpotlight(screenWidth: screenWidth, screenHeight: screenHeight, safeAreaTop: safeAreaTop)
            // Spotlit steps keep the card at the bottom so it clears the highlight.
            // Exception: the Benefits list (step 8) runs off the bottom of the
            // screen, so a bottom card would cover it — put that one at the top.
            // No spotlight → top, as before.
            let cardAtTop = (spot == nil) || step == 8

            ZStack {
                if let spot {
                    SpotlightCutout(frame: spot.rect, kind: spot.shape, padding: spot.padding,
                                    screenSize: CGSize(width: screenWidth, height: screenHeight))
                        .id(step) // re-run the grow animation on every new step
                }

                VStack {
                    if cardAtTop {
                        instructionCard
                        Spacer()
                    } else {
                        Spacer()
                        instructionCard
                    }
                }
            }
        }
        .onChange(of: step) { _, _ in
            // New step: return the card to its default position
            cardOffset = .zero
            dragTranslation = .zero
        }
    }

    private var cardDragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                dragTranslation = value.translation
            }
            .onEnded { value in
                cardOffset.width += value.translation.width
                cardOffset.height += value.translation.height
                dragTranslation = .zero
            }
    }

    /// Compact instruction card with title, description, and Skip/Continue on one row.
    /// Draggable so the user can move it aside to see the content behind it.
    private var instructionCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Grab handle hint
            HStack {
                Spacer()
                Capsule()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: 32, height: 4)
                Spacer()
            }

            Text(stepTitle(step))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)

            Text(stepDescription(step))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(8)

            HStack {
                Button(action: onSkip) {
                    Text("Skip")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.15))
                        .clipShape(Capsule())
                }

                Spacer()

                Button(action: onContinue) {
                    HStack(spacing: 4) {
                        Text("Continue")
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(canContinue ? Color.appCoralDark : Color.appCoralDark.opacity(0.5))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(canContinue ? Color.white : Color.white.opacity(0.4))
                    .clipShape(Capsule())
                }
                .disabled(!canContinue)
            }
        }
        .padding(12)
        .background(Color.appCoral.opacity(0.92))
        .cornerRadius(12)
        .frame(maxWidth: 340)
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .offset(
            x: cardOffset.width + dragTranslation.width,
            y: cardOffset.height + dragTranslation.height
        )
        .gesture(cardDragGesture)
    }
    
    private func stepTitle(_ step: Int) -> String {
        switch step {
        case 0: return "Welcome to Credit Card Benefit Tracker!"
        case 1: return "Adding Your First Card"
        case 2: return "Add Your Cards"
        case 3: return "Grid View & Filters"
        case 4: return "Managing Your Cards"
        case 5: return "Card Details & Earn Rates"
        case 6: return "Point Value (CPP)"
        case 7: return "Transfer Partners"
        case 8: return "Card Benefits"
        case 9: return "Upload Statements"
        case 10: return "Value: Recoup Your Fees"
        case 11: return "Value: Browse Benefits"
        case 12: return "Value: Spending Breakdown"
        case 13: return "Best Card"
        case 14: return "Subscriptions"
        case 15: return "Settings & Notifications"
        case 16: return "Link Cards & Plans"
        default: return "Tutorial"
        }
    }
    
    private func stepDescription(_ step: Int) -> String {
        switch step {
        case 0: return "The Wallet tab holds all your cards — this app tracks their benefits, points, and statement credits so you get the most from every card. Tip: drag this box aside anytime it covers something. Let's add your first card!"
        case 1: return "Tap the plus (+) in the top-right to add a card. (The gear next to it opens Settings — more on that later.)"
        case 2: return "Search the catalog and add as many cards as you like — you need at least one to continue. You can add or remove cards anytime."
        case 3: return "Tap the toggle in the top-left to switch between the stacked and grid layouts. The filter menu (top-right) can also hide your no-fee cards."
        case 4: return "In grid view, tap a card, then use the delete button to remove it — you'll get a confirmation first."
        case 5: return "Tap any card to open its details. The Earning Rates tab lists every spending category and its multiplier, and shows how the card's claimed value so far stacks up against its annual fee."
        case 6: return "On cards that earn points, the Earning Rates tab shows a Point value (CPP) — cents per point — with the program's target and a realistic range. Cash back is a flat 1¢; transferable points are usually worth most via airline/hotel partners, least as cash or gift cards."
        case 7: return "If a card earns transferable points, a Transfer Partners button appears in the top-left of its detail screen. Tap it to see every airline and hotel partner and its transfer ratio, so you know where your points stretch furthest."
        case 8: return "Switch to the Benefits tab to see each card's benefits grouped by period — Monthly, Quarterly, Semi-Annual, and Annual — so nothing slips by unused."
        case 9: return "Open the ••• menu (top-right) and choose Upload statement to import a PDF or CSV — or share a statement PDF straight into the app. Transactions are auto-categorized, and statement credits are matched to benefits (high-confidence ones auto-check, and you can review the matches before they're applied)."
        case 10: return "The Value tab's Overview shows how much each card has recouped against its annual fee. Use the filter to pick a period, choose which cards to include, and set what counts (benefits used and/or points from spend). Tap a card for its breakdown — your filters carry across the Value tabs."
        case 11: return "Benefits lets you search every benefit across your cards, see what's expiring soon and the value left, and mark benefits as used. It shares the same card and period filters as Overview."
        case 12: return "Spending breaks down your statement spend by category over any date range. Filter by card and tap a category to see its transactions."
        case 13: return "Best Card ranks your cards for each spending category. Cash-back cards show an exact % back; points cards show a multiplier with an estimated range — tap a category for the low-to-high value, since points can be worth more or less. Filter by cash-back vs points, or exclude restricted portal rates."
        case 14: return "The Subscriptions tab auto-detects recurring charges from your statements. Swipe to ignore ones you don't want tracked — you can revisit them in the ignored list."
        case 15: return "Open Settings from the gear in the top-right of Wallet — a red dot flags unread alerts like completed periods, recouped fees, or missed benefits. Set per-card notifications, review missed benefits, add a home-screen widget, and restart this tutorial anytime."
        case 16: return "Prefer not to upload statements? In Settings → Linked Accounts, securely connect a card to import transactions automatically — your bank login happens only inside Stripe, never in the app. Linking needs Concierge Premium ($2.99/mo, 5 cards) or Max ($5.99/mo, 15 cards); your first 7 days are free. Manual upload stays free forever."
        default: return "Tutorial step"
        }
    }
}


// MARK: - Thank You View

struct ThankYouView: View {
    let onDone: () -> Void
    
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 80))
                .foregroundStyle(Color.appLeaf)
            
            VStack(spacing: 12) {
                Text("Thank You!")
                    .font(.title.weight(.bold))
                
                Text("You're all set to start managing your credit card benefits.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            
            Spacer()
            
            Button(action: onDone) {
                Text("Get Started")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.appCoral)
                    .foregroundStyle(.white)
                    .cornerRadius(10)
            }
        }
        .padding(40)
        .background(Color(.systemGroupedBackground))
    }
}

#Preview {
    TutorialView()
        .modelContainer(for: UserCard.self, inMemory: true)
        .environmentObject(SubscriptionManager())
}
