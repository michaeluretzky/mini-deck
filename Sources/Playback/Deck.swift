// Mini Deck. Copyright (c) 2026 Michael Uretzky. All rights reserved.
// Free for personal use. See LICENSE.

import AppKit
import ImageIO
import SwiftUI

enum NotesState: Equatable {
    case idle, loading, found(AlbumNotes), empty
}

struct HUDMessage: Equatable {
    let symbol: String
    let text: String
    let stamp = UUID()
}

/// The live model of the player: track, transport, cover, colors and liner notes.
@MainActor @Observable
final class Deck {
    /// The app the card is following.
    private(set) var source: Source = .spotify
    /// Whether that app is running.
    private(set) var appOpen = false
    /// The app is open but the user has not allowed Mini Deck to control it.
    private(set) var controlBlocked = false
    private(set) var track = Snapshot()
    private(set) var facts: LibraryFacts?
    private(set) var cover: NSImage?
    private(set) var swatch = Swatch.fallback
    private(set) var notes: NotesState = .idle
    private(set) var songNote: String?
    private(set) var audience: ArtistAudience?
    private(set) var lyrics: LyricsState = .idle
    private(set) var hud: HUDMessage?
    private(set) var volume: Double = 50
    private(set) var anchorPosition: Double = 0
    private(set) var anchorDate = Date()

    @ObservationIgnored private var seekHold = Date.distantPast
    @ObservationIgnored private var volumeHold = Date.distantPast
    @ObservationIgnored private var lastVolumeSend = Date.distantPast
    @ObservationIgnored private var volumeTask: Task<Void, Never>?
    @ObservationIgnored private var hudTask: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var coverTask: Task<Void, Never>?
    @ObservationIgnored private var albumTask: Task<Void, Never>?
    @ObservationIgnored private var songTask: Task<Void, Never>?
    @ObservationIgnored private var albumKey = ""
    @ObservationIgnored private var songKey = ""
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsKey = ""
    /// Lyrics are looked up only while the lyrics panel is turned on.
    @ObservationIgnored var lyricsWanted = true {
        didSet { if lyricsWanted && !oldValue { lookUpLyrics(track) } }
    }
    @ObservationIgnored private var coverKey = ""
    @ObservationIgnored private var decoding = false
    @ObservationIgnored private var coverURL: URL?
    @ObservationIgnored private var factsKey = ""
    @ObservationIgnored var choice: SourceChoice = .automatic
    @ObservationIgnored var onTick: ((Snapshot) -> Void)?
    @ObservationIgnored var onNewTrack: ((Snapshot) -> Void)?
    /// Display, visibility and power state; slows background work when nobody is watching.
    @ObservationIgnored var energy: Energy?
    @ObservationIgnored private var coverSource: CGImage?
    @ObservationIgnored var pixelScale: CGFloat = 2 {
        didSet { if pixelScale != oldValue { rerenderCover() } }
    }

#if MINIDECK_WINDOW_TESTS
    /// Sample lyrics for layout previews only.
    func previewLyrics(_ value: LyricsState) { lyrics = value }

    /// Sample state for layout previews only.
    func preview(_ snap: Snapshot, cover: NSImage?) {
        track = snap
        appOpen = true
        self.cover = cover
        if let image = cover?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            swatch = Palette.swatch(for: image)
        }
        anchorPosition = snap.position
        anchorDate = Date()
    }
#endif

    var isPlaying: Bool { track.state == .playing }
    var hasTrack: Bool { appOpen && track.state != .stopped && !track.title.isEmpty }

    var creditedArtist: String {
        let aa = track.albumArtist
        return aa.isEmpty || aa.caseInsensitiveCompare("Various Artists") == .orderedSame ? track.artist : aa
    }

    var shareURL: URL? {
        guard track.source == .spotify else { return nil }
        let parts = track.trackID.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify" else { return nil }
        return URL(string: "https://open.spotify.com/\(parts[1])/\(parts[2])")
    }

    func elapsed(at date: Date) -> Double {
        guard track.length > 0 else { return 0 }
        let running = isPlaying ? max(0, date.timeIntervalSince(anchorDate)) : 0
        return min(anchorPosition + running, track.length)
    }

    func applyAudience(_ value: ArtistAudience?, for snapshot: Snapshot) {
        guard snapshot.source == track.source, snapshot.trackID == track.trackID,
              snapshot.artist == track.artist, snapshot.albumArtist == track.albumArtist,
              let value, TitleTidy.key(value.artist) == TitleTidy.key(creditedArtist) else { return }
        audience = value
    }

    // MARK: Reading the music apps

    func start() {
        for app in Source.allCases {
            DistributedNotificationCenter.default().addObserver(forName: app.changed, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        // Notice a music app opening or quitting at once, without fast polling while none is open.
        let bundles = Set(Source.allCases.map(\.bundle))
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let id = app?.bundleIdentifier, bundles.contains(id) else { return }
                MainActor.assumeIsolated { self?.repace() }
            }
        }
        repace()
    }

    @ObservationIgnored private var asking: Set<Source> = []

    /// Shows the macOS permission prompt once per launch for an app the user has not answered for.
    private func askForControl(_ app: Source) {
        guard !asking.contains(app) else { return }
        asking.insert(app)
        Task { [weak self] in
            _ = await Task.detached(priority: .userInitiated) { Players.control(app, ask: true) }.value
            self?.refresh()
        }
    }

    /// The current situation, for choosing how often to check and redraw.
    var energyContext: EnergyPolicy.Context {
        energy?.context(playing: isPlaying, appRunning: appOpen)
            ?? EnergyPolicy.Context(playing: isPlaying, visible: true, awake: true, lowPower: false, appRunning: appOpen)
    }

    /// Seconds between playback checks right now.
    var pollSeconds: Double { EnergyPolicy.pollInterval(energyContext) }

    /// Refreshes now and restarts the check loop at the pace that fits the current situation.
    func repace() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let before = self.pollSeconds
                self.refresh()
                // A play, pause or open/close changes the pace; apply it from the next check.
                let wait = min(before, self.pollSeconds)
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    /// Follows the chosen app, or in Automatic mode whichever app is playing.
    private func pick() -> (Source, Snapshot?) {
        if let only = choice.fixed { return (only, Players.read(only)) }
        var reads: [Source: Snapshot] = [:]
        for app in Source.allCases { if let s = Players.read(app) { reads[app] = s } }
        if let s = reads[source], s.state == .playing { return (source, s) }
        if let other = reads.first(where: { $0.value.state == .playing }) { return (other.key, other.value) }
        if let s = reads[source], s.state != .stopped { return (source, s) }
        if let other = reads.first(where: { $0.value.state != .stopped }) { return (other.key, other.value) }
        if Players.isRunning(source) { return (source, reads[source]) }
        if let any = reads.first { return (any.key, any.value) }
        return (source, nil)
    }

    func refresh() {
        let (app, read) = pick()
        if app != source { source = app }
        let open = Players.isRunning(app)
        if open != appOpen { appOpen = open }
        var blocked = false
        if open && read == nil {
            switch Players.control(app) {
            case .denied: blocked = true
            case .notAsked: askForControl(app)
            default: break
            }
        }
        if blocked != controlBlocked { controlBlocked = blocked }
        guard open, let snap = read else {
            if track.state != .stopped { track = Snapshot(source: app) }
            return
        }
        let newTrack = snap.title != track.title || snap.artist != track.artist || snap.source != track.source
        if snap.artist != track.artist || snap.albumArtist != track.albumArtist || snap.source != track.source {
            audience = nil
        }
        // Position advances every poll. Keep it out of the observed track so the
        // card, stats and window size are not rebuilt once per second.
        if !snap.matchesIgnoringPosition(track) { track = snap }
        let now = Date()
        if now > seekHold {
            // Re-anchor the clock only when the app reports a real jump or a state change;
            // small polling drift would otherwise redraw the progress bar for no visible change.
            if Snapshot.needsReanchor(predicted: elapsed(at: now), reported: snap.position,
                                  playing: isPlaying, newTrack: newTrack) {
                anchorPosition = snap.position
                anchorDate = now
            }
        }
        if now > volumeHold, volume != Double(snap.volume) { volume = Double(snap.volume) }
        updateCover(snap)
        updateFacts(snap)
        lookUp(snap)
        lookUpLyrics(snap)
        onTick?(snap)
        if newTrack && !snap.title.isEmpty { onNewTrack?(snap) }
    }

    private func updateFacts(_ s: Snapshot) {
        guard s.source == .music else {
            if facts != nil { facts = nil }
            factsKey = ""
            return
        }
        let key = s.trackID + "|" + s.title
        guard key != factsKey else { return }
        factsKey = key
        facts = Players.musicFacts()
    }

    private func refreshSoon() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            self?.refresh()
        }
    }

    // MARK: Liner notes

    private func lookUp(_ s: Snapshot) {
        guard !s.title.isEmpty else { return }
        let credit = creditedArtist
        let aKey = credit + "\n" + s.album
        if aKey != albumKey, !s.album.isEmpty {
            albumKey = aKey
            notes = .loading
            albumTask?.cancel()
            let album = s.album
            albumTask = Task { [weak self] in
                let found = await LinerNotesService.shared.album(artist: credit, title: album)
                guard let self, !Task.isCancelled, self.albumKey == aKey else { return }
                self.notes = found.map { .found($0) } ?? .empty
                if self.audience == nil, let url = found?.artist?.spotifyURL {
                    let audience = await AudiencePages.shared.read(artist: credit, url: url)
                    guard !Task.isCancelled, self.albumKey == aKey else { return }
                    self.applyAudience(audience, for: s)
                }
                if self.track.source == .music, self.cover == nil, !self.decoding, let art = found?.artworkURL {
                    self.coverURL = art
                    self.loadCover(art)
                }
            }
        }
        let sKey = s.artist + "\n" + s.title
        if sKey != songKey {
            songKey = sKey
            songNote = nil
            songTask?.cancel()
            let (title, artist) = (s.title, s.artist)
            songTask = Task { [weak self] in
                let note = await LinerNotesService.shared.song(title: title, artist: artist)
                guard let self, !Task.isCancelled, self.songKey == sKey else { return }
                self.songNote = note
            }
        }
    }

    // MARK: Lyrics

    private func lookUpLyrics(_ s: Snapshot) {
        guard lyricsWanted, !s.title.isEmpty else { return }
        let key = LyricsService.key(title: s.title, artist: s.artist)
        guard key != lyricsKey else { return }
        // Spotify can report a zero length for a moment at a track change; wait for the real one.
        guard s.length > 0 else { return }
        lyricsKey = key
        lyrics = .loading
        lyricsTask?.cancel()
        let (title, artist, album, length) = (s.title, s.artist, s.album, s.length)
        lyricsTask = Task { [weak self] in
            let found = await LyricsService.shared.lyrics(title: title, artist: artist, album: album, length: length)
            guard let self, !Task.isCancelled, self.lyricsKey == key else { return }
            self.lyrics = found.map { .found($0) } ?? .missing
        }
    }

    /// Jumps playback to a lyric line.
    func seek(to seconds: Double) {
        guard track.length > 0 else { return }
        seek(fraction: seconds / track.length)
    }

    // MARK: Cover

    private func updateCover(_ s: Snapshot) {
        switch s.source {
        case .spotify:
            let key = "spotify|" + (s.artworkURL?.absoluteString ?? "")
            guard key != coverKey else { return }
            coverKey = key
            coverURL = s.artworkURL
            loadCover(s.artworkURL)
        case .music:
            let key = "music|" + s.albumArtist + "|" + s.artist + "|" + s.album
            guard key != coverKey else { return }
            coverKey = key
            coverURL = nil
            if let data = Players.musicArtwork() {
                showCover(data, tag: key)
            } else if case .found(let n) = notes, albumKey == creditedArtist + "\n" + s.album, let art = n.artworkURL {
                coverURL = art
                loadCover(art)
            } else {
                clearCover()
            }
        }
    }

    private func clearCover() {
        coverTask?.cancel()
        coverSource = nil
        cover = nil
        swatch = .fallback
    }

    private func loadCover(_ url: URL?) {
        coverTask?.cancel()
        guard let url else { clearCover(); return }
        let tag = coverKey
        coverTask = Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            guard let self, !Task.isCancelled, self.coverURL == url else { return }
            self.showCover(data, tag: tag)
        }
    }

    private func showCover(_ data: Data, tag: String) {
        coverTask?.cancel()
        let scale = pixelScale
        decoding = true
        coverTask = Task { [weak self] in
            defer { self?.decoding = false }
            let side = Metrics.coverPixels
            let made = await Task.detached(priority: .userInitiated) { () -> (CGImage, CGImage, Swatch)? in
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
                return (image, CoverArt.pixels(image, side: side, scale: scale), Palette.swatch(for: image))
            }.value
            guard let self, !Task.isCancelled, self.coverKey == tag else { return }
            guard let made else {
                // Some covers come in formats ImageIO can't read; fall back to the store's artwork.
                self.clearCover()
                if case .found(let n) = self.notes, let art = n.artworkURL, self.track.source == .music {
                    self.coverURL = art
                    self.loadCover(art)
                }
                return
            }
            self.coverSource = made.0
            self.cover = NSImage(cgImage: made.1, size: NSSize(width: side, height: side))
            self.swatch = made.2
        }
    }

    private func rerenderCover() {
        guard let coverSource else { return }
        cover = CoverArt.render(coverSource, side: Metrics.coverPixels, scale: pixelScale)
    }

    // MARK: Commands

    private func send(_ command: PlayerCommand) { Players.send(command, to: source) }

    func togglePlay() { send(.playPause); refreshSoon() }
    func skipForward() { send(.next); refreshSoon() }
    func skipBack() { send(.previous); refreshSoon() }

    func toggleShuffle() {
        let on = !track.shuffle
        track.shuffle = on
        send(.shuffle(on))
        flash("shuffle", on ? "Shuffle is on" : "Shuffle is off")
    }

    func toggleRepeat() {
        let on = !track.loop
        track.loop = on
        send(.loop(on))
        flash("repeat", on ? "Repeat is on" : "Repeat is off")
    }

    func seek(fraction: Double) {
        let target = min(max(fraction, 0), 1) * track.length
        anchorPosition = target
        anchorDate = Date()
        seekHold = Date().addingTimeInterval(1.5)
        send(.seek(target))
    }

    func adjustVolume(by delta: Double) {
        guard appOpen else { return }
        volume = min(100, max(0, volume + delta))
        volumeHold = Date().addingTimeInterval(1.5)
        let level = Int(volume.rounded())
        flash(Self.speaker(level), "Volume \(level)%")
        volumeTask?.cancel()
        let wait = max(0, 0.1 - Date().timeIntervalSince(lastVolumeSend))
        volumeTask = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard let self, !Task.isCancelled else { return }
            self.lastVolumeSend = Date()
            self.send(.volume(level))
        }
    }

    func revealApp() { Players.reveal(source) }

    func copyLink() {
        guard let url = shareURL else { return }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(url.absoluteString, forType: .string)
        flash("link", "Track link copied")
    }

    func flash(_ symbol: String, _ text: String) {
        hud = HUDMessage(symbol: symbol, text: text)
        hudTask?.cancel()
        hudTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.3))
            guard let self, !Task.isCancelled else { return }
            self.hud = nil
        }
    }

    private static func speaker(_ level: Int) -> String {
        switch level {
        case 0: "speaker.slash.fill"
        case 1..<34: "speaker.wave.1.fill"
        case 34..<67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }
}
