import UIKit

extension DiagnosticsReport {
    @MainActor
    static func snapshot(including selected: Set<Section>, screenshot: Data?) async throws -> Self {
        var lines: [Section: [String]] = [:]
        for section in Section.allCases where selected.contains(section) {
            switch section {
            case .environment:
                lines[section] = [
                    "Captured \(ISO8601DateFormatter().string(from: Date()))",
                    Bundle.main.bundleIdentifier ?? "Unknown app",
                    "Version \(UserInfo.getAppVersionInfo()?.detail ?? "?") (\(UserInfo.getAppBuildInfo()?.detail ?? "?"))",
                    "\(UserInfo.getDeviceModelInfo().detail), iOS \(UIDevice.current.systemVersion)",
                    "Locale \(Locale.current.identifier)"
                ]
            case .console:
                lines[section] = Array(ConsoleOutput.shared.getPrintAndNSLogOutput().suffix(500))
            case .stderr:
                lines[section] = Array(ConsoleOutput.shared.getErrorOutput().suffix(500))
            case .oslog:
                if #available(iOS 15, *) {
                    lines[section] = OSLogMonitor.shared.entries.suffix(500).map(\.formattedLine)
                } else {
                    lines[section] = ["Unavailable on this OS"]
                }
            case .events:
                lines[section] = EventBusSubscriber.shared.events.suffix(500).compactMap { event in
                    guard event.domain != .network else { return nil }
                    return "\(event.timestamp) [\(event.domain.rawValue)] \(event.summary)"
                }
            case .network:
                lines[section] = HttpDatasource.shared.httpModels.suffix(500).map {
                    request(method: $0.method, url: $0.url, status: $0.statusCode, duration: $0.totalDuration)
                }
            case .performance:
                var memory = PerformanceMemoryMonitor()
                memory.update(limit: 1)
                let usage = memory.current.map { String(format: "%.1f MiB", Double($0)) } ?? "Unavailable"
                lines[section] = [
                    "\(memory.metric.title) \(usage)",
                    "Thermal state \(UserInfo.getThermalStateInfo().detail)",
                    "System uptime \(Int(ProcessInfo.processInfo.systemUptime)) seconds"
                ]
            case .history:
                let history = NetworkSessionPersistenceManager.shared
                var summaries: [String] = []
                for session in try await history.fetchSessions() {
                    try Task.checkCancellation()
                    summaries.append("\(session.startedAt) · \(session.requestCount) requests")
                    let records = try await history.fetchRequestSummaries(for: session.id)
                    summaries += records.map {
                        request(method: $0.method, url: $0.url.flatMap(URL.init(string:)),
                                status: $0.statusCode, duration: $0.totalDuration)
                    }
                }
                lines[section] = summaries
            case .store:
                #if canImport(SwiftData)
                if #available(iOS 17, *) {
                    let manager = SwiftDataManager.shared
                    lines[section] = manager.getAvailableContexts().flatMap { context in
                        manager.getEntities(for: context).filter(\.isBrowsable).map {
                            "\($0.displayName) · \($0.objectCount) records"
                        }
                    }
                }
                #endif
            case .crashes, .screenshot:
                break
            }
        }
        let captured = lines
        return await Task.detached(priority: .userInitiated) {
            var report = Self(screenshot: selected.contains(.screenshot) ? screenshot : nil)
            report.sections = captured.mapValues(log)
            if selected.contains(.crashes) {
                let crashes = [CrashType.nsexception, .signal].flatMap { CrashManager.shared.recover(ofType: $0) }
                let traces = crashes.sorted { $0.details.date > $1.details.date }.prefix(5).flatMap {
                    ["\($0.details.date) \($0.type.rawValue) \($0.details.name)"] + $0.traces.prefix(32).map(\.title)
                }
                report.sections[.crashes] = log(traces)
            }
            return report
        }.value
    }
}
