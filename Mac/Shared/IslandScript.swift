import SwiftUI

/// A value moved by a list of springs the way SwiftUI moves it: each move starts from where the value is, at the
/// speed it has. `reset` starts a move from a fixed value instead (a swap begins at 0).
struct IslandSpringTrack<V: VectorArithmetic> {
    struct Move {
        var time: Double
        var target: V
        var spring: Spring
        var reset: V? = nil
    }
    var start: V
    var moves: [Move]

    func value(at t: Double) -> V {
        var from = start, velocity = V.zero, segment = 0.0
        var current: Move?
        for m in moves where m.time <= t {
            if let c = current {
                let dt = m.time - segment, delta = c.target - from
                let next = from + c.spring.value(target: delta, initialVelocity: velocity, time: dt)
                velocity = c.spring.velocity(target: delta, initialVelocity: velocity, time: dt)
                from = next
            }
            if let r = m.reset { from = r; velocity = .zero }
            segment = m.time
            current = m
        }
        guard let c = current else { return start }
        return from + c.spring.value(target: c.target - from, initialVelocity: velocity, time: t - segment)
    }
}

/// The island going through its moves on a fixed timeline: music starts and its title peeks, the pointer opens
/// it, pause and play, the next track, the pointer leaves, another track starts by itself and peeks, the music
/// stops. `frame(at:)` gives the exact state at any moment with the engine's springs, so the app's preview and
/// `--island-preview` videos are drawn off screen and match the real thing. It ends where it starts (hidden).
struct IslandScript {
    struct Track {
        var state: NowPlayingState
        var artwork: CGImage?
        var accent: IslandAccent
    }
    struct Frame {
        var model: IslandModel
        var pose: IslandPose
        var playing: Double
        var swap: Double
        var pulse: Double
        var page: Double
        var now: Date
        /// the pointer's tip, from the top centre of the island (nil: not drawn)
        var pointer: CGPoint?
        /// 0…1 while a click ripples, otherwise 0
        var click: Double
    }

    var notch: CGSize
    var tracks: [Track]          // three: the first plays, the second comes from "next", the third starts by itself
    var hasNotch = true
    var motion = IslandMotion.normal
    var peeks = true             // the title shows under the notch when a track starts
    let duration = 11.6
    static let base = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // the timeline, in seconds
    static let start = 0.5, hoverIn = 1.76, pause = 3.3, resume = 4.2, next = 5.0, hoverOut = 6.65, auto = 7.4
    static let peekEnd = auto + 2.6, stop = 10.8
    static let clicks = [pause, resume, next]

    func frame(at t: Double) -> Frame {
        var m = IslandModel(notch: notch)
        m.hasNotch = hasNotch
        m.now = Self.base.addingTimeInterval(t)
        m.battery = IslandBattery(percent: 82, pluggedIn: false, charging: false)
        m.mode = mode(at: t)
        let index: Int? = t < Self.start ? nil : t < Self.next ? 0 : t < Self.auto ? 1 : t < Self.stop ? 2 : nil
        if let i = index {
            m.nowPlaying = state(i, at: t)
            m.artwork = tracks[i].artwork
            m.accent = tracks[i].accent
            m.previousAccent = i > 0 ? tracks[i - 1].accent : tracks[0].accent
            if i > 0 { m.previous = tracks[i - 1].state; m.previousArtwork = tracks[i - 1].artwork }
        } else if t >= Self.stop {
            m.lingering = state(2, at: Self.stop)
            m.lingeringArtwork = tracks[2].artwork
            m.accent = tracks[2].accent
            m.previousAccent = tracks[2].accent
        }
        m.peek = .track(tracks[t < Self.auto ? 0 : 2].state)

        var first = m; first.peek = .track(tracks[0].state)
        var third = m; third.peek = .track(tracks[2].state)
        let opening = peeks ? IslandModel.Mode.peek : .compact
        var poseMoves: [IslandSpringTrack<IslandPose>.Move] = [
            .init(time: Self.start, target: first.pose(for: opening), spring: motion.spring(from: .hidden, to: opening)),
            .init(time: Self.hoverIn, target: m.pose(for: .expanded), spring: motion.spring(from: opening, to: .expanded)),
            .init(time: Self.hoverOut, target: m.pose(for: .compact), spring: motion.spring(from: .expanded, to: .compact)),
        ]
        if peeks {
            poseMoves.append(.init(time: Self.auto, target: third.pose(for: .peek), spring: motion.spring(from: .compact, to: .peek)))
            poseMoves.append(.init(time: Self.peekEnd, target: m.pose(for: .compact), spring: motion.spring(from: .peek, to: .compact)))
        }
        poseMoves.append(.init(time: Self.stop, target: m.pose(for: .hidden), spring: motion.spring(from: .compact, to: .hidden)))
        let poses = IslandSpringTrack(start: m.pose(for: .hidden), moves: poseMoves)
        let playing = IslandSpringTrack(start: 0.0, moves: [
            .init(time: Self.start, target: 1, spring: motion.playing),
            .init(time: Self.pause, target: 0, spring: motion.playing),
            .init(time: Self.resume, target: 1, spring: motion.playing),
            .init(time: Self.stop, target: 0, spring: motion.playing),
        ])
        let swap = IslandSpringTrack(start: 1.0, moves: [
            .init(time: Self.next, target: 1, spring: motion.swap, reset: 0),
            .init(time: Self.auto, target: 1, spring: motion.swap, reset: 0),
        ])
        let pulse = IslandSpringTrack(start: 0.0, moves: motion.bumps ? [
            .init(time: Self.next, target: 1, spring: motion.pulseOut),
            .init(time: Self.next + motion.pulseHold, target: 0, spring: motion.pulseBack),
            .init(time: Self.auto, target: 1, spring: motion.pulseOut),
            .init(time: Self.auto + motion.pulseHold, target: 0, spring: motion.pulseBack),
        ] : [])
        return Frame(model: m, pose: poses.value(at: t), playing: playing.value(at: t), swap: swap.value(at: t),
                     pulse: pulse.value(at: t), page: 0, now: m.now, pointer: pointer(at: t), click: click(at: t))
    }

    func mode(at t: Double) -> IslandModel.Mode {
        switch t {
        case ..<Self.start: return .hidden
        case ..<Self.hoverIn: return peeks ? .peek : .compact
        case ..<Self.hoverOut: return .expanded
        case ..<Self.auto: return .compact
        case ..<Self.peekEnd: return peeks ? .peek : .compact
        case ..<Self.stop: return .compact
        default: return .hidden
        }
    }

    /// The track as the player reports it at time t (the first one is paused between the two clicks).
    private func state(_ i: Int, at t: Double) -> NowPlayingState {
        var s = tracks[i].state
        switch i {
        case 0:
            let startPos = 61.0, played = Self.pause - Self.start
            if t < Self.pause { s.position = startPos; s.updated = Self.base.addingTimeInterval(Self.start); s.playing = true }
            else if t < Self.resume { s.position = startPos + played; s.updated = Self.base.addingTimeInterval(Self.pause); s.playing = false }
            else { s.position = startPos + played; s.updated = Self.base.addingTimeInterval(Self.resume); s.playing = true }
        case 1:
            s.position = 0; s.updated = Self.base.addingTimeInterval(Self.next); s.playing = true
        default:
            s.position = 0; s.updated = Self.base.addingTimeInterval(Self.auto); s.playing = t < Self.stop
        }
        return s
    }

    /// Where the pointer is: it comes to the island, presses pause, play, next, and leaves.
    private func pointer(at t: Double) -> CGPoint? {
        let rows = IslandLayout.rows(notch: notch)
        let buttonsY = (rows.buttons.lowerBound + rows.buttons.upperBound) / 2 + 2
        let nextX = (50 + 8) / 2 + IslandLayout.buttonSpacing + (42 + 8) / 2
        let rest = CGPoint(x: 190, y: 150), over = CGPoint(x: 52, y: notch.height * 0.55)
        let play = CGPoint(x: 2, y: buttonsY), next = CGPoint(x: nextX + 2, y: buttonsY), away = CGPoint(x: 205, y: 175)
        let keys: [(Double, CGPoint)] = [(0, rest), (1.15, rest), (1.7, over), (2.7, over), (3.2, play), (4.45, play),
                                         (4.9, next), (5.8, next), (6.4, away), (duration, away)]
        guard let j = keys.lastIndex(where: { $0.0 <= t }) else { return rest }
        guard j + 1 < keys.count else { return keys[j].1 }
        let (t0, a) = keys[j], (t1, b) = keys[j + 1]
        let u = IslandMath.stage(t, t0, t1)
        return CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
    }

    private func click(at t: Double) -> Double {
        for c in Self.clicks where t >= c && t < c + 0.35 { return (t - c) / 0.35 }
        return 0
    }

    /// The preview's three tracks: made-up names with covers from the bundled picture sets.
    static func demo(notch: CGSize, motion: IslandMotion = .normal, peeks: Bool = true) -> IslandScript {
        let cosmos = Catalog.tilePictures(["set:cosmos"])
        func cover(_ name: String) -> CGImage? {
            cosmos.first { $0.lastPathComponent == name }.flatMap { ImageLoader.cgImage($0, maxPixel: 300) }
        }
        func track(_ title: String, _ artist: String, _ duration: Double, _ art: CGImage?) -> Track {
            Track(state: NowPlayingState(source: "Spotify", title: title, artist: artist, album: "", duration: duration,
                                         position: 0, playing: true, updated: base, trackID: "demo:" + title),
                  artwork: art, accent: IslandAccent.from(art))
        }
        let sphere = Catalog.file("sets/nature/sea.jpg").flatMap { ImageLoader.cgImage($0, maxPixel: 300) }
        return IslandScript(notch: notch, tracks: [
            track("Gymnopédie No. 1", "Erik Satie", 185, sphere),
            track("Für Elise", "Ludwig van Beethoven", 175, cover("saturn.jpg")),
            track("Nocturne in E-flat", "Frédéric Chopin", 270, cover("nebula.jpg")),
        ], motion: motion, peeks: peeks)
    }
}
