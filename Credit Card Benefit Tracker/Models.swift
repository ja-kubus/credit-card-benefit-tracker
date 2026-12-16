//
//  Models.swift
//  Credit Card Benefit Tracker
//
//  Created by Jacob Michalik on 4/20/26.
//

import Foundation
import SwiftUI
import SwiftData

// MARK: - Benefit Category

enum BenefitCategory: String, Codable, CaseIterable {
    case dining         = "Dining"
    case travel         = "Travel"
    case entertainment  = "Entertainment"
    case shopping       = "Shopping"
    case miscellaneous  = "Miscellaneous"
    
    var color: Color {
        switch self {
        case .dining:        return Color(red: 1.0, green: 0.7, blue: 0.5)   // Warm orange
        case .travel:        return Color(red: 0.4, green: 0.8, blue: 1.0)   // Sky blue
        case .entertainment: return Color(red: 0.9, green: 0.5, blue: 0.8)   // Purple-pink
        case .shopping:      return Color(red: 0.6, green: 1.0, blue: 0.6)   // Green
        case .miscellaneous: return Color(red: 0.8, green: 0.8, blue: 0.8)   // Gray
        }
    }
}

// MARK: - Benefit Period

enum BenefitPeriod: String, Codable, CaseIterable {
    case monthly       = "Monthly"
    case quarterly     = "Quarterly"
    case semiAnnually  = "Semi-Annually"
    case annually      = "Annually"

    /// Returns the next reset date after `from` for this period.
    func nextResetDate(from date: Date = Date()) -> Date {
        var cal = Calendar.current
        cal.timeZone = TimeZone.current
        switch self {
        case .monthly:
            return cal.date(byAdding: .month, value: 1, to: cal.startOfMonth(for: date))!
        case .quarterly:
            return cal.startOfNextQuarter(for: date)
        case .semiAnnually:
            return cal.startOfNextHalf(for: date)
        case .annually:
            let year = cal.component(.year, from: date)
            return cal.date(from: DateComponents(year: year + 1, month: 1, day: 1))!
        }
    }
}

private extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        let comps = dateComponents([.year, .month], from: date)
        return self.date(from: comps)!
    }

    func startOfNextQuarter(for date: Date) -> Date {
        let month = component(.month, from: date)
        let year  = component(.year, from: date)
        let nextQMonth: Int
        let nextQYear: Int
        switch month {
        case 1...3:  nextQMonth = 4;  nextQYear = year
        case 4...6:  nextQMonth = 7;  nextQYear = year
        case 7...9:  nextQMonth = 10; nextQYear = year
        default:     nextQMonth = 1;  nextQYear = year + 1
        }
        return self.date(from: DateComponents(year: nextQYear, month: nextQMonth, day: 1))!
    }

    func startOfNextHalf(for date: Date) -> Date {
        let month = component(.month, from: date)
        let year  = component(.year, from: date)
        if month <= 6 {
            return self.date(from: DateComponents(year: year, month: 7, day: 1))!
        } else {
            return self.date(from: DateComponents(year: year + 1, month: 1, day: 1))!
        }
    }
}

// MARK: - Catalog Types (not persisted)

struct CatalogBenefit: Identifiable, Codable, Hashable {
    let id: UUID
    let name: String
    let description: String
    let dollarAmount: Double
    let period: BenefitPeriod
    let category: BenefitCategory

    init(id: UUID = UUID(), name: String, description: String, dollarAmount: Double, period: BenefitPeriod, category: BenefitCategory = .miscellaneous) {
        self.id          = id
        self.name        = name
        self.description = description
        self.dollarAmount = dollarAmount
        self.period      = period
        self.category    = category
    }
}

struct CatalogCard: Identifiable, Hashable {
    let id: String          // stable unique ID used as catalogCardID
    let name: String
    let issuer: String
    let annualFee: Double
    let imageName: String
    let accentColor: String // hex string e.g. "#A8A9AD"
    let benefits: [CatalogBenefit]

    init(name: String, issuer: String, annualFee: Double, imageName: String, accentColor: String, benefits: [CatalogBenefit]) {
        self.id          = "\(issuer)_\(name)".lowercased().replacingOccurrences(of: " ", with: "_")
        self.name        = name
        self.issuer      = issuer
        self.annualFee   = annualFee
        self.imageName   = imageName
        self.accentColor = accentColor
        self.benefits    = benefits
    }
}

// MARK: - SwiftData Models

@Model
final class UserCard {
    var catalogCardID: String
    var name: String
    var issuer: String
    var annualFee: Double
    var imageName: String
    var accentColor: String
    var dateAdded: Date
    var notificationsEnabled: Bool = true
    var manualClaimedValue: Double = 0
    // The date the annual fee is first charged (for no-fee cards: the card-open
    // date). The fee "year" for recoup analysis runs from the most recent
    // anniversary of this date, so cards opened mid-year aren't measured against
    // a misleading Jan 1 start.
    var feeAnniversaryDate: Date? = nil
    // Running total of benefit value used within the current fee year. Benefits
    // reset on their calendar periods; when one resets after being used, its
    // value is banked here so the full fee-year usage is captured (not just the
    // current in-progress period). Reset to 0 at each fee anniversary.
    var feeYearBenefitUsage: Double = 0
    // The fee-year start this accumulator currently belongs to (for rollover).
    var feeYearUsageAnchor: Date? = nil

    @Relationship(deleteRule: .cascade, inverse: \BenefitCompletion.card) var completions: [BenefitCompletion] = []
    @Relationship(deleteRule: .cascade) var statements: [Statement] = []

    /// Start of the current fee year: the most recent anniversary of
    /// `feeAnniversaryDate` on or before today. Falls back to a rolling
    /// 12-month window when the date hasn't been set.
    var currentFeeYearStart: Date {
        let cal = Calendar.current
        let now = Date()
        guard let anchor = feeAnniversaryDate else {
            return cal.date(byAdding: .year, value: -1, to: now) ?? now
        }
        let comps = cal.dateComponents([.month, .day], from: anchor)
        // Anniversary in the current calendar year.
        var thisYear = DateComponents()
        thisYear.year = cal.component(.year, from: now)
        thisYear.month = comps.month
        thisYear.day = comps.day
        if let candidate = cal.date(from: thisYear) {
            if candidate <= now { return candidate }
            // Anniversary hasn't happened yet this year → last year's.
            return cal.date(byAdding: .year, value: -1, to: candidate) ?? candidate
        }
        return cal.date(byAdding: .year, value: -1, to: now) ?? now
    }

    /// Reset the per-fee-year recoup inputs when a new fee year begins: the
    /// benefit-usage accumulator and the prior-history value (a one-time
    /// pre-app catch-up that only applies to the fee year it was entered in).
    func rollFeeYearIfNeeded() {
        let start = currentFeeYearStart
        if let anchor = feeYearUsageAnchor {
            if !Calendar.current.isDate(anchor, inSameDayAs: start) {
                feeYearBenefitUsage = 0
                manualClaimedValue = 0
                feeYearUsageAnchor = start
            }
        } else {
            feeYearUsageAnchor = start
        }
    }

    /// Bank benefit value used this fee year (called when a used benefit resets).
    func accrueBenefitUsage(_ amount: Double) {
        guard amount > 0 else { return }
        rollFeeYearIfNeeded()
        feeYearBenefitUsage += amount
    }

    init(from catalog: CatalogCard) {
        self.catalogCardID = catalog.id
        self.name          = catalog.name
        self.issuer        = catalog.issuer
        self.annualFee     = catalog.annualFee
        self.imageName     = catalog.imageName
        self.accentColor   = catalog.accentColor
        self.dateAdded     = Date()
    }
}

@Model
final class BenefitCompletion {
    var cardID: String
    var benefitID: String
    var benefitName: String
    var benefitDescription: String
    var dollarAmount: Double
    var period: String          // BenefitPeriod.rawValue
    var isCompleted: Bool
    var resetDate: Date
    var missedCount: Int = 0    // Tracks how many times benefit wasn't used before reset
    var partialUsage: String = ""  // e.g., "250" for $250 used out of available
    var isIgnored: Bool = false    // When true, benefit is not counted in missed notifications
    var benefitStartDate: Date?     // Anniversary date for annual benefits (e.g., card opening date)
    // uploadHash of the statement whose transactions auto-checked this benefit
    // (via the Benefits Found review). Empty for manual check-offs. Used to
    // undo the check-off if that statement is later deleted.
    var autoCheckSourceHash: String = ""
    // Set when the user reverts an automatic check-off from the notification
    // center. Blocks re-auto-checking the same benefit for the current cycle;
    // cleared on period reset so a fresh period can auto-detect again.
    var autoCheckReverted: Bool = false
    // Inverse of UserCard.completions, so a benefit can bank its used value onto
    // its card's fee-year accumulator when it resets.
    var card: UserCard?

    init(cardID: String, benefit: CatalogBenefit) {
        self.cardID             = cardID
        self.benefitID          = benefit.id.uuidString
        self.benefitName        = benefit.name
        self.benefitDescription = benefit.description
        self.dollarAmount       = benefit.dollarAmount
        self.period             = benefit.period.rawValue
        self.isCompleted        = false
        self.resetDate          = benefit.period.nextResetDate()
        self.partialUsage       = ""
        self.isIgnored          = false
        self.benefitStartDate   = nil
    }

    var benefitPeriod: BenefitPeriod {
        BenefitPeriod(rawValue: period) ?? .annually
    }
    
    /// Returns true if the benefit has any usage (completed or partial usage entered)
    var hasAnyUsage: Bool {
        isCompleted || !partialUsage.trimmingCharacters(in: .whitespaces).isEmpty
    }
    
    /// For annual benefits, calculates the next reset date based on the anniversary date
    func getNextAnniversaryDate(from date: Date = Date()) -> Date {
        guard benefitPeriod == .annually, let startDate = benefitStartDate else {
            return benefitPeriod.nextResetDate(from: date)
        }
        
        let calendar = Calendar.current
        let startMonth = calendar.component(.month, from: startDate)
        let startDay = calendar.component(.day, from: startDate)
        let currentYear = calendar.component(.year, from: date)
        
        // Try to create anniversary date this year
        var components = DateComponents(year: currentYear, month: startMonth, day: startDay)
        if let anniversaryThisYear = calendar.date(from: components), anniversaryThisYear > date {
            return anniversaryThisYear
        }
        
        // Otherwise, use next year
        components.year = currentYear + 1
        return calendar.date(from: components) ?? benefitPeriod.nextResetDate(from: date)
    }

    /// Resets the checkbox if the current date has passed the resetDate.
    /// Increments missedCount if the benefit was not completed before reset (and not ignored).
    func resetIfNeeded() {
        var iterations = 0
        // Loop to catch up if multiple periods elapsed since the app was last opened.
        // Safety cap prevents infinite loops on corrupt reset dates.
        while Date() >= resetDate && iterations < 60 {
            iterations += 1
            if !isIgnored {
                if hasAnyUsage {
                    // Bank the value used this period onto the card's fee-year total
                    // before clearing it, so full fee-year usage is captured.
                    let used = isCompleted
                        ? dollarAmount
                        : (Double(partialUsage.trimmingCharacters(in: .whitespaces)) ?? 0)
                    card?.accrueBenefitUsage(used)
                } else {
                    // Unused and not ignored → a missed benefit.
                    missedCount += 1
                }
            }
            isCompleted = false
            partialUsage = ""
            // A new period starts fresh: forget which statement auto-checked it
            // and allow auto-detection to run again.
            autoCheckSourceHash = ""
            autoCheckReverted = false

            // Use anniversary date for annual benefits if set, otherwise use period-based reset
            if benefitPeriod == .annually, let _ = benefitStartDate {
                resetDate = getNextAnniversaryDate(from: resetDate)
            } else {
                resetDate = benefitPeriod.nextResetDate(from: resetDate)
            }
        }
    }
}

// MARK: - Statement Data Models

@Model
final class Statement {
    var cardID: String
    var fileName: String
    var uploadDate: Date
    var statementMonth: Date  // For organizing statements by month/year
    var uploadHash: String    // Hash to prevent duplicate uploads
    var issuers: String       // Store as string for now
    // For statements imported from a linked (Stripe) account: the Stripe
    // Financial Connections account id this statement's transactions came from.
    // nil for manually uploaded statements. Lets linked data be re-parented to a
    // different card without losing the tie to its source account.
    var linkedAccountId: String? = nil

    @Relationship(deleteRule: .cascade) var rows: [StatementRow] = []

    init(cardID: String, fileName: String, issuer: String) {
        self.cardID = cardID
        self.fileName = fileName
        let now = Date()
        self.uploadDate = now
        self.statementMonth = now
        let hashInput = "\(cardID)_\(fileName)_\(now.timeIntervalSince1970)"
        self.uploadHash = String(hashInput.hashValue)
        self.issuers = issuer
    }
}

/// Persistent mapping from a linked (Stripe) account to the wallet card the user
/// assigned it to. Survives re-syncs so imported transactions always attribute
/// to the same card. `catalogCardID` matches `UserCard.catalogCardID`.
@Model
final class LinkedAccountMap {
    @Attribute(.unique) var accountId: String
    var catalogCardID: String
    var accountDisplayName: String
    var institution: String
    var lastFour: String

    init(accountId: String, catalogCardID: String, accountDisplayName: String = "", institution: String = "", lastFour: String = "") {
        self.accountId = accountId
        self.catalogCardID = catalogCardID
        self.accountDisplayName = accountDisplayName
        self.institution = institution
        self.lastFour = lastFour
    }
}

@Model
final class StatementRow {
    var transactionDate: Date
    var category: String      // e.g., "Restaurants", "Supermarkets", "Flights", "Hotels", "Other"
    var amount: Double        // Dollar amount spent
    var transactionDescription: String   // Optional description from statement

    init(transactionDate: Date, category: String, amount: Double, transactionDescription: String = "") {
        self.transactionDate = transactionDate
        self.category = category
        self.amount = amount
        self.transactionDescription = transactionDescription
    }
}

// MARK: - Earning Rate Model

// This represents a multiplier for earning points
struct EarningRate: Codable {
    let multiplier: Double  // e.g., 4.0 for 4x points
    let category: String    // e.g., "Restaurants", "Flights"
    let description: String // Full description from catalog
    
    init(multiplier: Double, category: String, description: String) {
        self.multiplier = multiplier
        self.category = category
        self.description = description
    }
}

/// A persisted in-app event notification (e.g. a benefit period completed, or a
/// card's annual fee was recouped). Shown as a banner when created and kept in
/// the Notifications Center until cleared. `isRead` drives the Settings red dot.
@Model
final class AppNotification {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var kind: String = ""        // "periodCompleted" | "feeRecouped"
    var title: String = ""
    var message: String = ""
    var cardName: String = ""
    var dedupKey: String = ""    // uniqueness so an event fires only once per cycle
    var isRead: Bool = false
    // For "autoDetected" notifications: identifies the benefit completion so the
    // user can revert the auto-check from the notification center.
    var benefitCardID: String = ""   // UserCard.catalogCardID
    var benefitName: String = ""

    init(kind: String, title: String, message: String, cardName: String, dedupKey: String, isRead: Bool = false, benefitCardID: String = "", benefitName: String = "") {
        self.id = UUID()
        self.createdAt = Date()
        self.kind = kind
        self.title = title
        self.message = message
        self.cardName = cardName
        self.dedupKey = dedupKey
        self.isRead = isRead
        self.benefitCardID = benefitCardID
        self.benefitName = benefitName
    }
}

@Model
final class NotificationSettings {
    var notificationsEnabled: Bool = true
    var rememberNotificationPreference: Bool = false
    
    init() {}
}

// MARK: - Color Helper

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255, opacity: Double(a)/255)
    }
}
