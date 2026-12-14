import Foundation
import GRDB

public struct LearnedVocabularyRow: Identifiable, Codable, Hashable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "vocabulary_terms"

    public var id: String
    public var heard: String
    public var heardLower: String
    public var intended: String
    public var categoryRaw: String
    public var observations: Int
    public var isPromoted: Bool
    public var appsCSV: String
    public var lastSeenAt: Double

    public var category: VocabularyCategory {
        get { VocabularyCategory(rawValue: categoryRaw) ?? .learned }
        set { categoryRaw = newValue.rawValue }
    }

    public var appBundleIDs: [String] {
        get { appsCSV.split(separator: ",").map(String.init).filter { !$0.isEmpty } }
        set { appsCSV = newValue.joined(separator: ",") }
    }

    public var lastSeenDate: Date {
        Date(timeIntervalSince1970: lastSeenAt)
    }

    public init(
        id: String = UUID().uuidString,
        heard: String,
        intended: String,
        category: VocabularyCategory = .learned,
        observations: Int = 1,
        isPromoted: Bool = false,
        appBundleIDs: [String] = [],
        lastSeenDate: Date = Date()
    ) {
        self.id = id
        self.heard = heard
        self.heardLower = heard.lowercased()
        self.intended = intended
        self.categoryRaw = category.rawValue
        self.observations = observations
        self.isPromoted = isPromoted
        self.appsCSV = appBundleIDs.joined(separator: ",")
        self.lastSeenAt = lastSeenDate.timeIntervalSince1970
    }

    /// Time-decayed ranking score combining frequency (anti-poisoning capped at 25), recency (30-day half-life), and current-app affinity.
    public func rankingScore(forApp bundleID: String, now: Date = Date()) -> Double {
        let cappedObs = min(Double(observations), 25.0)
        let daysSince = max(0, now.timeIntervalSince(lastSeenDate) / 86_400.0)
        let decay = pow(0.5, daysSince / 30.0)
        let appBoost = (!bundleID.isEmpty && appBundleIDs.contains(bundleID)) ? 1.6 : 1.0
        return (1.0 + log2(1.0 + cappedObs)) * decay * appBoost
    }
}

public struct LearningEventRow: Codable, Sendable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "learning_events"

    public var id: String
    public var timestamp: Double
    public var wordsDictated: Int
    public var correctionsCount: Int
    public var bundleID: String
}

public struct LearningAnalyticsSnapshot: Sendable, Equatable {
    public let totalWordsDictated: Int
    public let totalCorrections: Int
    public let correctionsPer100Words: Double
    public let promotedTermCount: Int
    public let pendingSuggestionCount: Int

    public init(
        totalWordsDictated: Int = 0,
        totalCorrections: Int = 0,
        promotedTermCount: Int = 0,
        pendingSuggestionCount: Int = 0
    ) {
        self.totalWordsDictated = totalWordsDictated
        self.totalCorrections = totalCorrections
        self.correctionsPer100Words = totalWordsDictated > 0
            ? (Double(totalCorrections) / Double(totalWordsDictated)) * 100.0
            : 0
        self.promotedTermCount = promotedTermCount
        self.pendingSuggestionCount = pendingSuggestionCount
    }
}

/// SQLite WAL-mode learning & personalization store powered by GRDB (Spec Section 1 & 7).
public final class SQLiteLearningStore: @unchecked Sendable {
    private let dbQueue: DatabaseQueue

    public init(databaseURL: URL? = nil) throws {
        let url: URL
        if let databaseURL {
            url = databaseURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("Whisperloom", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            url = dir.appendingPathComponent("whisperloom.sqlite")
        }

        var config = Configuration()
        config.prepareDatabase { db in
            try db.execute(sql: "PRAGMA journal_mode = WAL;")
            try db.execute(sql: "PRAGMA synchronous = NORMAL;")
        }

        self.dbQueue = try DatabaseQueue(path: url.path, configuration: config)
        try Self.migrator.migrate(dbQueue)
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1_learning_schema") { db in
            try db.create(table: "vocabulary_terms", ifNotExists: true) { t in
                t.column("id", .text).primaryKey()
                t.column("heard", .text).notNull()
                t.column("heardLower", .text).notNull().unique()
                t.column("intended", .text).notNull()
                t.column("categoryRaw", .text).notNull()
                t.column("observations", .integer).notNull().defaults(to: 1)
                t.column("isPromoted", .boolean).notNull().defaults(to: false)
                t.column("appsCSV", .text).notNull().defaults(to: "")
                t.column("lastSeenAt", .double).notNull()
            }

            try db.create(table: "learning_events", ifNotExists: true) { t in
                t.column("id", .text).primaryKey()
                t.column("timestamp", .double).notNull()
                t.column("wordsDictated", .integer).notNull().defaults(to: 0)
                t.column("correctionsCount", .integer).notNull().defaults(to: 0)
                t.column("bundleID", .text).notNull().defaults(to: "")
            }

            try db.create(index: "idx_vocab_promoted", on: "vocabulary_terms", columns: ["isPromoted", "lastSeenAt"], ifNotExists: true)
            try db.create(index: "idx_events_ts", on: "learning_events", columns: ["timestamp"], ifNotExists: true)
        }
        return migrator
    }

    /// Records an observation of `(heard -> intended)` in SQLite.
    /// Explicit fixes promote immediately; implicit fixes promote at 2 observations or 1 strong proper-noun/jargon hit.
    @discardableResult
    public func recordObservation(
        heard: String,
        intended: String,
        category: VocabularyCategory = .learned,
        appBundleID: String = "",
        explicit: Bool,
        strongProperNounMatch: Bool = false
    ) -> LearnedVocabularyRow {
        let cleanHeard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanIntended = intended.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = cleanHeard.lowercased()
        let now = Date()

        do {
            return try dbQueue.write { db in
                if var existing = try LearnedVocabularyRow
                    .filter(Column("heardLower") == key)
                    .fetchOne(db) {
                    existing.intended = cleanIntended
                    existing.observations += 1
                    existing.lastSeenAt = now.timeIntervalSince1970
                    if !appBundleID.isEmpty, !existing.appBundleIDs.contains(appBundleID) {
                        var apps = existing.appBundleIDs
                        apps.append(appBundleID)
                        existing.appBundleIDs = apps
                    }
                    if explicit || existing.observations >= 2 || strongProperNounMatch {
                        existing.isPromoted = true
                    }
                    try existing.update(db)
                    return existing
                } else {
                    let row = LearnedVocabularyRow(
                        heard: cleanHeard,
                        intended: cleanIntended,
                        category: category,
                        observations: 1,
                        isPromoted: explicit || strongProperNounMatch,
                        appBundleIDs: appBundleID.isEmpty ? [] : [appBundleID],
                        lastSeenDate: now
                    )
                    try row.insert(db)
                    return row
                }
            }
        } catch {
            return LearnedVocabularyRow(heard: cleanHeard, intended: cleanIntended, category: category, isPromoted: explicit)
        }
    }

    public func fetchAllTerms() -> [LearnedVocabularyRow] {
        (try? dbQueue.read { db in
            try LearnedVocabularyRow
                .order(Column("isPromoted").desc, Column("lastSeenAt").desc)
                .fetchAll(db)
        }) ?? []
    }

    public func fetchPendingSuggestions() -> [LearnedVocabularyRow] {
        (try? dbQueue.read { db in
            try LearnedVocabularyRow
                .filter(Column("isPromoted") == false)
                .order(Column("observations").desc, Column("lastSeenAt").desc)
                .fetchAll(db)
        }) ?? []
    }

    /// Returns top promoted decoder-biasing terms ranked by recency, capped frequency, and current-app affinity.
    public func topBiasingTerms(forApp bundleID: String, limit: Int = 36) -> [LearnedVocabularyRow] {
        let promoted = (try? dbQueue.read { db in
            try LearnedVocabularyRow
                .filter(Column("isPromoted") == true)
                .fetchAll(db)
        }) ?? []
        let now = Date()
        return promoted
            .sorted { $0.rankingScore(forApp: bundleID, now: now) > $1.rankingScore(forApp: bundleID, now: now) }
            .prefix(limit)
            .map { $0 }
    }

    public func promote(id: String) {
        try? dbQueue.write { db in
            try db.execute(
                sql: "UPDATE vocabulary_terms SET isPromoted = 1, lastSeenAt = ? WHERE id = ?;",
                arguments: [Date().timeIntervalSince1970, id]
            )
        }
    }

    public func delete(id: String) {
        try? dbQueue.write { db in
            try db.execute(sql: "DELETE FROM vocabulary_terms WHERE id = ?;", arguments: [id])
        }
    }

    public func pruneStaleCandidates(olderThanDays staleDays: Double = 45) {
        let cutoff = Date().timeIntervalSince1970 - (staleDays * 86_400)
        try? dbQueue.write { db in
            try db.execute(
                sql: "DELETE FROM vocabulary_terms WHERE isPromoted = 0 AND lastSeenAt < ?;",
                arguments: [cutoff]
            )
        }
    }

    public func logDictationMetrics(wordsDictated: Int, correctionsCount: Int, bundleID: String) {
        let event = LearningEventRow(
            id: UUID().uuidString,
            timestamp: Date().timeIntervalSince1970,
            wordsDictated: wordsDictated,
            correctionsCount: correctionsCount,
            bundleID: bundleID
        )
        try? dbQueue.write { db in
            try event.insert(db)
        }
    }

    public func fetchAnalytics(lastDays: Double = 30) -> LearningAnalyticsSnapshot {
        let cutoff = Date().timeIntervalSince1970 - (lastDays * 86_400)
        return (try? dbQueue.read { db in
            let row = try Row.fetchOne(
                db,
                sql: "SELECT COALESCE(SUM(wordsDictated), 0) AS w, COALESCE(SUM(correctionsCount), 0) AS c FROM learning_events WHERE timestamp >= ?;",
                arguments: [cutoff]
            )
            let words: Int = row?["w"] ?? 0
            let corrections: Int = row?["c"] ?? 0
            let promoted = try LearnedVocabularyRow.filter(Column("isPromoted") == true).fetchCount(db)
            let pending = try LearnedVocabularyRow.filter(Column("isPromoted") == false).fetchCount(db)
            return LearningAnalyticsSnapshot(
                totalWordsDictated: words,
                totalCorrections: corrections,
                promotedTermCount: promoted,
                pendingSuggestionCount: pending
            )
        }) ?? LearningAnalyticsSnapshot()
    }
}
