import Foundation

/// One movie or show in the Most Watched window, as `make_top_three.py --list --json` prints it.
struct TopThreeItem: Identifiable, Hashable, Sendable, Decodable {
    /// Plex's rating key, which --skip and --poster go by.
    let key: String
    let title: String
    let year: Int?
    /// How many different people watched it: got to the end of the movie, or of
    /// an episode, as Tautulli counts watched.
    let viewers: Int
    /// How many different people started it, finished or not.
    let started: Int
    let plays: Int
    let hours: Double
    /// Its poster in Kometa's assets on Hyperdrive, if it has one.
    let poster: String?
    /// TMDB's poster, used when Kometa has none.
    let posterURL: String?
    /// A small local copy of whichever poster it'll use.
    let thumbnail: String?

    var id: String { key }

    var hasPoster: Bool { poster != nil || posterURL != nil }

    private enum CodingKeys: String, CodingKey {
        case key, title, year, viewers, started, plays, hours, poster, posterURL = "poster_url", thumbnail
    }
}

/// Everything `--list --json` prints.
struct TopThreeList: Sendable, Decodable {
    /// The first and last days counted, as YYYY-MM-DD.
    let since: String
    let until: String
    let plays: Int
    let movies: [TopThreeItem]
    let shows: [TopThreeItem]
}

/// What generating prints with `--json`: the images it drew, for inserting.
struct TopThreeImages: Sendable, Decodable {
    struct Image: Sendable, Decodable {
        let kind: String
        let file: String
        let alt: String
        let caption: String
    }

    let folder: String
    let images: [Image]

    /// The lines that put the images in the newsletter, each followed by its caption.
    var snippet: String {
        images.map { image in
            // A | would end the alt text early.
            let alt = image.alt.replacing("|", with: "&#124;")
            return "[img] \(image.file) | | \(alt)\n\n\(image.caption)"
        }
        .joined(separator: "\n\n")
    }
}

enum TopThreeKind: String, CaseIterable, Identifiable, Sendable {
    case movies, shows

    var id: String { rawValue }

    var title: String {
        switch self {
        case .movies: "Movies"
        case .shows: "TV Shows"
        }
    }
}
