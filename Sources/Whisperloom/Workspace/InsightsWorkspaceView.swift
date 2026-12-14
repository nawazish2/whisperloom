import AppKit
import Charts
import SwiftUI
import WhisperloomCore

struct InsightsWorkspaceView: View {
    @Environment(\.colorScheme) private var scheme
    let coordinator: WhisperloomSessionCoordinator
    @State private var rangeDays: Int = 7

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
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var grouped: [Date: [HistoryRecord]] = [:]
        for rec in filteredRecords {
            let day = cal.startOfDay(for: rec.timestamp)
            grouped[day, default: []].append(rec)
        }
        return (0..<rangeDays).reversed().compactMap { offset in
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
            let key = rec.bundleOrNameKey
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
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Insights")
                            .font(WhisperloomTheme.displayTitle(26))
                        Text("Local speech pace, Neural Engine latency, and personalization progress on this Mac.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Range", selection: $rangeDays) {
                        Text("7 Days").tag(7)
                        Text("30 Days").tag(30)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 156)
                }

                // 1. Headline Metric Strip
                let totalWords = filteredRecords.reduce(0) { $0 + $1.wordCount }
                let wpmRecords = filteredRecords.filter { $0.wordsPerMinute > 0 }
                let avgWPM = wpmRecords.isEmpty ? 0 : wpmRecords.reduce(0) { $0 + $1.wordsPerMinute } / wpmRecords.count
                let multiplier = avgWPM > 0 ? Double(avgWPM) / 44.0 : 0
                let analytics = coordinator.learningAnalytics

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        metricCard(title: "Words dictated", value: totalWords.formatted(), subtitle: "\(filteredRecords.count) sessions")
                        metricCard(
                            title: "Speaking pace",
                            value: avgWPM > 0 ? "\(avgWPM) wpm" : "—",
                            subtitle: multiplier >= 1.1 ? String(format: "%.1fx faster than typing", multiplier) : "vs 44 wpm typing"
                        )
                        metricCard(
                            title: "Median ANE speed",
                            value: coordinator.store.medianASRLatencyMs > 0 ? "\(coordinator.store.medianASRLatencyMs) ms" : "—",
                            subtitle: "0% GPU load"
                        )
                        metricCard(
                            title: "Corrections / 100w",
                            value: analytics.totalWordsDictated > 0 ? String(format: "%.1f", analytics.correctionsPer100Words) : "0.0",
                            subtitle: "\(analytics.promotedTermCount) terms learned"
                        )
                    }
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        GridRow {
                            metricCard(title: "Words dictated", value: totalWords.formatted(), subtitle: "\(filteredRecords.count) sessions")
                            metricCard(title: "Speaking pace", value: avgWPM > 0 ? "\(avgWPM) wpm" : "—", subtitle: "vs 44 wpm typing")
                        }
                        GridRow {
                            metricCard(title: "Median ANE speed", value: coordinator.store.medianASRLatencyMs > 0 ? "\(coordinator.store.medianASRLatencyMs) ms" : "—", subtitle: "0% GPU load")
                            metricCard(title: "Corrections / 100w", value: analytics.totalWordsDictated > 0 ? String(format: "%.1f", analytics.correctionsPer100Words) : "0.0", subtitle: "\(analytics.promotedTermCount) learned")
                        }
                    }
                }

                // 2. Daily Words Dictated Bar Chart
                WhisperloomSurface(padding: 18, cornerRadius: 12) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Words per day")
                                .font(.headline)
                            Spacer()
                            Text("Last \(rangeDays) days")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if filteredRecords.isEmpty {
                            Text("Dictate in any app to see your daily volume and speaking speed trends here.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(height: 150)
                                .frame(maxWidth: .infinity)
                        } else {
                            Chart(dailyBuckets) { bucket in
                                BarMark(
                                    x: .value("Day", bucket.date, unit: .day),
                                    y: .value("Words", bucket.words)
                                )
                                .foregroundStyle(Color.accentColor.gradient)
                                .cornerRadius(4)
                            }
                            .chartXAxis {
                                AxisMarks(values: .stride(by: .day, count: rangeDays > 10 ? 5 : 1)) { value in
                                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                                }
                            }
                            .frame(height: 168)
                        }
                    }
                }

                // 3. Speaking Pace (WPM) vs Typing Baseline
                let activeWPMDays = dailyBuckets.filter { $0.avgWPM > 0 }
                if !activeWPMDays.isEmpty {
                    WhisperloomSurface(padding: 18, cornerRadius: 12) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Speaking speed (WPM)")
                                    .font(.headline)
                                Spacer()
                                Text("Dashed line: 44 WPM average typing")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Chart {
                                RuleMark(y: .value("Typing Baseline", 44))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                    .foregroundStyle(.secondary.opacity(0.6))

                                ForEach(activeWPMDays) { bucket in
                                    LineMark(
                                        x: .value("Day", bucket.date, unit: .day),
                                        y: .value("WPM", bucket.avgWPM)
                                    )
                                    .interpolationMethod(.catmullRom)
                                    .foregroundStyle(Color.accentColor)
                                    .symbol(.circle)

                                    AreaMark(
                                        x: .value("Day", bucket.date, unit: .day),
                                        y: .value("WPM", bucket.avgWPM)
                                    )
                                    .interpolationMethod(.catmullRom)
                                    .foregroundStyle(Color.accentColor.opacity(0.12))
                                }
                            }
                            .frame(height: 150)
                        }
                    }
                }

                // 4. Top Apps Breakdown
                if !appBreakdowns.isEmpty {
                    let maxWords = max(1, appBreakdowns.first?.words ?? 1)
                    WhisperloomSurface(padding: 18, cornerRadius: 12) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Where you dictate")
                                .font(.headline)

                            VStack(spacing: 10) {
                                ForEach(appBreakdowns.prefix(6)) { app in
                                    InsightAppRow(app: app, maxWords: maxWords)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func metricCard(title: String, value: String, subtitle: String) -> some View {
        WhisperloomSurface(padding: 15, cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 22, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }
}

private extension HistoryRecord {
    var bundleOrNameKey: String {
        appBundleID.isEmpty ? appName : appBundleID
    }
}

private struct InsightAppRow: View {
    let app: InsightsWorkspaceView.AppBreakdown
    let maxWords: Int
    @State private var icon: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(app.appName)
                        .font(.callout.weight(.medium))
                    Spacer()
                    Text("\(app.words.formatted()) words")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if app.avgWPM > 0 {
                        Text("· \(app.avgWPM) wpm")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: max(6, geo.size.width * CGFloat(app.words) / CGFloat(maxWords)))
                    }
                }
                .frame(height: 5)
            }
        }
        .task(id: app.bundleID) {
            guard !app.bundleID.isEmpty,
                  let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else { return }
            icon = NSWorkspace.shared.icon(forFile: url.path)
        }
    }
}
