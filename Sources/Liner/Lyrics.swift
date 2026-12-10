// Mini Deck. Copyright (c) 2026 Michael Uretzky. All rights reserved.
// Free for personal use. See LICENSE.

import Foundation

/// One line of time-coded lyrics. `time` is seconds from the start of the song.
struct LyricLine: Equatable, Sendable, Identifiable {
    let id: Int
    let time: Double
    let text: String
    var isBreak: Bool { text.isEmpty }
}

/// The words for one song: time-coded when possible, plain text otherwise.
struct SongLyrics: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case synced, plain, instrumental }
    var kind: Kind
    var lines: [LyricLine]

    /// The line being sung at `time`, or nil before the first line starts.
    func lineIndex(at time: Double) -> Int? {
        guard kind == .synced, let first = lines.first, time >= first.time else { return nil }
        var low = 0, high = lines.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lines[mid].time <= time { low = mid } else { high = mid - 1 }
        }
        return low
    }
}

enum LyricsState: Equatable {
    case idle, loading, found(SongLyrics), missing
}

enum LRC {
    /// Reads "[mm:ss.xx] words" lines. Several stamps on one line repeat it at each time.
    /// Metadata tags such as [ar:...] and word-level stamps such as <00:01.20> are ignored.
    static func parse(_ text: String) -> [LyricLine] {
        var timed: [(Double, String)] = []
        for raw in text.components(separatedBy: .newlines) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var stamps: [Double] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let t = seconds(tag) { stamps.append(t) }
                rest = rest[rest.index(after: close)...]
            }
            guard !stamps.isEmpty else { continue }
            let words = stripWordStamps(String(rest)).trimmingCharacters(in: .whitespaces)
            for t in stamps { timed.append((t, words)) }
        }
        timed.sort { $0.0 < $1.0 }
        // Collapse repeated blank lines so pauses show as one gap.
        var lines: [LyricLine] = []
        for (t, words) in timed {
            if words.isEmpty, lines.last?.isBreak ?? true { continue }
            lines.append(LyricLine(id: lines.count, time: t, text: words))
        }
        while lines.last?.isBreak == true { lines.removeLast() }
        return lines
    }

    static func plain(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            let words = raw.trimmingCharacters(in: .whitespaces)
            if words.isEmpty, lines.last?.isBreak ?? true { continue }
            lines.append(LyricLine(id: lines.count, time: 0, text: words))
        }
        while lines.last?.isBreak == true { lines.removeLast() }
        return lines
    }

    /// "03:12.45", "3:12", "03:12:45" (centiseconds after a colon) to seconds.
    static func seconds(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              let m = Int(parts[0]), m >= 0, parts[0].allSatisfy(\.isNumber) else { return nil }
        guard let s = Double(parts[1]), s >= 0, s < 60, parts[1].allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        var total = Double(m) * 60 + s
        if parts.count == 3 {
            guard let cs = Int(parts[2]), parts[2].allSatisfy(\.isNumber) else { return nil }
            total += Double(cs) / pow(10, Double(parts[2].count))
        }
        return total
    }

    private static func stripWordStamps(_ s: String) -> String {
        s.replacingOccurrences(of: #"<\d+:\d+(?:[.:]\d+)?>"#, with: "", options: .regularExpression)
    }
}

/// Finds lyrics in LRCLIB, a free public lyrics library that needs no account or key.
/// Only the song title, artist, album and length are sent.
actor LyricsService {
    static let shared = LyricsService()

    private var cache: [String: SongLyrics?] = [:]

    struct Entry: Decodable, Sendable {
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    static func key(title: String, artist: String) -> String {
        TitleTidy.key(artist) + "/" + TitleTidy.key(title)
    }

    func lyrics(title: String, artist: String, album: String, length: Double) async -> SongLyrics? {
        let key = Self.key(title: title, artist: artist)
        if let cached = cache[key] { return cached }
        let lead = artist.components(separatedBy: ", ").first ?? artist
        var best: Entry?
        var params: KeyValuePairs<String, String> = ["track_name": title, "artist_name": lead, "album_name": album,
                                                     "duration": String(Int(length.rounded()))]
        if length <= 0 { params = ["track_name": title, "artist_name": lead, "album_name": album] }
        if let exact = await LinerNotesService.fetch(Entry.self, LinerNotesService.link("https://lrclib.net/api/get", params), tries: 2) {
            best = exact
        }
        if Task.isCancelled { return nil }
        if best?.syncedLyrics?.isEmpty ?? true, best?.instrumental != true {
            let search = LinerNotesService.link("https://lrclib.net/api/search",
                                                ["track_name": TitleTidy.base(title), "artist_name": lead])
            if let hits = await LinerNotesService.fetch([Entry].self, search, tries: 2) {
                best = Self.pick(hits, title: title, artist: lead, length: length) ?? best
            }
        }
        if Task.isCancelled { return nil }
        let result = best.flatMap(Self.make)
        cache[key] = .some(result)
        return result
    }

    /// Prefers time-coded lyrics for the same song, closest in length.
    static func pick(_ hits: [Entry], title: String, artist: String, length: Double) -> Entry? {
        let wantedTitle = TitleTidy.key(title), wantedArtist = TitleTidy.key(artist)
        let matching = hits.filter { e in
            TitleTidy.key(e.trackName ?? "") == wantedTitle
                && TitleTidy.key(e.artistName ?? "").contains(wantedArtist)
                && (length <= 0 || abs((e.duration ?? length) - length) <= 8)
        }
        func gap(_ e: Entry) -> Double { length > 0 ? abs((e.duration ?? length) - length) : 0 }
        let synced = matching.filter { !($0.syncedLyrics?.isEmpty ?? true) }.min { gap($0) < gap($1) }
        return synced ?? matching.first { !($0.plainLyrics?.isEmpty ?? true) || $0.instrumental == true }
    }

    static func make(_ e: Entry) -> SongLyrics? {
        if let synced = e.syncedLyrics, !synced.isEmpty {
            let lines = LRC.parse(synced)
            if lines.contains(where: { !$0.isBreak }) { return SongLyrics(kind: .synced, lines: lines) }
        }
        if let plain = e.plainLyrics, !plain.isEmpty {
            let lines = LRC.plain(plain)
            if !lines.isEmpty { return SongLyrics(kind: .plain, lines: lines) }
        }
        if e.instrumental == true { return SongLyrics(kind: .instrumental, lines: []) }
        return nil
    }
}
