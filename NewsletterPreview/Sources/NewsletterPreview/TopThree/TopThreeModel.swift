import Foundation
import Observation

/// The Most Watched window's state: which stretch of time to count, how to rank,
/// what's left out, and any posters swapped in. Ranking and drawing are
/// make_top_three.py's job.
@MainActor
@Observable
final class TopThreeModel {
    enum Period: String, CaseIterable, Identifiable {
        case sinceLastNewsletter, recentDays, yearToDate, custom

        var id: String { rawValue }

        var title: String {
            switch self {
            case .sinceLastNewsletter: "Since the Last Newsletter"
            case .recentDays: "Recent Days"
            case .yearToDate: "Year to Date"
            case .custom: "Custom Range"
            }
        }
    }

    enum Ranking: String, CaseIterable, Identifiable {
        case viewers, plays, time

        var id: String { rawValue }

        var title: String {
            switch self {
            case .viewers: "Viewers"
            case .plays: "Plays"
            case .time: "Watch Time"
            }
        }

        var help: String {
            switch self {
            case .viewers: "Rank by how many people finished it, then how far others got"
            case .plays: "Rank by number of plays"
            case .time: "Rank by hours watched"
            }
        }
    }

    enum Phase: Equatable {
        case loading
        case ready
        case failed(String)
    }

    /// Everything that changes what the script counts. The window reloads when it changes.
    struct Query: Equatable {
        var period: Period
        var days: Int
        var start: Date
        var end: Date
        var ranking: Ranking
    }

    /// How many each image can show. The numbers only go up to ten.
    static let counts = [3, 5, 10]

    var period = Period.sinceLastNewsletter
    var days = 30
    var start = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    var end = Date.now
    var ranking = Ranking.viewers
    /// How many of each to show: three side by side, or more in two columns.
    var count = 3

    private(set) var phase = Phase.loading
    private(set) var list: TopThreeList?
    /// The settings `list` was ranked with, to go back to if a reload is cancelled.
    private(set) var loadedQuery: Query?
    /// Rating keys left out, so the next one moves up.
    private(set) var excluded: Set<String> = []
    /// Poster files chosen for items, by rating key.
    private(set) var posterFiles: [String: URL] = [:]
    private(set) var isDrawing = false
    /// How far the current load or draw has got, as the script reports it.
    private(set) var progress: ScriptRunner.Progress?
    /// Which run the progress belongs to, so a stopped one can't move the bar.
    private var runID = 0
    /// Why the images couldn't be drawn.
    private(set) var drawError: String?

    private let preview: PreviewModel
    /// The newsletter's folder, where the images go. Nil until it's saved.
    let folder: URL?

    init(preview: PreviewModel, folder: URL?) {
        self.preview = preview
        self.folder = folder
    }

    /// Only the settings the chosen period uses, so changing the others doesn't reload.
    var query: Query {
        Query(period: period,
              days: period == .recentDays ? days : 0,
              start: period == .custom ? start : .distantPast,
              end: period == .custom ? end : .distantPast,
              ranking: ranking)
    }

    func items(_ kind: TopThreeKind) -> [TopThreeItem] {
        switch kind {
        case .movies: list?.movies ?? []
        case .shows: list?.shows ?? []
        }
    }

    /// The ones not left out, in order: their places once the unticked ones are gone.
    func included(_ kind: TopThreeKind) -> [TopThreeItem] {
        items(kind).filter { !excluded.contains($0.key) }
    }

    /// The ones that will be drawn: the highest-ranked `count` not left out.
    func chosen(_ kind: TopThreeKind) -> [TopThreeItem] {
        Array(included(kind).prefix(count))
    }

    /// Its place among the included items, or nil if it's left out.
    func place(of item: TopThreeItem, in kind: TopThreeKind) -> Int? {
        included(kind).firstIndex(of: item).map { $0 + 1 }
    }

    /// "three", "five" or "ten", for messages.
    var countWord: String {
        NumberFormatter.localizedString(from: count as NSNumber, number: .spellOut)
    }

    /// Chosen items with no poster anywhere and none picked.
    var missingPosters: [TopThreeItem] {
        TopThreeKind.allCases.flatMap(chosen).filter { !$0.hasPoster && posterFiles[$0.key] == nil }
    }

    /// Why the images can't be drawn yet, if they can't.
    var blocker: String? {
        if folder == nil {
            return "Save the newsletter first. The images go in its folder."
        }
        for kind in TopThreeKind.allCases where phase == .ready && chosen(kind).count < count {
            return "There aren't \(countWord) \(kind.title.lowercased()) left to show."
        }
        if let item = missingPosters.first {
            return "\(item.title) has no poster. Drag an image onto it, or deselect it."
        }
        return nil
    }

    var canDraw: Bool {
        phase == .ready && !isDrawing && blocker == nil
    }

    // MARK: Loading

    /// Asks the script for the top fifteen of each, which asks Tautulli on
    /// Hyperdrive. That's enough for a top ten with five to spare, so changing
    /// how many to show never has to ask again.
    func load() async {
        let query = self.query
        phase = .loading
        drawError = nil
        guard let script = preview.topThreeScriptURL else {
            phase = .failed("Can't find make_top_three.py. It needs to be in the same folder as build_newsletter.py.")
            return
        }
        do {
            let most = Self.counts.max() ?? 10
            let output = try await runReportingProgress(
                [script.path, "--list", "--json", "--count", String(most)] + windowArguments)
            // A newer query took over while this one ran.
            guard !Task.isCancelled else { return }
            guard output.succeeded else {
                phase = .failed(output.failureMessage)
                return
            }
            list = try JSONDecoder().decode(TopThreeList.self, from: Data(output.output.utf8))
            loadedQuery = query
            phase = .ready
        } catch let error as DecodingError {
            phase = .failed("The rankings from make_top_three.py aren't in the expected format. (\(error))")
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Whether a list is showing and a new one is being ranked.
    var isReloading: Bool {
        list != nil && phase == .loading
    }

    /// Why a new list couldn't be ranked, while the old one is still showing.
    var reloadFailure: String? {
        guard list != nil, case .failed(let message) = phase else { return nil }
        return message
    }

    /// Puts the settings back to the ones the showing list was ranked with, after
    /// a reload is cancelled or fails. The window's task then has nothing to load.
    func revertToLoaded() {
        guard let loaded = loadedQuery else { return }
        period = loaded.period
        if loaded.period == .recentDays {
            days = loaded.days
        }
        if loaded.period == .custom {
            start = loaded.start
            end = loaded.end
        }
        ranking = loaded.ranking
        phase = .ready
    }

    /// Shows the loading state right away, before `load()` gets going.
    func prepareToRetry() {
        phase = .loading
    }

    /// Runs the script with --progress, moving `progress` along as it reports.
    /// Cancelling (when a newer query takes over) stops the script.
    private func runReportingProgress(_ arguments: [String]) async throws -> ScriptRunner.Output {
        runID += 1
        let id = runID
        progress = ScriptRunner.Progress(fraction: 0, message: "Starting…")
        defer {
            if runID == id {
                progress = nil
            }
        }
        return try await ScriptRunner.run(arguments + ["--progress"], stopsWhenCancelled: true) { [weak self] update in
            Task { @MainActor in
                guard let self, self.runID == id, update.fraction >= (self.progress?.fraction ?? 0) else { return }
                self.progress = update
            }
        }
    }

    /// What to count, as the script's options.
    private var windowArguments: [String] {
        var arguments: [String]
        switch period {
        case .sinceLastNewsletter:
            arguments = []
        case .recentDays:
            arguments = ["--days", String(max(1, days))]
        case .yearToDate:
            arguments = ["--ytd"]
        case .custom:
            let first = min(start, end), last = max(start, end)
            arguments = ["--since", Self.day(first), "--until", Self.day(last)]
        }
        return arguments + ["--by", ranking.rawValue]
    }

    /// YYYY-MM-DD in this Mac's time zone, which is what the script and Tautulli count days in.
    static let dayFormat = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()

    private static func day(_ date: Date) -> String {
        date.formatted(dayFormat)
    }

    // MARK: Choosing

    func setIncluded(_ include: Bool, for item: TopThreeItem) {
        if include {
            excluded.remove(item.key)
        } else {
            excluded.insert(item.key)
        }
    }

    func setPoster(_ file: URL?, for item: TopThreeItem) {
        posterFiles[item.key] = file
    }

    // MARK: Drawing

    /// Draws both images into the newsletter's folder and returns the lines
    /// that show them, or nil if it couldn't (with `drawError` saying why).
    func draw() async -> String? {
        guard let script = preview.topThreeScriptURL, let folder else { return nil }
        isDrawing = true
        drawError = nil
        defer { isDrawing = false }

        // Leave out what's unticked, wherever it ranks, so the script's picks match these.
        let skips = excluded.sorted().flatMap { ["--skip", $0] }
        let posters = posterFiles.sorted { $0.key < $1.key }.flatMap { ["--poster", "\($0.key)=\($0.value.path)"] }
        do {
            let output = try await runReportingProgress(
                [script.path, "--json", "--out", folder.path, "--count", String(count)]
                    + windowArguments + skips + posters)
            // Cancelled: the script was stopped, which isn't a problem to report.
            guard !Task.isCancelled else { return nil }
            guard output.succeeded else {
                drawError = output.failureMessage
                return nil
            }
            let images = try JSONDecoder().decode(TopThreeImages.self, from: Data(output.output.utf8))
            return images.snippet
        } catch {
            drawError = error.localizedDescription
            return nil
        }
    }
}
