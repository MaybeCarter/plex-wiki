import Foundation
import Testing
@testable import NewsletterPreview

struct TopThreeTests {
    @Test func decodesTheRankings() throws {
        let json = """
            {"since": "2026-11-03", "until": "2026-12-04", "plays": 779,
             "movies": [{"key": "367656", "keys": ["367656"], "title": "Primetime", "year": 2026, "viewers": 9, "started": 11,
                         "plays": 12, "hours": 18.4, "guids": ["tmdb://1"], "poster": "/assets/Primetime/poster.png",
                         "poster_mtime": 1764000000.0, "poster_url": null, "thumbnail": "/cache/a.jpg"},
                        {"key": "5", "keys": ["4", "5"], "title": "Gone", "year": null, "viewers": 2, "started": 2, "plays": 2,
                         "hours": 3, "guids": [], "poster": null, "poster_mtime": null,
                         "poster_url": "https://image.tmdb.org/t/p/w780/x.jpg", "thumbnail": null}],
             "shows": []}
            """
        let list = try JSONDecoder().decode(TopThreeList.self, from: Data(json.utf8))
        #expect(list.plays == 779)
        #expect(list.movies.map(\.title) == ["Primetime", "Gone"])
        #expect(list.movies[0].hasPoster && list.movies[0].posterURL == nil)
        #expect(list.movies[1].hasPoster && list.movies[1].poster == nil && list.movies[1].year == nil)
        #expect(list.movies[1].hours == 3)
        #expect(list.movies[0].started == 11)
    }

    @Test func readsProgressLines() {
        let progress = ScriptRunner.Progress(line: "progress 0.420 Reading the play history (1,000 of 12,866 plays)…")
        #expect(progress == ScriptRunner.Progress(fraction: 0.42, message: "Reading the play history (1,000 of 12,866 plays)…"))
        #expect(ScriptRunner.Progress(line: "progress 1.5 Done")?.fraction == 1)
        #expect(ScriptRunner.Progress(line: "Traceback (most recent call last):") == nil)
        #expect(ScriptRunner.Progress(line: "progress is slow") == nil)
    }

    /// Days are the Mac's local days, not UTC's: in the evening in the US, UTC is already tomorrow.
    @MainActor @Test func readsAndWritesLocalDays() throws {
        let date = try Date("2026-11-03", strategy: TopThreeModel.dayFormat)
        #expect(Calendar.current.component(.day, from: date) == 3)
        let lateEvening = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 23, minute: 30))!
        #expect(lateEvening.formatted(TopThreeModel.dayFormat) == "2026-12-04")
    }

    @Test func insertsEachImageWithItsCaption() throws {
        let json = """
            {"folder": "/n/20261204", "images": [
              {"kind": "movies", "file": "top_three_movies_december_2026.png", "alt": "The most-watched movies: 1. A|B",
               "caption": "Movies: *A|B*, *C*, and *D*", "titles": ["A|B", "C", "D"]},
              {"kind": "shows", "file": "top_three_shows_december_2026.png", "alt": "The most-watched shows: 1. E",
               "caption": "TV Shows: *E*, *F*, and *G*", "titles": ["E", "F", "G"]}]}
            """
        let images = try JSONDecoder().decode(TopThreeImages.self, from: Data(json.utf8))
        #expect(images.snippet == """
            [img] top_three_movies_december_2026.png | | The most-watched movies: 1. A&#124;B

            Movies: *A|B*, *C*, and *D*

            [img] top_three_shows_december_2026.png | | The most-watched shows: 1. E

            TV Shows: *E*, *F*, and *G*
            """)
    }
}
