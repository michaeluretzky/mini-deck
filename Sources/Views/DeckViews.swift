// Mini Deck. Copyright (c) 2026 Michael Uretzky. All rights reserved.
// Free for personal use. See LICENSE.

import AppKit
import SwiftUI

struct DeckRoot: View {
    let hub: Hub

    var body: some View {
        DeckCard(hub: hub, deck: hub.deck, pointer: hub.pointer, spectrum: hub.spectrum, stage: hub.stage, prefs: hub.prefs)
            .id(hub.prefs.compactView)
            .fixedSize(horizontal: true, vertical: true)
            .background(GeometryReader { g in
                Color.clear.onChange(of: g.size, initial: true) { _, size in
                    hub.stage.scheduleFit(height: size.height, width: size.width, growDown: hub.pointer.drawerOpen)
                }
            })
            // Visual only: the window is already full size, so this never delays or resizes it.
            .modifier(GrowIn(grown: hub.stage.grown))
            // Compact and full size morph into each other, pinned to the card's resting corner.
            .scaleEffect(hub.stage.morphScale, anchor: hub.stage.morphAnchor)
            .blur(radius: 8 * hub.stage.morphBlur)
            .opacity(Double(1 - 0.45 * hub.stage.morphBlur))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .coordinateSpace(.named(Space.deck))
    }
}

/// Grows from smaller to full size and fades in while `grown` turns true.
/// The change starts on the next frame, so the player responds at once.
struct GrowIn: ViewModifier {
    let grown: Bool
    var from: CGFloat = 0.82
    var anchor: UnitPoint = .center

    func body(content: Content) -> some View {
        content
            .scaleEffect(grown ? 1 : from, anchor: anchor)
            .opacity(grown ? 1 : 0)
    }
}

struct DeckCard: View {
    let hub: Hub
    let deck: Deck
    let pointer: Pointer
    let spectrum: Spectrum
    let stage: Stage
    let prefs: Prefs

    var body: some View {
        let sw = deck.swatch
        let hot = pointer.over(Zone.card)
        VStack(alignment: .leading, spacing: prefs.compactView ? 8 : 12) {
            // The cover spans the full player height; the playback bar sits at the bottom,
            // centered under the playback buttons.
            let compact = prefs.compactView
            let rowGap: CGFloat = compact ? 5 : 8
            let coverSide = hub.cardSizing.coverSide(compact: compact, spacing: rowGap)
            HStack(alignment: .top, spacing: compact ? 10 : 14) {
                CoverTile(deck: deck, pointer: pointer, side: coverSide, compact: compact)
                VStack(alignment: .leading, spacing: rowGap) {
                    Group {
                        if deck.hasTrack {
                            NowPlayingColumn(deck: deck, pointer: pointer, spectrum: spectrum, prefs: prefs,
                                             compact: prefs.compactView, lyricsOpen: prefs.lyricsOpen,
                                             toggleLyrics: !prefs.compactView && prefs.showLyrics
                                                 ? { hub.setLyricsOpen(!prefs.lyricsOpen) } : nil,
                                             sizing: hub.cardSizing)
                        } else {
                            IdleColumn(deck: deck)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in
                        Color.clear.onChange(of: g.size.height, initial: true) { _, height in
                            if abs(hub.cardSizing.textHeight - height) > 0.5 { hub.cardSizing.textHeight = height }
                        }
                    })
                    Spacer(minLength: 0)
                    if deck.hasTrack {
                        // Spans the whole column beside the cover, never under the cover itself.
                        Scrubber(deck: deck, pointer: pointer, scale: compact ? 0.8 : 1)
                            .background(GeometryReader { g in
                                Color.clear.onChange(of: g.size.height, initial: true) { _, height in
                                    if abs(hub.cardSizing.scrubHeight - height) > 0.5 { hub.cardSizing.scrubHeight = height }
                                }
                            })
                    }
                }
                .frame(maxWidth: .infinity, minHeight: coverSide, alignment: .topLeading)
            }
            .background(GeometryReader { g in
                Color.clear.onChange(of: g.size.height, initial: true) { _, height in hub.cardSizing.playerHeight = height }
            })
            if !prefs.compactView && prefs.showLyrics && prefs.lyricsOpen && deck.hasTrack {
                LyricsPanel(deck: deck, pointer: pointer)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .background(GeometryReader { g in
                        Color.clear.onChange(of: g.size.height, initial: true) { _, height in
                            if abs(hub.cardSizing.lyricsHeight - height) > 0.5 { hub.cardSizing.lyricsHeight = height }
                        }
                    })
                    .onDisappear { hub.cardSizing.lyricsHeight = 0 }
            }
            if pointer.drawerOpen && deck.hasTrack {
                Capsule()
                    .fill(LinearGradient(colors: [sw.lead.opacity(0.45), sw.echo.opacity(0.1)], startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1)
                BoundedDrawer(limit: max(60, stage.maxPanelHeight - hub.cardSizing.playerHeight - 2 * Metrics.halo
                                         - (hub.cardSizing.lyricsHeight > 0 ? hub.cardSizing.lyricsHeight + 12 : 0)
                                         - (prefs.compactView ? 37 : 49)), sizing: hub.cardSizing) {
                    if prefs.compactView {
                        CompactInfoDrawer(deck: deck, account: hub.account)
                    } else {
                        InfoDrawer(hub: hub, deck: deck)
                    }
                }
                .zone(Zone.drawer, pointer)
                .transition(.identity)
                .onDisappear { pointer.remove(Zone.drawer) }
            }
        }
        .padding(prefs.compactView ? 10 : Metrics.inset)
        .frame(width: prefs.compactView ? Metrics.compactCard : Metrics.card, alignment: .topLeading)
        .background { Backdrop(swatch: sw) }
        .overlay(alignment: .topTrailing) { HUDBadge(message: deck.hud, swatch: sw) }
        .clipShape(.rect(cornerRadius: Metrics.corner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous)
                .strokeBorder(LinearGradient(colors: [sw.lead.opacity(hot ? 0.75 : 0.5), sw.echo.opacity(hot ? 0.45 : 0.2)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .environment(\.colorScheme, .dark)
        .contentShape(.rect)
        .zone(Zone.card, pointer)
        .onTapGesture(count: 2) { hub.setCompact(!prefs.compactView) }
        .accessibilityAction(named: Text(prefs.compactView ? "Expand player" : "Compact player")) {
            hub.setCompact(!prefs.compactView)
        }
        .gesture(DragGesture(minimumDistance: 3)
            .onChanged { _ in pointer.frozen = true; stage.dragMoved() }
            .onEnded { _ in stage.dragEnded(); pointer.frozen = false })
        .contextMenu { CardMenu(hub: hub, deck: deck, stage: stage, prefs: prefs) }
        .padding(Metrics.halo)
        .background { Halo(swatch: sw, spectrum: spectrum, playing: deck.isPlaying) }
        // Size changes are never animated: the window resizes in the same pass, so an
        // animated card height would briefly clip or leave a gap. Only content fades.
        .animation(.easeInOut(duration: 0.7), value: sw)
        .animation(.easeOut(duration: 0.15), value: deck.hud)
        .animation(nil, value: pointer.drawerOpen)
    }
}

struct CoverTile: View {
    let deck: Deck
    let pointer: Pointer
    var side: CGFloat = Metrics.cover
    var compact = false

    var body: some View {
        let hot = deck.hasTrack && pointer.over(Zone.cover)
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.08))
            if deck.hasTrack, let image = deck.cover {
                // The full-size cover also supplies enough pixels for compact mode.
                Image(nsImage: image)
                    .resizable().interpolation(.high).scaledToFill()
                    .frame(width: side, height: side)
                    .id(deck.track.album)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: deck.track.album)
            } else {
                Image(systemName: "opticaldisc")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if deck.hasTrack && deck.source != .spotify {
                Image(systemName: "text.below.photo.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color.white, Color.black.opacity(0.55))
                    .font(.system(size: 13))
                    .padding(5)
                    .background(Circle().fill(Color.black.opacity(0.45)))
                    .padding(5)
                    .opacity(hot ? 1 : 0)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: deck.source == .spotify ? 0 : 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.white.opacity(hot ? 0.4 : 0.06), lineWidth: hot ? 1.5 : 1)
        }
        .shadow(color: deck.swatch.ground.opacity(0.9), radius: 6, y: 3)
        .zone(Zone.cover, pointer)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(deck.hasTrack ? "Album cover, \(deck.track.album)" : "No song playing")
        .accessibilityHint(compact ? "Double-click for the full player" : "Double-click for the compact player")
        .help(compact
              ? "Hover for brief song and artist details. Double-click to restore the normal player."
              : "Hover for song, artist and listening details. Double-click for the compact player.")
        .animation(.easeOut(duration: 0.15), value: hot)
    }
}

struct NowPlayingColumn: View {
    let deck: Deck
    let pointer: Pointer
    let spectrum: Spectrum
    let prefs: Prefs
    var compact = false
    var lyricsOpen = false
    var toggleLyrics: (() -> Void)? = nil
    let sizing: CardSizing
    private var moving: Bool { deck.isPlaying && EnergyPolicy.animates(deck.energyContext) }
    private var scale: CGFloat { compact ? 2.0 / 3.0 : 1 }
    /// The full view puts the service logo and the lyrics button in their own column.
    private var sideColumn: Bool { toggleLyrics != nil }

    /// Width of a row icon plus its gap, so other rows can line up with the text.
    static func textInset(compact: Bool) -> CGFloat {
        let scale: CGFloat = compact ? 2.0 / 3.0 : 1
        return 16 * scale + 8 * scale
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10 * scale) {
            HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 6 * scale) {
                HStack(alignment: .top, spacing: 8 * scale) {
                    HStack(alignment: .firstTextBaseline, spacing: 8 * scale) {
                    Image(systemName: "music.note")
                        .font(.system(size: (compact ? 12 : 15), weight: .semibold))
                        .foregroundStyle(deck.swatch.lead)
                        .frame(width: 16 * scale)
                        .accessibilityHidden(true)
                    SnugText(text: deck.track.title, size: compact ? 14 : 17, weight: .bold, lines: 2,
                             key: compact ? "title-compact" : "title", sizing: sizing, moving: moving)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(deck.track.title)
                    if prefs.soundBars {
                        SoundBars(spectrum: spectrum, playing: deck.isPlaying && EnergyPolicy.animates(deck.energyContext),
                                  tint: deck.swatch.lead)
                            .scaleEffect(scale, anchor: .trailing)
                            .frame(width: 21 * scale)
                            .accessibilityHidden(true)
                    }
                    }
                    if !sideColumn { ServiceBadge(deck: deck, size: max(16, 22 * scale)) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8 * scale) {
                    Image(systemName: "person.fill").foregroundStyle(deck.swatch.echo)
                        .frame(width: 16 * scale).accessibilityHidden(true)
                    SnugText(text: deck.track.artist, size: compact ? 12 : 14.5, weight: .semibold,
                             key: compact ? "artist-compact" : "artist", sizing: sizing, moving: moving)
                        .foregroundStyle(Color.white.opacity(0.86))
                        .help(deck.track.artist)
                }
                .font(.system(size: compact ? 12 : 14.5, weight: .semibold))
                HStack(alignment: .firstTextBaseline, spacing: 8 * scale) {
                    Image(systemName: "opticaldisc").foregroundStyle(deck.swatch.echo)
                        .frame(width: 16 * scale).accessibilityHidden(true)
                    SnugText(text: deck.track.album, size: compact ? 11.5 : 13.5, weight: .medium,
                             key: compact ? "album-compact" : "album", sizing: sizing, moving: moving)
                        .foregroundStyle(Color.white.opacity(0.72))
                        .help(deck.track.album)
                }
                .font(.system(size: compact ? 11.5 : 13.5, weight: .medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let toggleLyrics {
                VStack(spacing: 8) {
                    ServiceBadge(deck: deck, size: 22)
                    LyricsButton(open: lyricsOpen, tint: deck.swatch.lead, action: toggleLyrics)
                }
            }
            }
            .padding(.bottom, 6 * scale)
            .id(deck.track.title + "\n" + deck.track.artist)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.25), value: deck.track.title + "\n" + deck.track.artist)

            // Compact controls stay larger than the rest of the compact type for easy clicking.
            Transport(deck: deck, pointer: pointer, scale: compact ? 0.8 : 1)
                .frame(maxWidth: .infinity)
                .zone(Zone.transport, pointer)

        }
    }
}

/// Fits a name across its row so the card keeps the same height.
/// Order: one line, two lines (titles only), the same with slightly narrower letters,
/// and last a slow sideways scroll so no part of the name is lost.
struct SnugText: View {
    let text: String
    let size: CGFloat
    let weight: NSFont.Weight
    var lines = 1
    let key: String
    let sizing: CardSizing
    var moving = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stillRender) private var still

    enum Fit: Equatable { case one(Font.Width), two(Font.Width), slide }

    static func fit(natural: (Font.Width) -> CGFloat, room: CGFloat, lines: Int) -> Fit {
        guard room > 0 else { return .one(.standard) }
        for width in [Font.Width.standard, .condensed] {
            if natural(width) <= room { return .one(width) }
            if lines > 1, natural(width) <= room * 1.75 { return .two(width) }
        }
        return .slide
    }

    private var fontWeight: Font.Weight {
        switch weight {
        case .bold: .bold
        case .semibold: .semibold
        case .medium: .medium
        default: .regular
        }
    }

    private func natural(_ width: Font.Width) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: weight, width: width == .condensed ? .condensed : .standard)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width) + 1
    }

    private func label(_ width: Font.Width) -> Text {
        Text(text).font(.system(size: size, weight: fontWeight).width(width))
    }

    var body: some View {
        let room = sizing.rooms[key] ?? 0
        let fit = Self.fit(natural: natural, room: room, lines: lines)
        ZStack(alignment: .topLeading) {
            switch fit {
            case .one(let width):
                label(width).lineLimit(1).transition(.opacity)
            case .two(let width):
                label(width).lineLimit(2).fixedSize(horizontal: false, vertical: true).transition(.opacity)
            case .slide:
                slide(room: room).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Stay hidden until the row is measured, so the first frame never shows the wrong fit.
        .opacity(room > 0 || still ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: fit)
        .background(GeometryReader { g in
            Color.clear.onChange(of: g.size.width, initial: true) { _, width in
                let width = (width * 2).rounded() / 2
                if abs((sizing.rooms[key] ?? 0) - width) >= 1 { sizing.rooms[key] = width }
            }
        })
        .onChange(of: text, initial: true) { sizing.slideStarts[key] = .now }
        .onChange(of: moving) { _, now in if now { sizing.slideStarts[key] = .now } }
        .help(text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    /// Scrolls to the end of the name, waits, and scrolls back. When paused it eases back
    /// to the front and holds there; the same view stays on screen, so nothing jumps.
    @ViewBuilder
    private func slide(room: CGFloat) -> some View {
        let travel = max(0, natural(.condensed) - room)
        if reduceMotion || still || travel < 1 {
            label(.condensed).lineLimit(1).truncationMode(.tail)
        } else {
            let start = sizing.slideStarts[key] ?? .now
            // A hidden one-line copy sets the row height and takes whatever width the row is given.
            // The moving copy rides on top in an overlay, so it can never widen the row or the card.
            label(.condensed)
                .lineLimit(1)
                .hidden()
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !moving)) { context in
                        let shift = moving ? Self.offset(at: context.date.timeIntervalSince(start), travel: travel) : 0
                        label(.condensed)
                            .lineLimit(1)
                            .fixedSize()
                            .offset(x: -shift)
                            .animation(.easeOut(duration: 0.4), value: moving)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .mask(Self.edgeFade(leading: shift > 0.5, trailing: shift < travel - 0.5))
                    }
                }
                .clipped()
        }
    }

    /// Soft edges show the name continues past the side instead of a hard cut.
    static func edgeFade(leading: Bool, trailing: Bool) -> some View {
        LinearGradient(stops: [
            .init(color: leading ? .clear : .black, location: 0),
            .init(color: .black, location: 0.06),
            .init(color: .black, location: 0.94),
            .init(color: trailing ? .clear : .black, location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    }

    /// Wait 2.5 s, move at 26 pt/s with eased ends, wait 2.5 s, move back.
    static func offset(at time: Double, travel: CGFloat) -> CGFloat {
        let pause = 2.5, move = max(0.6, Double(travel) / 26)
        let t = max(0, time).truncatingRemainder(dividingBy: 2 * (pause + move))
        func ease(_ x: Double) -> CGFloat { CGFloat(x * x * (3 - 2 * x)) }
        if t < pause { return 0 }
        if t < pause + move { return ease((t - pause) / move) * travel }
        if t < 2 * pause + move { return travel }
        return travel * (1 - ease((t - 2 * pause - move) / move))
    }
}

/// Opens and closes the lyrics drop-down. Sits under the service logo.
struct LyricsButton: View {
    let open: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: open ? "quote.bubble.fill" : "quote.bubble")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(open ? tint : Color.white.opacity(0.75))
                .frame(width: 24, height: 22)
                .background(Circle().fill(Color.white.opacity(open ? 0.14 : 0.06)))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(open ? "Hide lyrics" : "Show lyrics")
        .accessibilityLabel(open ? "Hide lyrics" : "Show lyrics")
    }
}

/// Compact, clickable service identity; no footer row or visible action caption.
struct ServiceBadge: View {
    let deck: Deck
    var size: CGFloat = 22
    private static let musicIcon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Source.music.bundle)
        .map { NSWorkspace.shared.icon(forFile: $0.path) }

    var body: some View {
        Button {
            let parts = deck.track.trackID.split(separator: ":")
            if deck.source == .spotify, parts.count == 3, parts[0] == "spotify", parts[1] == "track",
               parts[2].count == 22, parts[2].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
               let url = URL(string: "https://open.spotify.com/track/\(parts[2])") {
                NSWorkspace.shared.open(url)
            } else {
                deck.revealApp()
            }
        } label: {
            Group {
                if let image = deck.source == .spotify ? NSImage(named: "SpotifyIcon") : Self.musicIcon {
                    Image(nsImage: image).resizable().scaledToFit()
                } else {
                    Image(systemName: "music.note").resizable().scaledToFit()
                }
            }
            .frame(width: size, height: size)
            .padding(.horizontal, 3)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(deck.source.name)
        .accessibilityLabel("Show \(deck.source.name)")
    }
}

struct IdleColumn: View {
    let deck: Deck

    var body: some View {
        let name = deck.source.appName
        VStack(alignment: .leading, spacing: 7) {
            Text(deck.controlBlocked ? "Allow Mini Deck to control \(name)"
                 : deck.appOpen ? "Nothing is playing" : "No music app is open")
                .font(.system(size: 15, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(deck.controlBlocked ? "Turn on \(name) under Mini Deck in Privacy & Security > Automation."
                 : deck.appOpen ? "Start a song in \(name) and it will appear here."
                 : "Open Spotify or Apple Music to control it from here.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if deck.controlBlocked {
                Button("Open Settings") { Players.openAutomationSettings() }
                    .controlSize(.small)
            } else if deck.appOpen {
                Button("Bring \(name) Forward") { deck.revealApp() }
                    .controlSize(.small)
            } else {
                HStack(spacing: 6) {
                    ForEach(Source.allCases.filter { Players.isInstalled($0) }) { app in
                        Button(app.appName) { Players.reveal(app) }
                            .controlSize(.small)
                    }
                }
            }
        }
        .padding(.top, 6)
    }
}

// MARK: - Transport

struct Squish: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct Pad: View {
    let symbol: String
    var size: CGFloat = 14
    var lit: Bool?
    let tip: String
    let tint: Color
    /// Resting glyph color: a pale shade of the cover's accent.
    var rest: Color = .primary
    let pointer: Pointer
    let act: () -> Void
    var scale: CGFloat = 1
    /// What VoiceOver reads. Toggles also report On or Off.
    var name: String?

    var body: some View {
        let id = "pad." + symbol
        let hot = pointer.over(id)
        Button(action: act) {
            Image(systemName: symbol)
                .font(.system(size: size * scale, weight: .semibold))
                .foregroundStyle(lit == true || hot ? tint : rest)
                .opacity(lit == false ? (hot ? 0.75 : 0.4) : (hot ? 1 : 0.8))
                .frame(width: 30 * scale, height: 28 * scale)
                .contentShape(.rect)
        }
        .buttonStyle(Squish())
        .zone(id, pointer)
        .scaleEffect(hot ? 1.1 : 1)
        .animation(.easeOut(duration: 0.12), value: hot)
        .help(tip)
        .accessibilityLabel(name ?? tip)
        .accessibilityValue(lit.map { $0 ? "On" : "Off" } ?? "")
    }
}

struct PlayDisc: View {
    let playing: Bool
    let swatch: Swatch
    let pointer: Pointer
    let act: () -> Void
    var scale: CGFloat = 1

    var body: some View {
        let hot = pointer.over("pad.play")
        Button(action: act) {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: 14 * scale, weight: .heavy))
                .foregroundStyle(swatch.glyph)
                .offset(x: playing ? 0 : 1)
                .frame(width: 36 * scale, height: 36 * scale)
                .background(Circle().fill(LinearGradient(colors: [swatch.lead, swatch.echo],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(Circle().strokeBorder(Color.white.opacity(hot ? 0.35 : 0.18), lineWidth: 1))
                .shadow(color: swatch.lead.opacity(hot ? 0.55 : 0.35), radius: hot ? 7 : 5)
                .contentShape(Circle())
        }
        .buttonStyle(Squish())
        .zone("pad.play", pointer)
        .scaleEffect(hot ? 1.07 : 1)
        .animation(.easeOut(duration: 0.12), value: hot)
        .help(playing ? "Pause" : "Play")
        .accessibilityLabel(playing ? "Pause" : "Play")
    }
}

struct Transport: View {
    let deck: Deck
    let pointer: Pointer
    var scale: CGFloat = 1

    var body: some View {
        let tint = deck.swatch.lead
        let rest = deck.swatch.soft
        HStack(spacing: 8 * scale) {
            Pad(symbol: "shuffle", size: 12, lit: deck.track.shuffle,
                tip: deck.track.shuffle ? "Turn shuffle off" : "Turn shuffle on", tint: tint, rest: rest, pointer: pointer,
                act: deck.toggleShuffle, scale: scale, name: "Shuffle")
            Pad(symbol: "backward.end.fill", tip: "Previous track", tint: tint, rest: rest, pointer: pointer, act: deck.skipBack, scale: scale)
            PlayDisc(playing: deck.isPlaying, swatch: deck.swatch, pointer: pointer, act: deck.togglePlay, scale: scale)
            Pad(symbol: "forward.end.fill", tip: "Next track", tint: tint, rest: rest, pointer: pointer, act: deck.skipForward, scale: scale)
            Pad(symbol: "repeat", size: 12, lit: deck.track.loop,
                tip: deck.track.loop ? "Turn repeat off" : "Turn repeat on", tint: tint, rest: rest, pointer: pointer,
                act: deck.toggleRepeat, scale: scale, name: "Repeat")
        }
    }
}

enum Clock {
    static func short(_ t: Double) -> String {
        let s = max(0, Int(t))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? "\(h):\(two(m)):\(two(sec))" : "\(m):\(two(sec))"
    }

    private static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    private static let minutes: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.allowedUnits = [.minute]
        f.unitsStyle = .short
        return f
    }()
    private static let hours: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.allowedUnits = [.hour, .minute]
        f.unitsStyle = .short
        return f
    }()

    static func runtime(_ seconds: Int) -> String {
        (seconds >= 3600 ? hours : minutes).string(from: TimeInterval(max(60, seconds))) ?? ""
    }
}

struct Scrubber: View {
    let deck: Deck
    let pointer: Pointer
    var scale: CGFloat = 1
    private var dragFraction: Double? { pointer.scrub }

    var body: some View {
        TimelineView(.periodic(from: .now, by: EnergyPolicy.progressStep(deck.energyContext))) { context in
            let length = deck.track.length
            let played = deck.elapsed(at: context.date)
            let fraction = dragFraction ?? (length > 0 ? played / length : 0)
            let shown = dragFraction.map { $0 * length } ?? played
            HStack(spacing: 6) {
                    Text(Clock.short(shown))
                        .foregroundStyle(dragFraction == nil ? deck.swatch.soft.opacity(0.85) : deck.swatch.lead)
                        .fixedSize()
                    bar(fraction)
                    Text("-" + Clock.short(max(0, length - shown)))
                        .foregroundStyle(deck.swatch.soft.opacity(0.7))
                        .fixedSize()
            }
            .font(.system(size: max(8.5, 10 * scale), weight: .medium).monospacedDigit())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(Clock.short(shown)) of \(Clock.short(length))")
            .accessibilityAdjustableAction { direction in
                guard length > 0 else { return }
                let step: Double = direction == .increment ? 10 : -10
                deck.seek(fraction: min(1, max(0, (played + step) / length)))
            }
        }
    }

    private func bar(_ fraction: Double) -> some View {
        let hot = pointer.over(Zone.scrubber) || dragFraction != nil
        return GeometryReader { g in
            let w = max(1, g.size.width)
            let h: CGFloat = (hot ? 6 : 4) * scale
            ZStack(alignment: .leading) {
                Capsule().fill(deck.swatch.soft.opacity(0.18)).frame(height: h)
                Capsule()
                    .fill(LinearGradient(colors: [deck.swatch.lead, deck.swatch.echo], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(h, w * fraction), height: h)
                Circle().fill(deck.swatch.soft)
                    .overlay(Circle().strokeBorder(deck.swatch.lead, lineWidth: 1.5))
                    .frame(width: 11, height: 11)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
                    .offset(x: w * fraction - 5.5)
                    .opacity(hot ? 1 : 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in pointer.scrub = min(1, max(0, v.location.x / w)) }
                .onEnded { v in
                    deck.seek(fraction: min(1, max(0, v.location.x / w)))
                    pointer.scrub = nil
                })
        }
        .frame(height: 14 * scale)
        .zone(Zone.scrubber, pointer)
        .animation(.easeOut(duration: 0.12), value: hot)
        .help("Click or drag to move through the track")
    }
}

// MARK: - Sound bars and glow

struct SoundBars: View {
    let spectrum: Spectrum
    let playing: Bool
    let tint: Color

    var body: some View {
        Group {
            if spectrum.feed == .imitation && playing {
                TimelineView(.animation(minimumInterval: 1.0 / 24)) { context in
                    columns(Imitation.levels(at: context.date.timeIntervalSinceReferenceDate))
                }
            } else {
                columns(playing && spectrum.feed == .live ? spectrum.bands : [])
            }
        }
        .frame(width: 21, height: 14, alignment: .bottom)
        .accessibilityHidden(true)
        .help(spectrum.feed == .live ? "Following the music"
              : "To make these follow the music, allow Mini Deck in System Settings > Privacy & Security > Screen & System Audio Recording")
    }

    private func columns(_ levels: [Float]) -> some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<5, id: \.self) { i in
                let v = i < levels.count ? CGFloat(min(1, max(0, levels[i]))) : 0
                RoundedRectangle(cornerRadius: 1).fill(tint).frame(width: 3, height: 2.5 + 11.5 * v)
            }
        }
        .frame(height: 14, alignment: .bottom)
        .animation(.linear(duration: 0.06), value: levels)
    }
}

struct Halo: View {
    let swatch: Swatch
    let spectrum: Spectrum
    let playing: Bool

    var body: some View {
        let kick = (spectrum.feed == .live && playing) ? Double(spectrum.bands.first ?? 0) : 0
        Canvas { context, size in
            // Draw a bounded, rounded falloff instead of blurring beyond the
            // transparent window. The outer pixels remain completely clear.
            for distance in stride(from: Metrics.halo - 2, through: CGFloat.zero, by: -1) {
                let inset = Metrics.halo - distance
                let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
                guard rect.width > 0, rect.height > 0 else { continue }
                let radius = Metrics.corner + distance
                let path = Path(roundedRect: rect, cornerRadius: radius)
                var layer = context
                let fade = 1 - distance / Metrics.halo
                layer.opacity = Double(fade * fade) * exp(-Double(distance * distance) / 130)
                layer.stroke(path, with: .linearGradient(
                    Gradient(colors: [swatch.lead, swatch.echo]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)), lineWidth: 2)
            }
        }
            .opacity((playing ? Metrics.glow : Metrics.glow * 0.56) + 0.4 * kick)
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.12), value: kick)
    }
}

struct FrostedGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// True only for still images made by the layout checks, where the live glass cannot be drawn.
struct StillRenderKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var stillRender: Bool {
        get { self[StillRenderKey.self] }
        set { self[StillRenderKey.self] = newValue }
    }
}

struct Backdrop: View {
    let swatch: Swatch
    @Environment(\.stillRender) private var still

    var body: some View {
        ZStack {
            if still { Color.black.opacity(0.3) } else { FrostedGlass() }
            swatch.ground.opacity(0.84)
            LinearGradient(colors: [swatch.lead.opacity(0.5), .clear], startPoint: .topLeading, endPoint: .center)
            EllipticalGradient(colors: [swatch.echo.opacity(0.4), .clear], center: .bottomTrailing,
                               startRadiusFraction: 0, endRadiusFraction: 0.75)
        }
    }
}

struct HUDBadge: View {
    let message: HUDMessage?
    let swatch: Swatch

    var body: some View {
        if let message {
            Label(message.text, systemImage: message.symbol)
                .labelStyle(.titleAndIcon)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(swatch.ground.opacity(0.94), in: Capsule())
                .overlay(Capsule().strokeBorder(swatch.lead.opacity(0.45), lineWidth: 1))
                .foregroundStyle(.white)
                .padding(9)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
        }
    }
}

// MARK: - Hover drawer: the music, the artist, your listening

struct Heading: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .heavy))
            .tracking(0.9)
            .foregroundStyle(.secondary)
    }
}

struct Blurb: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.primary.opacity(0.88))
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct Waiting: View {
    let text: String
    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

struct Quiet: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct FactChip: View {
    let symbol: String
    let text: String
    let tint: Color
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(tint)
            Text(text).font(.system(size: 11, weight: .medium)).lineLimit(1)
        }
    }
}

/// Lays chips out left to right and wraps to a new line when they run out of room.
struct Flow: Layout {
    var spacing: CGFloat = 12
    var lineSpacing: CGFloat = 5

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], sizes: [CGSize], size: CGSize) {
        var points: [CGPoint] = [], sizes: [CGSize] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0 && x + size.width > width {
                x = 0
                y += line + lineSpacing
                line = 0
            }
            points.append(CGPoint(x: x, y: y))
            sizes.append(size)
            widest = max(widest, x + size.width)
            line = max(line, size.height)
            x += size.width + spacing
        }
        return (points, sizes, CGSize(width: min(widest, width), height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let laid = arrange(bounds.width, subviews)
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + laid.points[i].x, y: bounds.minY + laid.points[i].y),
                       anchor: .topLeading, proposal: ProposedViewSize(laid.sizes[i]))
        }
    }
}

struct InfoDrawer: View {
    let hub: Hub
    let deck: Deck

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
                MusicSection(deck: deck, account: hub.account)
            Rule()
            ArtistSection(deck: deck)
            Rule()
            ListeningSection(hub: hub, deck: deck)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Rule: View {
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
    }
}

extension Deck {
    var albumNotes: AlbumNotes? {
        if case .found(let n) = notes { return n }
        return nil
    }
    var notesPending: Bool { notes == .idle || notes == .loading }
}

/// 1. About this song and album.
struct MusicSection: View {
    let deck: Deck
    let account: SpotifyAccount

    var body: some View {
        let n = deck.albumNotes
        let spotifyAlbum = deck.source == .spotify && account.currentAlbum?.trackID == deck.track.trackID
            ? account.currentAlbum?.album : nil
        VStack(alignment: .leading, spacing: 6) {
            Heading(text: "About this song & album")
            if let note = deck.songNote {
                Blurb(text: note)
            }
            if n?.hasFacts == true || spotifyAlbum != nil {
                Flow {
                    if let date = ReleaseDateText.display(spotifyAlbum?.release_date)
                        ?? ReleaseDateText.display(n?.releaseDate) {
                        FactChip(symbol: "calendar", text: "Released \(date)", tint: deck.swatch.lead)
                    }
                    if let count = spotifyAlbum?.total_tracks ?? n?.songCount {
                        FactChip(symbol: "music.note.list", text: count == 1 ? "1 song" : "\(count) songs", tint: deck.swatch.lead)
                    }
                    if let seconds = n?.runtime { FactChip(symbol: "clock", text: Clock.runtime(seconds), tint: deck.swatch.lead) }
                    if let genre = n?.genre { FactChip(symbol: "tag", text: genre, tint: deck.swatch.lead) }
                }
            }
            if let summary = n?.summary {
                Blurb(text: summary)
            }
            if deck.notesPending {
                Waiting(text: "Looking up the album…")
            } else if deck.songNote == nil && n?.summary == nil && n?.hasFacts != true {
                Quiet(text: "No details found for this song or album.")
            }
        }
    }
}

/// 2. About the artist or band.
struct ArtistSection: View {
    let deck: Deck

    var body: some View {
        let p = deck.albumNotes?.artist
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Heading(text: p?.kind == .band ? "About the band" : "About the artist")
                Spacer(minLength: 4)
                if let audience = deck.audience, let count = audience.monthlyListeners {
                    Link("\(count) /mo · Spotify", destination: audience.url)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(deck.swatch.lead)
                        .lineLimit(1)
                        .help("Spotify monthly listeners from the public artist page, checked \(audience.checked.formatted()). This is the artist's audience, not your personal plays.")
                } else if deck.source == .spotify {
                    Link(destination: deck.audience?.url ?? p?.spotifyURL ?? spotifySearch) {
                        Label("Monthly listeners", systemImage: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(deck.swatch.lead)
                    .help("Open Spotify's public artist page. A number is shown here only when the page supplies verifiable audience metadata; the Web API does not provide it.")
                } else {
                    Text("Listeners not public")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .help("Apple Music does not expose an artist monthly-listener count through its public artist API.")
                }
            }
            Text(p?.name ?? deck.creditedArtist)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            if let p, p.hasFacts {
                Flow {
                    if let origin = p.origin { FactChip(symbol: "mappin.and.ellipse", text: origin, tint: deck.swatch.lead) }
                    if let years = years(p) { FactChip(symbol: "calendar", text: years, tint: deck.swatch.lead) }
                    if !p.genres.isEmpty {
                        FactChip(symbol: "guitars", text: p.genres.joined(separator: " · "), tint: deck.swatch.lead)
                    }
                }
            }
            if let bio = p?.summary {
                Blurb(text: bio)
            } else if deck.notesPending {
                Waiting(text: "Looking up the artist…")
            } else if p?.hasFacts != true {
                Quiet(text: "No artist details found.")
            }
        }
    }

    private func years(_ p: ArtistProfile) -> String? {
        guard let began = p.began else { return nil }
        if let ended = p.ended { return "\(began)–\(ended)" }
        switch p.kind {
        case .band: return "Formed \(began)"
        case .person: return "Born \(began)"
        case .other: return "Since \(began)"
        }
    }

    private var spotifySearch: URL {
        var url = URLComponents(string: "https://open.spotify.com/search/")!
        url.path += deck.creditedArtist
        return url.url!
    }
}

/// 3. The user's own listening numbers.
struct ListeningSection: View {
    let hub: Hub
    let deck: Deck

    var body: some View {
        let report = hub.statsMemo.report(hub: hub, track: deck.track, facts: deck.facts)
        VStack(alignment: .leading, spacing: 8) {
            let advanced = hub.prefs.statsAdvanced
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Heading(text: deck.source == .spotify ? "Your Spotify" : "Your Music library")
                Spacer(minLength: 0)
                if !report.isEmpty || advanced {
                    Button { hub.prefs.statsAdvanced.toggle() } label: {
                        Label(advanced ? "Show less" : "Show advanced",
                              systemImage: advanced ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(deck.swatch.lead)
                    .help(advanced ? "Show only the summary" : "Show all stats for this song, artist and album")
                }
                Button { hub.showHistory() } label: {
                    Label("History", systemImage: "clock.arrow.circlepath").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(deck.swatch.lead)
                .help("Open available listening history")
            }
            if deck.source == .spotify && !hub.archive.hasHistory {
                HStack {
                    Text("Spotify ranking period").font(.system(size: 10)).foregroundStyle(.secondary)
                    Spacer()
                    Picker("Spotify ranking period", selection: Binding(
                        get: { hub.prefs.spotifySpan }, set: { hub.prefs.spotifySpan = $0 })) {
                        ForEach(SpotifyAccount.Span.allCases, id: \.self) { span in
                            Text(span.label).tag(span)
                        }
                    }.labelsHidden().pickerStyle(.menu).fixedSize().controlSize(.mini)
                }
            }
            if advanced {
                let empty = deck.source == .spotify ? "No matching records available." : ""
                ScopeBlock(title: "This song", scope: report.song, tint: deck.swatch.lead, emptyText: empty)
                ScopeBlock(title: "This artist", scope: report.artist, tint: deck.swatch.lead, emptyText: empty)
                ScopeBlock(title: "This album", scope: report.album, tint: deck.swatch.lead, emptyText: empty)
            } else if deck.source == .spotify && !hub.archive.hasHistory
                        && hub.account.isConnected && hub.account.updated != nil {
                SpotifySummary(report: report, tint: deck.swatch.lead)
            } else if !report.isEmpty {
                SummaryRow(report: report, tint: deck.swatch.lead)
            }
            if deck.source == .spotify {
                Text(hub.archive.hasHistory ? "Saved Spotify history · export + ongoing records" : "Spotify account · all devices")
                    .font(.system(size: 9)).foregroundStyle(.secondary)
                if advanced {
                    Quiet(text: hub.archive.hasHistory
                          ? "History: \(hub.archive.coverage). \(hub.archive.syncNote)"
                          : "Rankings reflect affinity. Historical years are partial records, not play counts or exact listening dates.")
                    Button(hub.archive.busy ? "Importing…" : "Import full Spotify history…") { hub.importSpotifyHistory() }
                        .buttonStyle(.plain).font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(deck.swatch.lead)
                        .disabled(hub.archive.busy || hub.archive.loading)
                }
                if !hub.archive.hasHistory {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(hub.prefs.exportRequested ? "Full history requested" : "Full history not imported")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                            .help("Your saved reminder, not a live Spotify processing status.")
                        Spacer(minLength: 0)
                        Button("Import when ready") { hub.importSpotifyHistory() }
                            .buttonStyle(.plain).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(deck.swatch.lead)
                            .disabled(hub.archive.busy || hub.archive.loading)
                    }
                    if !hub.prefs.exportRequested {
                        Button("I've requested it") { hub.prefs.exportRequested = true }
                            .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
            }
            prompt(report.prompt)
            if report.isEmpty && report.prompt == .none {
                Quiet(text: deck.source == .spotify
                      ? "No matching data in the available Spotify history. This does not mean you've never played it."
                      : "No matching play history in your Music library.")
            }
        }
    }

    @ViewBuilder
    private func prompt(_ p: ListeningReport.Prompt) -> some View {
        switch p {
        case .none:
            EmptyView()
        case .loading:
            Waiting(text: "Loading your stats…")
        case .waiting:
            HStack(spacing: 8) {
                Waiting(text: "Finish signing in to Spotify in your browser.")
                Spacer(minLength: 0)
                Button("Cancel") { hub.account.cancelSignIn() }.controlSize(.mini)
            }
        case .connectSpotify:
            action("Connect Spotify to see where this song and artist rank for you.", "Connect…")
        case .reconnectSpotify:
            action("Your Spotify sign-in expired.", "Reconnect…")
        case .problem(let why):
            action(why, "Try Again…")
        }
    }

    private func action(_ text: String, _ label: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Quiet(text: text)
            Spacer(minLength: 0)
            Button(label) { hub.askToConnectSpotify() }.controlSize(.small)
        }
    }
}

/// Reuses the last report until the song or the underlying history changes, so hover,
/// resizing and redraws never repeat the matching work.
@MainActor
final class StatsMemo {
    private var key = ""
    private var cached = ListeningReport()

    func report(hub: Hub, track: Snapshot, facts: LibraryFacts?) -> ListeningReport {
        // Reading these values also keeps SwiftUI observing every input.
        let archive = hub.archive.snapshot, account = hub.account, library = hub.library
        let parts: [String] = [
            track.source.rawValue, track.trackID, track.title, track.artist, track.albumArtist, track.album,
            String(describing: facts), String(describing: account.status),
            account.updated.map { "\($0.timeIntervalSinceReferenceDate)" } ?? "-",
            "\(account.recent.count)", hub.prefs.spotifySpan.rawValue,
            "\(archive.events.count)", archive.last.map { "\($0.timeIntervalSinceReferenceDate)" } ?? "-",
            hub.archive.coverage, "\(hub.wrapped.songs.count)",
            library.scanned.map { "\($0.timeIntervalSinceReferenceDate)" } ?? "-", "\(library.scanning)",
            // Relative wording such as "5 min ago" refreshes once a minute.
            "\(Int(Date().timeIntervalSinceReferenceDate / 60))",
        ]
        let next = parts.joined(separator: "\u{1F}")
        if next == key { return cached }
        key = next
        cached = StatsBook.report(track: track, facts: facts, account: account, library: library,
                                  archive: hub.archive, span: hub.prefs.spotifySpan, historical: hub.wrapped.songs)
        return cached
    }
}

/// Compact interim rows; absent results never become zero or lifetime claims.
struct SpotifySummary: View {
    let report: ListeningReport
    let tint: Color
    var body: some View {
        VStack(spacing: 5) {
            if let years = report.song.tiles.first(where: { $0.caption == "years in history" }) {
                row("Song history", years.value)
            }
            if let rank = report.song.tiles.first(where: { $0.caption.hasPrefix("Spotify ranking") }) {
                row("Song ranking", rank.value)
            }
            if let rank = report.artist.tiles.first(where: { $0.caption.hasPrefix("Spotify ranking") }) {
                row("Artist ranking", rank.value)
            } else if let years = report.artist.tiles.first(where: { $0.caption == "years in history" }) {
                row("Artist history", years.value)
            }
            if let last = report.song.tiles.first(where: { $0.caption == "last in recent history" }) {
                row("Last recent play", last.value)
            }
            Text("Available account history · partial coverage")
                .font(.system(size: 9)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(tint).fontWeight(.semibold)
        }.font(.system(size: 11))
    }
}

/// Collapsed view: one top stat each for the song, artist and album.
struct SummaryRow: View {
    let report: ListeningReport
    let tint: Color

    var body: some View {
        let picks: [(String, StatTile)] = [("Song", report.song), ("Artist", report.artist), ("Album", report.album)]
            .compactMap { label, scope in scope.tiles.first.map { (label, $0) } }
        HStack(alignment: .top, spacing: 6) {
            ForEach(picks, id: \.0) { label, tile in
                VStack(alignment: .leading, spacing: 1) {
                    Text(label.uppercased())
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if let symbol = tile.symbol {
                            Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(tint)
                        }
                        Text(tile.value)
                            .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                        if let supplement = tile.supplement {
                            Text(supplement)
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text(tile.caption)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 7, style: .continuous))
                .accessibilityElement(children: .combine)
                .help(tile.helpText)
            }
        }
    }
}

/// Tiles and a short song list for one subject: the song, the artist or the album.
struct ScopeBlock: View {
    let title: String
    let scope: StatScope
    let tint: Color
    var emptyText = ""

    var body: some View {
        if !scope.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.primary.opacity(0.85))
                if !scope.tiles.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .topLeading),
                                             count: min(3, scope.tiles.count)),
                              alignment: .leading, spacing: 6) {
                        ForEach(Array(scope.tiles.enumerated()), id: \.offset) { item in StatCell(tile: item.element, tint: tint) }
                    }
                }
                if !scope.lines.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(scope.linesTitle).font(.system(size: 9.5)).foregroundStyle(.secondary)
                        ForEach(Array(scope.lines.enumerated()), id: \.offset) { i, line in
                            HStack(spacing: 6) {
                                Text("\(i + 1)").font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(tint).frame(width: 12, alignment: .trailing)
                                Text(line.title).font(.system(size: 11)).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(line.detail).font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.04), in: .rect(cornerRadius: 7, style: .continuous))
                }
                Text(scope.caption).font(.system(size: 9)).foregroundStyle(.tertiary)
            }
        } else if !emptyText.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 10.5, weight: .semibold))
                Quiet(text: emptyText)
            }
        }
    }
}

struct StatCell: View {
    let tile: StatTile
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let symbol = tile.symbol {
                    Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(tint)
                }
                Text(tile.value)
                    .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
                if let supplement = tile.supplement {
                    Text(supplement)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(tile.caption)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 7, style: .continuous))
        .accessibilityElement(children: .combine)
        .help(tile.helpText)
    }
}

// MARK: - Right-click menu

struct CardMenu: View {
    let hub: Hub
    let deck: Deck
    let stage: Stage
    let prefs: Prefs

    var body: some View {
        if deck.hasTrack {
            Button(deck.isPlaying ? "Pause" : "Play", action: deck.togglePlay)
            Button("Next Track", action: deck.skipForward)
            Button("Previous Track", action: deck.skipBack)
            Divider()
            Toggle("Shuffle", isOn: Binding(get: { deck.track.shuffle }, set: { _ in deck.toggleShuffle() }))
            Toggle("Repeat", isOn: Binding(get: { deck.track.loop }, set: { _ in deck.toggleRepeat() }))
            Divider()
            if deck.source == .spotify {
                Button("Copy Track Link", action: deck.copyLink).disabled(deck.shareURL == nil)
            }
        }
        Toggle("Compact View", isOn: Binding(get: { prefs.compactView }, set: { hub.setCompact($0) }))
        Toggle("Sound Bars", isOn: Binding(get: { prefs.soundBars }, set: { prefs.soundBars = $0 }))
        Toggle("Show Lyrics", isOn: Binding(get: { prefs.showLyrics }, set: { hub.setLyrics($0) }))
        Button(deck.appOpen ? "Show \(deck.source.appName)" : "Open \(deck.source.appName)") { deck.revealApp() }
        if deck.source == .spotify && !hub.account.isConnected && hub.account.status != .waiting {
            Button("Connect Spotify Account…") { hub.askToConnectSpotify() }
        }
        Divider()
        Menu("Move To") {
            ForEach(Corner.allCases) { corner in
                Button(corner.title) { stage.park(at: corner) }
            }
        }
        Toggle("Show in Notch", isOn: Binding(get: { prefs.notchMode }, set: { hub.setNotchMode($0) }))
        Button("Hide Player") { stage.hide() }
    }
}
