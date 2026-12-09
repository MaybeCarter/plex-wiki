import SwiftUI
import UniformTypeIdentifiers

/// Draws the newsletter's most-watched images: the top three (or five, or ten)
/// movies and shows over a stretch of time, each poster over its big outlined
/// number. Untick anything to leave it out, and drop an image on a poster to
/// use your own.
struct TopThreeSheet: View {
    @State private var model: TopThreeModel
    /// The item whose poster is being chosen with the open panel.
    @State private var choosingPosterFor: TopThreeItem?
    /// Creating the images, so Stop and Cancel can stop it.
    @State private var drawing: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss
    private let preview: PreviewModel
    private let onInsert: (String) -> Void

    init(preview: PreviewModel, folder: URL?, onInsert: @escaping (String) -> Void) {
        self.preview = preview
        self.onInsert = onInsert
        _model = State(initialValue: TopThreeModel(preview: preview, folder: folder))
    }

    var body: some View {
        VStack(spacing: 0) {
            controls
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .disabled(isBusy)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
                .padding(16)
        }
        .frame(minWidth: 820, idealWidth: 900, minHeight: 600, idealHeight: 720)
        .task(id: model.query) {
            // Back to the settings the list was ranked with, after a cancel.
            guard model.query != model.loadedQuery else { return }
            // Let a stepper or date picker settle before asking Hyperdrive again.
            if model.list != nil {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
            }
            await model.load()
        }
        .alert("Couldn't Rank What Was Watched", isPresented: reloadFailed, presenting: model.reloadFailure) { _ in
            Button("Try Again") {
                model.prepareToRetry()
                Task { await model.load() }
            }
            Button("Cancel", role: .cancel) { model.revertToLoaded() }
        } message: { message in
            Text(message)
        }
        .fileImporter(isPresented: choosingPoster, allowedContentTypes: [.image]) { result in
            if let item = choosingPosterFor, case .success(let url) = result {
                model.setPoster(url, for: item)
            }
            choosingPosterFor = nil
        }
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 12) {
            Picker("Period", selection: $model.period) {
                ForEach(TopThreeModel.Period.allCases) { period in
                    Text(period.title).tag(period)
                }
            }
            .fixedSize()

            switch model.period {
            case .recentDays:
                HStack(spacing: 4) {
                    TextField("Days", value: $model.days, format: .number)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 48)
                    Stepper("Days", value: $model.days, in: 1...3650)
                        .labelsHidden()
                    Text(model.days == 1 ? "day" : "days")
                }
            case .custom:
                DatePicker("From", selection: $model.start, displayedComponents: .date)
                    .fixedSize()
                DatePicker("To", selection: $model.end, displayedComponents: .date)
                    .fixedSize()
            case .sinceLastNewsletter, .yearToDate:
                EmptyView()
            }

            Spacer(minLength: 12)

            Picker("Show", selection: $model.count) {
                ForEach(TopThreeModel.counts, id: \.self) { count in
                    Text("Top \(count)").tag(count)
                }
            }
            .fixedSize()
            .help("Choose how many movies and shows each image ranks")

            Picker("Rank By", selection: $model.ranking) {
                ForEach(TopThreeModel.Ranking.allCases) { ranking in
                    Text(ranking.title).tag(ranking)
                        .help(ranking.help)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }

    // MARK: Lists

    @ViewBuilder
    private var content: some View {
        if model.list == nil, case .failed(let message) = model.phase {
            failure(message)
        } else {
            // Empty until the first ranking arrives, so nothing moves when it does.
            // Progress shows in the footer; a failed reload shows an alert.
            HStack(spacing: 0) {
                column(.movies)
                Divider()
                column(.shows)
            }
            .disabled(isBusy)
        }
    }

    private func failure(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Couldn't Rank What Was Watched", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") { Task { await model.load() } }
        }
    }

    private func column(_ kind: TopThreeKind) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(kind.title)
                .font(.headline)
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 6)
            List(model.items(kind)) { item in
                TopThreeRow(item: item,
                            place: model.place(of: item, in: kind),
                            isShown: model.chosen(kind).contains(item),
                            ranking: model.ranking,
                            posterFile: model.posterFiles[item.key],
                            isIncluded: includeBinding(for: item),
                            setPoster: { model.setPoster($0, for: item) },
                            choosePoster: { choosingPosterFor = item })
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            if isBusy {
                progress
            } else if let summary {
                Text(summary)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !isBusy, let problem = model.drawError ?? (model.phase == .ready ? model.blocker : nil) {
                Text(problem)
                    .foregroundStyle(model.drawError != nil ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            Button("Cancel", role: .cancel) {
                drawing?.cancel()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button("Insert Images") { drawing = Task { await insert() } }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canDraw)
                .help("Save the images in the newsletter's folder and insert them")
        }
    }

    /// The bar, what's happening, and a way to stop a reload or the images
    /// (the first ranking stops with Cancel, since there's nothing to go back to).
    private var progress: some View {
        HStack(spacing: 8) {
            ProgressView(value: model.progress?.fraction ?? 0)
                .frame(width: 160)
                .animation(.default, value: model.progress?.fraction)
            Text(model.progress?.message ?? "Starting…")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if model.isReloading || model.isDrawing {
                Button("Stop", systemImage: "xmark.circle.fill", action: stop)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(model.isDrawing ? "Stop creating the images" : "Stop and go back to the last list")
            }
        }
    }

    private func stop() {
        if model.isDrawing {
            drawing?.cancel()
        } else {
            model.revertToLoaded()
        }
    }

    /// "779 plays from Nov 3 to Dec 4, 2026"
    private var summary: String? {
        guard let list = model.list,
              let since = try? Date(list.since, strategy: TopThreeModel.dayFormat),
              let until = try? Date(list.until, strategy: TopThreeModel.dayFormat)
        else { return nil }
        let plays = "\(list.plays.formatted()) \(list.plays == 1 ? "play" : "plays")"
        return "\(plays), \((since..<max(since, until)).formatted(.interval.month(.abbreviated).day().year()))"
    }

    private func insert() async {
        guard let snippet = await model.draw(), !Task.isCancelled else { return }
        onInsert(snippet)
        preview.showStatus("Inserted the top \(model.countWord)")
        dismiss()
    }

    /// Ranking or creating the images: work the window waits for, with its controls disabled.
    private var isBusy: Bool {
        model.phase == .loading || model.isDrawing
    }

    private var reloadFailed: Binding<Bool> {
        Binding { model.reloadFailure != nil } set: { _ in }
    }

    private var choosingPoster: Binding<Bool> {
        Binding { choosingPosterFor != nil } set: { if !$0 { choosingPosterFor = nil } }
    }

    private func includeBinding(for item: TopThreeItem) -> Binding<Bool> {
        Binding { !model.excluded.contains(item.key) } set: { model.setIncluded($0, for: item) }
    }
}

/// One movie or show: its checkbox, place, poster, and counts.
private struct TopThreeRow: View {
    let item: TopThreeItem
    /// Its place among the ticked items, or nil if it's unticked.
    let place: Int?
    /// Whether its place is one that'll be drawn.
    let isShown: Bool
    let ranking: TopThreeModel.Ranking
    let posterFile: URL?
    @Binding var isIncluded: Bool
    let setPoster: (URL?) -> Void
    let choosePoster: () -> Void
    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: 12) {
            Toggle("Include \(item.title)", isOn: $isIncluded)
                .labelsHidden()
                .toggleStyle(.checkbox)

            Text(place.map(String.init) ?? "")
                .font(.title2.weight(isShown ? .heavy : .regular))
                .monospacedDigit()
                .foregroundStyle(isShown ? .primary : .tertiary)
                .frame(width: 30, alignment: .trailing)

            PosterThumbnail(file: posterFile ?? item.thumbnail.map { URL(filePath: $0) })
                .overlay {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(Color.accentColor, lineWidth: isTargeted ? 2 : 0)
                }
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first, NSImage(contentsOf: url) != nil else { return false }
                    setPoster(url)
                    return true
                } isTargeted: { isTargeted = $0 }
                .help("Drag an image here to use it as the poster")

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(2)
                counts
                    .font(.caption)
                if let note = posterNote {
                    Text(note.text)
                        .font(.caption)
                        .foregroundStyle(note.isProblem ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .opacity(isIncluded ? 1 : 0.45)
        .contextMenu {
            Button("Choose Poster…", action: choosePoster)
            if posterFile != nil {
                Button(item.hasPoster ? "Revert to Original Poster" : "Remove Custom Poster") { setPoster(nil) }
            }
        }
    }

    private var title: String {
        guard let year = item.year, !item.title.contains(String(year)) else { return item.title }
        return "\(item.title) (\(year))"
    }

    /// The counts, with the one it's ranked by in full color.
    private var counts: Text {
        let viewers = Text("\(item.viewers) \(item.viewers == 1 ? "viewer" : "viewers")")
        let plays = Text("\(item.plays) \(item.plays == 1 ? "play" : "plays")")
        let hours = Text("\(item.hours.formatted(.number.precision(.fractionLength(0...1)))) h")
        func emphasize(_ text: Text, _ ranked: TopThreeModel.Ranking) -> Text {
            ranking == ranked ? text.foregroundStyle(.primary) : text.foregroundStyle(.secondary)
        }
        let separator = Text(", ").foregroundStyle(.secondary)
        // People who started it but didn't finish don't count as viewers.
        let unfinished = item.started - item.viewers
        let partway = unfinished > 0 ? Text(" (+\(unfinished) partway)").foregroundStyle(.secondary) : Text("")
        return Text("\(emphasize(viewers, .viewers))\(partway)\(separator)\(emphasize(plays, .plays))\(separator)\(emphasize(hours, .time))")
    }

    private var posterNote: (text: String, isProblem: Bool)? {
        if posterFile != nil {
            return ("Custom poster", false)
        }
        if item.poster == nil {
            return item.posterURL != nil ? ("TMDB poster (none in Kometa)", false) : ("No poster", isShown)
        }
        return nil
    }
}

private struct PosterThumbnail: View {
    let file: URL?

    var body: some View {
        Group {
            if let file, let image = NSImage(contentsOf: file) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: 40, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
