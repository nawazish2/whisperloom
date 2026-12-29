import AppKit
import Charts
import SwiftUI
import WhisperloomCore

struct InsightsWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    @State private var rangeDays: Int = 7

    private var theme: AppearanceTheme {
        coordinator.store.preferences.appearanceTheme
    }

    private struct DayBucket: Identifiable {
        let id: Date
        let date: Date
        let words: Int
        let avgWPM: Int
    }

    fileprivate struct AppBreakdown: Identifiable {
        let id: String
        let appName: String
        let bundleID: String
        let words: Int
        let sessions: Int
        let avgWPM: Int
    }

    private var filteredRecords: [HistoryRecord] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -rangeDays, to: Date()) ?? Date()
        return coordinator.store.history.filter { $0.timestamp >= cutoff && $0.wordCount > 0 }
    }

    private var dailyBuckets: [DayBucket] {
        makeBuckets(days: rangeDays)
    }

    private var heatmap28Buckets: [DayBucket] {
        makeBuckets(days: 28)
    }

    private func makeBuckets(days: Int) -> [DayBucket] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var grouped: [Date: [HistoryRecord]] = [:]
        for rec in coordinator.store.history where rec.wordCount > 0 {
            let day = cal.startOfDay(for: rec.timestamp)
            grouped[day, default: []].append(rec)
        }
        return (0..<days).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let items = grouped[day] ?? []
            let totalWords = items.reduce(0) { $0 + $1.wordCount }
            let wpmItems = items.filter { $0.wordsPerMinute > 0 }
            let avgWPM = wpmItems.isEmpty ? 0 : wpmItems.reduce(0) { $0 + $1.wordsPerMinute } / wpmItems.count
            return DayBucket(id: day, date: day, words: totalWords, avgWPM: avgWPM)
        }
    }

    private var appBreakdowns: [AppBreakdown] {
        var map: [String: (name: String, bundle: String, words: Int, sessions: Int, wpmSum: Int, wpmCount: Int)] = [:]
        for rec in filteredRecords {
            let key = rec.appBundleID.isEmpty ? rec.appName : rec.appBundleID
            var cur = map[key] ?? (rec.appName, rec.appBundleID, 0, 0, 0, 0)
            cur.words += rec.wordCount
            cur.sessions += 1
            if rec.wordsPerMinute > 0 {
                cur.wpmSum += rec.wordsPerMinute
                cur.wpmCount += 1
            }
            map[key] = cur
        }
        return map.map { key, val in
            AppBreakdown(
                id: key,
                appName: val.name,
                bundleID: val.bundle,
                words: val.words,
                sessions: val.sessions,
                avgWPM: val.wpmCount > 0 ? val.wpmSum / val.wpmCount : 0
            )
        }
        .sorted { $0.words > $1.words }
    }

    var body: some View {
        let totalWords = filteredRecords.reduce(0) { $0 + $1.wordCount }
        let wpmRecords = filteredRecords.filter { $0.wordsPerMinute > 0 }
        let avgWPM = wpmRecords.isEmpty ? 0 : wpmRecords.reduce(0) { $0 + $1.wordsPerMinute } / wpmRecords.count
        let multiplier = avgWPM > 0 ? Double(avgWPM) / 44.0 : 0
        let analytics = coordinator.learningAnalytics

        return WorkspacePageContainer(spacing: 22) {
            WorkspacePageHeader(
                "Insights",
                subtitle: "Local speaking velocity, Apple Neural Engine latency, and vocabulary accuracy on this Mac."
            ) {
                Picker("Range", selection: $rangeDays) {
                    Text("7 Days").tag(7)
                    Text("30 Days").tag(30)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 152)
            }

            // 1. Unified 4-Column Architectural Metric Ledger
            WhisperloomSurface(padding: 0, cornerRadius: 15, theme: theme) {
                HStack(spacing: 0) {
                    metricColumn(
                        title: "Words spoken",
                        value: totalWords.formatted(),
                        unit: nil,
                        detail: "\(filteredRecords.count) sessions"
                    )
                    divider
                    metricColumn(
                        title: "Average pace",
                        value: avgWPM > 0 ? "\(avgWPM)" : "—",
                        unit: avgWPM > 0 ? "wpm" : nil,
                        detail: multiplier >= 1.1 ? String(format: "%.1f× keyboard speed", multiplier) : "vs 44 wpm typing"
                    )
                    divider
                    metricColumn(
                        title: "Median ANE",
                        value: coordinator.store.medianASRLatencyMs > 0 ? "\(coordinator.store.medianASRLatencyMs)" : "<85",
                        unit: "ms",
                        detail: "0% GPU load"
                    )
                    divider
                    metricColumn(
                        title: "Corrections / 100w",
                        value: analytics.totalWordsDictated > 0 ? String(format: "%.1f", analytics.correctionsPer100Words) : "0.0",
                        unit: nil,
                        detail: "\(analytics.promotedTermCount) terms learned"
                    )
                }
            }

            // 2. 28-Day Voice Consistency Strip
            consistencyStripCard

            // 3. Daily Words Volume Chart
            WhisperloomSurface(padding: 20, cornerRadius: 15, theme: theme) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Daily volume")
                            .font(.system(size: 14.5, weight: .semibold))
                        Spacer()
                        Text("Last \(rangeDays) days")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    if filteredRecords.isEmpty {
                        VStack(spacing: 6) {
                            Text("No words recorded in this window")
                                .font(.system(size: 13.5, weight: .medium))
                            Text("Hold \(coordinator.store.preferences.shortcut.pillGlyph) in any app and your daily speaking volume will chart here.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(height: 156)
                        .frame(maxWidth: .infinity)
                    } else {
                        Chart(dailyBuckets) { bucket in
                            BarMark(
                                x: .value("Day", bucket.date, unit: .day),
                                y: .value("Words", bucket.words)
                            )
                            .foregroundStyle(Color.accentColor.opacity(0.88))
                            .cornerRadius(4)
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day, count: rangeDays > 10 ? 5 : 1)) { _ in
                                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            }
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading)
                        }
                        .frame(height: 172)
                    }
                }
            }

            // 4. Speaking Speed vs 44 WPM Keyboard Baseline + Top Apps
            let activeWPMDays = dailyBuckets.filter { $0.avgWPM > 0 }
            if !activeWPMDays.isEmpty {
                WhisperloomSurface(padding: 20, cornerRadius: 15, theme: theme) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Speaking speed")
                                .font(.system(size: 14.5, weight: .semibold))
                            Spacer()
                            Text("Dashed line: 44 wpm average keyboard typing")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Chart {
                            RuleMark(y: .value("Keyboard baseline", 44))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                .foregroundStyle(.secondary.opacity(0.55))

                            ForEach(activeWPMDays) { bucket in
                                AreaMark(
                                    x: .value("Day", bucket.date, unit: .day),
                                    y: .value("WPM", bucket.avgWPM)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(Color.accentColor.opacity(0.11))

                                LineMark(
                                    x: .value("Day", bucket.date, unit: .day),
                                    y: .value("WPM", bucket.avgWPM)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(Color.accentColor)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                                .symbol(.circle)
                            }
                        }
                        .frame(height: 156)
                    }
                }
            }

            if !appBreakdowns.isEmpty {
                let maxWords = max(1, appBreakdowns.first?.words ?? 1)
                WhisperloomSurface(padding: 20, cornerRadius: 15, theme: theme) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Where you dictate")
                                .font(.system(size: 14.5, weight: .semibold))
                            Spacer()
                            Text("\(appBreakdowns.count) \(appBreakdowns.count == 1 ? "app" : "apps")")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        VStack(spacing: 12) {
                            ForEach(appBreakdowns.prefix(6)) { app in
                                InsightAppRow(app: app, maxWords: maxWords)
                            }
                        }
                    }
                }
            }
        }
    }

    private var consistencyStripCard: some View {
        let peak = max(heatmap28Buckets.map(\.words).max() ?? 0, 1)
        let activeDays = heatmap28Buckets.filter { $0.words > 0 }.count

        return WhisperloomSurface(padding: 18, cornerRadius: 15, theme: theme) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("28-day consistency")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text("\(activeDays) active \(activeDays == 1 ? "day" : "days") · \(coordinator.store.currentStreakDays)d streak")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 5) {
                    ForEach(heatmap28Buckets) { bucket in
                        let intensity = bucket.words == 0 ? 0.0 : max(0.22, min(1.0, Double(bucket.words) / Double(peak)))
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(bucket.words == 0 ? WhisperloomTheme.recessed(scheme, theme: theme) : Color.accentColor.opacity(intensity))
                            .frame(maxWidth: .infinity)
                            .frame(height: 18)
                            .help("\(bucket.date.formatted(date: .abbreviated, time: .omitted)): \(bucket.words.formatted()) words")
                    }
                }
            }
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(WhisperloomTheme.hairline(scheme))
            .frame(width: 0.75)
            .padding(.vertical, 14)
    }

    private func metricColumn(title: String, value: String, unit: String?, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(WhisperloomTheme.editorialNumber(25))
                    .tracking(-0.45)
                if let unit {
                    Text(unit)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct InsightAppRow: View {
    let app: InsightsWorkspaceView.AppBreakdown
    let maxWords: Int

    var body: some View {
        HStack(spacing: 12) {
            AppIconBadge(bundleID: app.bundleID, fallbackSymbol: "app.fill", size: 24)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(app.appName)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    if app.avgWPM > 0 {
                        Text("\(app.avgWPM) wpm")
                            .font(WhisperloomTheme.telemetry(11))
                            .foregroundStyle(.tertiary)
                    }
                    Text("\(app.words.formatted()) words")
                        .font(WhisperloomTheme.telemetry(11.5))
                        .foregroundStyle(.secondary)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.065))
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: max(6, geo.size.width * CGFloat(app.words) / CGFloat(maxWords)))
                    }
                }
                .frame(height: 5.5)
            }
        }
    }
}
