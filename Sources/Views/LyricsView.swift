// Mini Deck. Copyright (c) 2026 Michael Uretzky. All rights reserved.
// Free for personal use. See LICENSE.

import SwiftUI

/// Lyrics under the full-size player. Time-coded lyrics follow the song line by line;
/// click a line to jump to it.
struct LyricsPanel: View {
    let deck: Deck
    let pointer: Pointer
    var open = true
    var toggle: () -> Void = {}

    static let bodyHeight: CGFloat = 104
    /// Shows a line a moment early, so it is on screen as it is sung.
    static let lead: Double = 0.3
    @Environment(\.stillRender) private var still

    var body: some View {
        let sw = deck.swatch
        VStack(alignment: .leading, spacing: 6) {
            Button(action: toggle) {
                HStack(spacing: 6) {
                    Image(systemName: "quote.bubble.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(sw.lead)
                    Heading(text: "Lyrics")
                    Spacer(minLength: 0)
                    if open, case .found(let words) = deck.lyrics, words.kind == .plain {
                        Text("Not time-synced")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(sw.soft.opacity(0.8))
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(open ? "Hide lyrics" : "Show lyrics")
            .accessibilityLabel(open ? "Hide lyrics" : "Show lyrics")
            if open {
                content(sw)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .clipped()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(LinearGradient(colors: [sw.lead.opacity(0.12), sw.echo.opacity(0.06)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(sw.lead.opacity(0.16), lineWidth: 1)
        )
        .help(open ? "Lyrics from LRCLIB. Click a line to jump to it." : "Click to show lyrics")
        .animation(.easeInOut(duration: 0.2), value: deck.lyrics)
    }

    @ViewBuilder
    private func content(_ sw: Swatch) -> some View {
        switch deck.lyrics {
        case .idle, .loading:
            Waiting(text: "Finding lyrics…")
        case .missing:
            Quiet(text: "No lyrics found for this song.")
        case .found(let words):
            switch words.kind {
            case .instrumental:
                Quiet(text: "Instrumental")
            case .plain:
                LyricLines(lines: words.lines, current: nil, swatch: sw, seek: nil)
            case .synced where still:
                LyricLines(lines: words.lines,
                           current: words.lineIndex(at: deck.elapsed(at: .now) + Self.lead),
                           swatch: sw,
                           seek: { _ in })
            case .synced:
                TimelineView(.periodic(from: .now, by: EnergyPolicy.progressStep(deck.energyContext))) { context in
                    LyricLines(lines: words.lines,
                               current: words.lineIndex(at: deck.elapsed(at: context.date) + Self.lead),
                               swatch: sw,
                               seek: { deck.seek(to: $0) })
                }
            }
        }
    }
}

/// The scrolling list of lines. The current line is bright and kept in view.
struct LyricLines: View {
    let lines: [LyricLine]
    let current: Int?
    let swatch: Swatch
    let seek: ((Double) -> Void)?
    @Environment(\.stillRender) private var still

    var body: some View {
        if still { stillLines } else { liveLines }
    }

    /// Image snapshots cannot draw scroll views, so stills show the lines near the current one.
    private var stillLines: some View {
        let at = current ?? 0
        let from = max(0, at - 1)
        let upTo = min(lines.count, from + 5)
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(lines[from..<upTo]) { line in row(line) }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: LyricsPanel.bodyHeight, alignment: .top)
        .clipped()
    }

    private var liveLines: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(lines) { line in
                        row(line).id(line.id)
                    }
                }
                .padding(.vertical, seek != nil ? LyricsPanel.bodyHeight * 0.35 : 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            .frame(height: LyricsPanel.bodyHeight)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.18),
                                         .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onAppear { follow(proxy, animated: false) }
            .onChange(of: current) { _, _ in follow(proxy, animated: true) }
            .onChange(of: lines) { _, _ in
                if let first = lines.first { proxy.scrollTo(first.id, anchor: .top) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lyrics")
    }

    private func follow(_ proxy: ScrollViewProxy, animated: Bool) {
        guard seek != nil else { return }
        let target = current ?? lines.first?.id
        guard let target else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(target, anchor: UnitPoint(x: 0, y: 0.4)) }
        } else {
            proxy.scrollTo(target, anchor: UnitPoint(x: 0, y: 0.4))
        }
    }

    @ViewBuilder
    private func row(_ line: LyricLine) -> some View {
        let isNow = line.id == current
        let past = current.map { line.id < $0 } ?? false
        let synced = seek != nil
        let text = Text(line.isBreak ? "♪" : line.text)
            .font(.system(size: 13, weight: synced ? .semibold : .medium))
            .foregroundStyle(isNow ? Color.white : synced ? swatch.soft.opacity(past ? 0.38 : 0.55) : Color.white.opacity(0.82))
            .shadow(color: isNow ? swatch.lead.opacity(0.6) : .clear, radius: 6)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .scaleEffect(isNow ? 1.03 : 1, anchor: .leading)
            .animation(.easeOut(duration: 0.25), value: isNow)
        if let seek, !line.isBreak {
            Button { seek(line.time) } label: { text.contentShape(.rect) }
                .buttonStyle(.plain)
        } else {
            text
        }
    }
}
