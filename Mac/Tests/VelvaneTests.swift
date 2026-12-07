import XCTest

final class VelvaneTests: XCTestCase {
    func testConfigLoadsPartialAndBrokenFiles() throws {
        let partial = try JSONDecoder().decode(VelvaneConfig.self, from: Data(#"{"labelText":"NOIR","tiles":"not a list"}"#.utf8))
        XCTAssertEqual(partial.labelText, "NOIR")
        XCTAssertEqual(partial.tiles, [])
        XCTAssertTrue(partial.island.enabled)
        let empty = try JSONDecoder().decode(VelvaneConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, VelvaneConfig())
    }

    func testConfigRoundTrips() throws {
        var c = VelvaneConfig()
        c.tiles = [TileCard(name: "A", pictures: ["set:opart"], flashColor: "white")]
        c.wallpaper = WallpaperChoice(kind: .video, value: "clip.mp4", motion: false)
        let back = try JSONDecoder().decode(VelvaneConfig.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back, c)
    }

    func testTileContentKeyTimesEndAtOneSoTheWrapDoesNotStutter() {
        let starts = [0.0, 0.25, 0.5, 0.75]
        let (_, k) = TileTiming.contents(starts: starts, round: 1.0)
        XCTAssertEqual(k.count, starts.count + 1)
        XCTAssertEqual(k.last, 1.0)
    }

    func testFlashRestsBetweenChangesAndHitsAtEachChange() {
        let starts = [0.0, 0.25, 0.5]
        let (v, k) = TileTiming.kicks(starts: starts, round: 0.75, peak: 0.8, rest: 0, decay: 0.07)
        XCTAssertEqual(k, k.sorted(), "key times must not go backwards")
        XCTAssertEqual(v.count, k.count)
        for s in starts {   // peak exactly at every change
            let i = k.firstIndex { abs($0 - s / 0.75) < 1e-9 }
            XCTAssertNotNil(i); XCTAssertEqual(v[i!], 0.8)
        }
        let mid = k.firstIndex { $0 > 0.15 / 0.75 }!   // halfway between changes the flash is gone
        XCTAssertEqual(v[mid - 1], 0)
    }

    func testIslandFindsTheNotch() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let n = IslandGeometry.notch(screenFrame: screen, safeTop: 32, leftArea: CGRect(x: 0, y: 950, width: 658, height: 32),
                                     rightArea: CGRect(x: 854, y: 950, width: 658, height: 32))
        XCTAssertEqual(n, CGRect(x: 658, y: 950, width: 196, height: 32))
        XCTAssertNil(IslandGeometry.notch(screenFrame: screen, safeTop: 0, leftArea: nil, rightArea: nil))
        let pill = IslandGeometry.virtualNotch(screenFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440), menuBarHeight: 25)
        XCTAssertEqual(pill.midX, 1280); XCTAssertEqual(pill.maxY, 1440)
        let hang = IslandGeometry.hanging(CGSize(width: 400, height: 150), under: n!, screenFrame: screen)
        XCTAssertEqual(hang.midX, n!.midX); XCTAssertEqual(hang.maxY, screen.maxY)
    }

    func testSpotifyNotification() {
        let info: [AnyHashable: Any] = ["Name": "Song", "Artist": "Band", "Album": "LP", "Duration": NSNumber(value: 214000),
                                        "Playback Position": NSNumber(value: 81.5), "Player State": "Playing", "Track ID": "spotify:track:abc123"]
        let s = NowPlayingMonitor.parseSpotify(info, now: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(s?.title, "Song"); XCTAssertEqual(s?.duration, 214); XCTAssertEqual(s?.position, 81.5); XCTAssertEqual(s?.playing, true)
        XCTAssertEqual(NowPlayingMonitor.spotifyTrackID(s?.trackID), "abc123")
        XCTAssertNil(NowPlayingMonitor.parseSpotify(["Player State": "Stopped"], now: .now))
    }

    func testMusicNotification() {
        let info: [AnyHashable: Any] = ["Name": "Track", "Artist": "Artist", "Album": "Album", "Total Time": NSNumber(value: 180000),
                                        "Player State": "Paused", "PersistentID": NSNumber(value: Int64(42))]
        let s = NowPlayingMonitor.parseMusic(info, now: .now)
        XCTAssertEqual(s?.duration, 180); XCTAssertEqual(s?.playing, false); XCTAssertEqual(s?.trackID, "42")
    }

    func testPlaybackPositionAdvancesAndClamps() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var s = NowPlayingState(source: "Music", title: "t", artist: "", album: "", duration: 100, position: 90, playing: true, updated: t0)
        XCTAssertEqual(s.position(at: t0.addingTimeInterval(5)), 95)
        XCTAssertEqual(s.position(at: t0.addingTimeInterval(50)), 100)
        s.playing = false
        XCTAssertEqual(s.position(at: t0.addingTimeInterval(50)), 90)
    }

    func testLabelRowsFollowTheMonth() {
        XCTAssertEqual(LabelCalendarView.rows(days: 31), [Array(1...10), Array(11...17), Array(18...24), Array(25...31)])
        XCTAssertEqual(LabelCalendarView.rows(days: 28).last, Array(25...28))
    }

    /// Every file the manifest names ships in the repository, and nothing in it comes from elsewhere.
    func testBundledCatalogIsComplete() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent("Content/Wallpapers")
        let m = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: folder.appendingPathComponent("manifest.json")))
        XCTAssertGreaterThanOrEqual(m.wallpapers.count, 9)
        XCTAssertEqual(Set(m.wallpapers.map(\.id)).count, m.wallpapers.count)
        for w in m.wallpapers {
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(w.still).path), w.still)
            if let l = w.loop { XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(l).path), l) }
            XCTAssertNotNil(w.credit, "\(w.id) needs a credit line")
        }
        for s in m.sets {
            XCTAssertGreaterThanOrEqual(s.pictures.count, 4)
            for p in s.pictures { XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("sets/\(s.id)/\(p)").path), p) }
        }
    }

    func testPauseRules() {
        var cfg = VelvaneConfig()   // defaults: pause when covered and in Low Power Mode, keep playing on battery
        var scanned = false
        let halfShowing = { () -> Double in scanned = true; return 0.5 }
        XCTAssertTrue(PauseRules.decide(.init(), config: cfg, visible: halfShowing).play)
        XCTAssertEqual(PauseRules.decide(.init(displaysAsleep: true), config: cfg, visible: halfShowing).reason, "displays asleep")
        XCTAssertEqual(PauseRules.decide(.init(lowPowerMode: true), config: cfg, visible: halfShowing).reason, "low power mode")
        XCTAssertTrue(PauseRules.decide(.init(onBattery: true), config: cfg, visible: halfShowing).play)
        XCTAssertEqual(PauseRules.decide(.init(), config: cfg, visible: { 0.01 }).reason, "desktop covered")
        cfg.pauseOnBattery = true
        XCTAssertEqual(PauseRules.decide(.init(onBattery: true), config: cfg, visible: halfShowing).reason, "on battery")
        cfg.pauseWhenCovered = false
        scanned = false
        XCTAssertTrue(PauseRules.decide(.init(), config: cfg, visible: { 0 }).play)
        _ = PauseRules.decide(.init(), config: cfg, visible: halfShowing)
        XCTAssertFalse(scanned, "the window scan must be skipped when the covered rule is off")
    }

    func testLabelLineShowsTheMonthUnlessTyped() {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 14))!
        let label = LabelCalendarView(date: date)
        XCTAssertEqual(label.day, 14)
        XCTAssertEqual(label.daysInMonth, 28)
        XCTAssertEqual(label.month, LabelCalendarView.monthName(date))
        XCTAssertFalse(label.month.isEmpty)
        XCTAssertEqual(LabelCalendarView(date: date, line: "NOIR").line, "NOIR")
    }

    func testPartialNestedSettingsKeepTheirDefaults() throws {
        let json = #"{"island":{"enabled":false},"wallpaper":{"value":"ink"},"tiles":[{"name":"Mine","interval":"fast"}]}"#
        let cfg = try JSONDecoder().decode(VelvaneConfig.self, from: Data(json.utf8))
        XCTAssertFalse(cfg.island.enabled, "a partial island block must not switch the island back on")
        XCTAssertTrue(cfg.island.expandOnHover)
        XCTAssertEqual(cfg.wallpaper.value, "ink")
        XCTAssertEqual(cfg.wallpaper.kind, .bundled)
        XCTAssertEqual(cfg.tiles.count, 1)
        XCTAssertEqual(cfg.tiles.first?.name, "Mine")
        XCTAssertEqual(cfg.tiles.first?.interval, 0.25)
    }

    /// A track notification travels through the distributed notification center to the monitor, and the island
    /// picks the right mode for it. Private notification names, no network, nothing written to disk.
    func testTrackNotificationReachesTheIsland() {
        let base = "velvane.test.\(UUID().uuidString)"
        let monitor = NowPlayingMonitor(spotifyName: base + ".spotify", musicName: base + ".music")
        monitor.fetchArtwork = false
        monitor.persist = false
        let arrived = expectation(description: "track arrives")
        var seen: NowPlayingState?
        monitor.onChange = { state, _ in
            if let state, seen == nil { seen = state; arrived.fulfill() }
        }
        monitor.start()
        let info: [String: Any] = ["Name": "Midnight Silver", "Artist": "Velvane Sessions", "Album": "Night", "Player State": "Playing",
                                   "Duration": 214_000, "Playback Position": 81.0, "Track ID": "spotify:track:0000"]
        DistributedNotificationCenter.default().postNotificationName(.init(base + ".spotify"), object: nil, userInfo: info, deliverImmediately: true)
        wait(for: [arrived], timeout: 5)
        XCTAssertEqual(seen?.title, "Midnight Silver")
        XCTAssertEqual(seen?.source, "Spotify")
        XCTAssertEqual(seen?.playing, true)
        let settings = IslandSettings()
        XCTAssertEqual(IslandModel.mode(playing: seen != nil, hovering: false, settings: settings), .compact)
        XCTAssertEqual(IslandModel.mode(playing: true, hovering: true, settings: settings), .expanded)
        XCTAssertEqual(IslandModel.mode(playing: false, hovering: true, settings: settings), .hidden)
        var idle = settings; idle.showWhenIdle = true
        XCTAssertEqual(IslandModel.mode(playing: false, hovering: false, settings: idle), .idle)
    }

    func testPlaygroundButtonNeedsWorkingGeneration() {
        XCTAssertTrue(PlaygroundAvailability.showsButton(sheetSupported: true, generation: .supported))
        XCTAssertFalse(PlaygroundAvailability.showsButton(sheetSupported: true, generation: .notSupported),
                       "a Mac that reports the sheet but can't generate gets no button")
        XCTAssertFalse(PlaygroundAvailability.showsButton(sheetSupported: true, generation: .unknown))
        XCTAssertFalse(PlaygroundAvailability.showsButton(sheetSupported: false, generation: .supported))
    }

    func testIslandSubtitleSkipsAMissingArtist() {
        var s = NowPlayingState.sample
        XCTAssertEqual(IslandModel.subtitle(s), "Harbour Lights · Spotify")
        s.artist = ""
        XCTAssertEqual(IslandModel.subtitle(s), "Spotify")
    }
    func testIslandPoseActsLikeAVector() {
        let a = IslandPose(width: 300, height: 40, open: 1)
        let b = IslandPose(width: 100, radius: 12, compact: 0.5)
        XCTAssertEqual((a + b) - b, a)
        var half = a; half.scale(by: 0.5)
        XCTAssertEqual(half.width, 150); XCTAssertEqual(half.open, 0.5)
        XCTAssertEqual(IslandPose.zero.magnitudeSquared, 0)
        XCTAssertEqual(IslandPose(width: 3, height: 4).magnitudeSquared, 25)
    }

    func testIslandScriptMovesLikeSwiftUISprings() {
        let spring = IslandMotion.normal.spring(from: .hidden, to: .compact)
        let track = IslandSpringTrack(start: 0.0, moves: [.init(time: 1, target: 1.0, spring: spring)])
        XCTAssertEqual(track.value(at: 0.5), 0)
        XCTAssertEqual(track.value(at: 1.3), spring.value(target: 1.0, initialVelocity: 0, time: 0.3), accuracy: 1e-9)
        XCTAssertGreaterThan((0..<200).map { track.value(at: 1 + Double($0) / 100) }.max()!, 1, "out of the notch it should bounce")
        // a move that interrupts another keeps going from where the value is, without a jump
        let both = IslandSpringTrack(start: 0.0, moves: [.init(time: 0, target: 1.0, spring: spring), .init(time: 0.2, target: 0.0, spring: spring)])
        XCTAssertEqual(both.value(at: 0.2), spring.value(target: 1.0, initialVelocity: 0, time: 0.2), accuracy: 1e-9)
        XCTAssertEqual(both.value(at: 0.2001), both.value(at: 0.2), accuracy: 1e-3)
    }

    func testIslandScriptSettlesInEachMode() {
        let script = IslandScript.demo(notch: CGSize(width: 200, height: 34))
        for (t, mode) in [(1.7, IslandModel.Mode.peek), (3.2, .expanded), (7.3, .compact), (9.8, .peek), (10.7, .compact), (11.6, .hidden)] {
            let f = script.frame(at: t)
            let target = f.model.pose(for: mode)
            XCTAssertEqual(script.mode(at: t), mode)
            XCTAssertEqual(f.pose.width, target.width, accuracy: 1.5, "width at \(t) s")
            XCTAssertEqual(f.pose.height, target.height, accuracy: 1.5, "height at \(t) s")
            XCTAssertEqual(f.pose.open, target.open, accuracy: 0.02, "open at \(t) s")
            XCTAssertEqual(f.pose.line, target.line, accuracy: 0.02, "peek line at \(t) s")
        }
        XCTAssertEqual(script.frame(at: 3.25).playing, 1, accuracy: 0.05)
        XCTAssertEqual(script.frame(at: 4.15).playing, 0, accuracy: 0.05, "paused between the clicks")
        XCTAssertEqual(script.frame(at: 5.02).model.previous?.title, script.tracks[0].state.title)
        XCTAssertLessThan(script.frame(at: 5.05).swap, 0.5, "the next track crossfades in")
        XCTAssertGreaterThan(script.frame(at: 5.1).pulse, 0.3, "and the island bumps")
        var still = script; still.peeks = false
        XCTAssertEqual(still.mode(at: 1.0), .compact, "without peeks music starts small")
    }

    func testIslandContentFadesStayInRangeThroughTheBounce() {
        let script = IslandScript.demo(notch: CGSize(width: 200, height: 34))
        for i in 0...Int(script.duration * 60) {
            let s = script.frame(at: Double(i) / 60)
            let f = IslandFrame(model: s.model, pose: s.pose, pulse: s.pulse, canvas: CGSize(width: 640, height: 260))
            for v in [f.appear, f.wingsIn, f.badgeIn, f.lineIn, f.textIn, f.progressIn, f.buttonsIn, f.idleIn, f.shapeOpacity, f.shadow] {
                XCTAssert((0...1).contains(v), "fade \(v) at frame \(i)")
            }
            XCTAssertGreaterThan(f.width, 0); XCTAssertGreaterThanOrEqual(f.artRect.width, 0)
        }
    }

    func testIslandOpenLayoutHasRoomUnderTheButtons() {
        for notch in [CGSize(width: 180, height: 32), CGSize(width: 220, height: 38)] {
            let m = IslandModel(notch: notch)
            let rows = IslandLayout.rows(notch: notch)
            let open = m.size(for: .expanded)
            XCTAssertLessThan(rows.art.upperBound, rows.progress.lowerBound)
            XCTAssertLessThan(rows.progress.upperBound, rows.buttons.lowerBound)
            XCTAssertEqual(open.height - rows.buttons.upperBound, IslandLayout.bottom, accuracy: 0.01, "black under the buttons")
            XCTAssertGreaterThanOrEqual(IslandLayout.bottom, 20)
            let f = IslandFrame(model: m, pose: m.pose(for: .expanded), pulse: 0, canvas: CGSize(width: 560, height: 260))
            XCTAssertLessThanOrEqual(f.titleRect.maxX, f.barsRect.minX - 8, "the title stops before the bars")
            XCTAssertEqual(f.artRect.minX, f.progressRect.minX, accuracy: 0.01)
            XCTAssertLessThanOrEqual(f.shapeRect.height + 30, 260, "the open island and its shadow fit the engine's panel")
        }
    }

    func testAccentComesFromColourfulCoversOnly() {
        func image(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGImage {
            let ctx = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            return ctx.makeImage()!
        }
        XCTAssertEqual(IslandAccent.from(image(0.5, 0.5, 0.5)), .white)
        XCTAssertEqual(IslandAccent.from(nil), .white)
        let blue = IslandAccent.from(image(0.1, 0.2, 0.6))
        XCTAssertGreaterThan(blue.b, blue.r); XCTAssertGreaterThan(blue.b, 0.9, "light enough to read on black")
    }

    func testPointerPushedAgainstTheTopEdgeIsOverTheIsland() {
        let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        let notch = CGRect(x: 790, y: 1131, width: 220, height: 38)
        let area = IslandGeometry.hoverArea(island: CGSize(width: 340, height: 38), under: notch, screenFrame: screen)
        XCTAssertTrue(area.contains(CGPoint(x: 900, y: 1169)), "the very top row reports y = maxY")
        XCTAssertTrue(area.contains(CGPoint(x: 900 + 175, y: 1150)), "the end of a wing")
        XCTAssertFalse(area.contains(CGPoint(x: 900, y: 1100)), "below the island")
        XCTAssertTrue(IslandGeometry.nearTop(CGPoint(x: 10, y: 1169), screenFrame: screen))
        XCTAssertFalse(IslandGeometry.nearTop(CGPoint(x: 900, y: 600), screenFrame: screen))
    }
    func testOldIslandSettingsKeepTheirValuesAndGetNewDefaults() throws {
        let old = try JSONDecoder().decode(IslandSettings.self, from: Data(#"{"enabled":true,"showWhenIdle":true,"expandOnHover":false,"speed":"warp"}"#.utf8))
        XCTAssertTrue(old.showWhenIdle); XCTAssertFalse(old.expandOnHover)
        XCTAssertEqual(old.speed, .normal, "an unknown value falls back to the default")
        XCTAssertEqual(old.idleStyle, .clock); XCTAssertTrue(old.timer); XCTAssertEqual(old.hideWhenPausedAfter, 60)
        var s = IslandSettings(); s.speed = .snappy; s.hideWhenPausedAfter = 10; s.spotify = false; s.idleStyle = .dot
        XCTAssertEqual(try JSONDecoder().decode(IslandSettings.self, from: JSONEncoder().encode(s)), s)
    }

    func testIslandModePriorities() {
        var s = IslandSettings()
        XCTAssertEqual(IslandModel.mode(playing: true, hovering: false, settings: s, peeking: true), .peek)
        XCTAssertEqual(IslandModel.mode(playing: true, hovering: true, settings: s, peeking: true), .expanded, "the open island wins over a peek")
        XCTAssertEqual(IslandModel.mode(playing: false, hovering: false, settings: s, timerRunning: true), .compact)
        XCTAssertEqual(IslandModel.mode(playing: false, hovering: false, settings: s, pinned: true), .expanded, "a click opens it from the notch")
        XCTAssertEqual(IslandModel.mode(playing: false, hovering: false, settings: s, peeking: true), .peek, "a charging peek comes out of the notch")
        s.expandOnHover = false
        XCTAssertEqual(IslandModel.mode(playing: true, hovering: true, settings: s), .compact)
        XCTAssertEqual(IslandModel.mode(playing: true, hovering: true, settings: s, pinned: true), .expanded)
    }

    func testTimerCountsPausesAndAdds() {
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        var t = IslandTimer.start(300, at: t0)
        XCTAssertEqual(t.remaining(at: t0.addingTimeInterval(60)), 240, accuracy: 1e-9)
        t = t.paused(at: t0.addingTimeInterval(60))
        XCTAssertEqual(t.remaining(at: t0.addingTimeInterval(500)), 240, "paused time doesn't run")
        t = t.resumed(at: t0.addingTimeInterval(500))
        XCTAssertEqual(t.remaining(at: t0.addingTimeInterval(560)), 180, accuracy: 1e-9)
        t = t.adding(60, at: t0.addingTimeInterval(560))
        XCTAssertEqual(t.remaining(at: t0.addingTimeInterval(560)), 240, accuracy: 1e-9)
        XCTAssertEqual(t.length, 360)
        XCTAssertFalse(t.isDone(at: t0.addingTimeInterval(799)))
        XCTAssertTrue(t.isDone(at: t0.addingTimeInterval(800.01)))
        XCTAssertEqual(IslandTimer.clock(299.2), "5:00", "rounds up, so it never shows 0:00 early")
        XCTAssertEqual(IslandTimer.clock(3725), "1:02:05")
        XCTAssertEqual(IslandTimer.lengthText(25 * 60), "25 min")
        XCTAssertEqual(IslandTimer.lengthText(90 * 60), "1 h 30 min")
    }

    func testBatteryPeeksOnPlugInAndAtTwentyAndTen() {
        func b(_ p: Int, _ plugged: Bool = false) -> IslandBattery { IslandBattery(percent: p, pluggedIn: plugged, charging: plugged) }
        XCTAssertNil(IslandBattery.peek(old: nil, new: b(80)), "nothing when the engine starts")
        XCTAssertEqual(IslandBattery.peek(old: b(80), new: b(80, true)), .charging(80))
        XCTAssertNil(IslandBattery.peek(old: b(80, true), new: b(81, true)))
        XCTAssertEqual(IslandBattery.peek(old: b(81, true), new: b(81))?.label, "On Battery", "unplugging says so briefly")
        XCTAssertEqual(IslandBattery.peek(old: b(21), new: b(20)), .lowBattery(20))
        XCTAssertNil(IslandBattery.peek(old: b(19), new: b(18)), "warns once per step")
        XCTAssertEqual(IslandBattery.peek(old: b(11), new: b(10)), .lowBattery(10))
        XCTAssertEqual(IslandBattery.symbol(percent: 50, charging: true), "battery.100percent.bolt")
    }

    func testPeeksGrowUnderTheNotchOrUseTheWings() {
        var m = IslandModel(notch: CGSize(width: 200, height: 34))
        m.peek = .track(NowPlayingState.sample)
        XCTAssertGreaterThan(m.size(for: .peek).height, 34, "a title peek grows under the notch")
        XCTAssertEqual(m.pose(for: .peek).compact, 1, "and keeps the cover and the bars")
        m.peek = .charging(50)
        XCTAssertEqual(m.size(for: .peek), m.size(for: .compact), "the charge sits in the wings")
        XCTAssertEqual(m.pose(for: .peek).badge, 1)
        XCTAssertEqual(m.pose(for: .peek).compact, 0)
        m.idleStyle = .clock
        XCTAssertGreaterThan(m.size(for: .idle).width, m.notch.width + 80, "the clock needs wider wings than the dot")
    }

    func testMotionSpeedsAndReduceMotion() {
        let normal = IslandMotion.normal.spring(from: .compact, to: .expanded).response
        XCTAssertGreaterThan(IslandMotion(speed: .calm).spring(from: .compact, to: .expanded).response, normal)
        XCTAssertLessThan(IslandMotion(speed: .snappy).spring(from: .compact, to: .expanded).response, normal)
        XCTAssertEqual(IslandMotion(reduceMotion: true).spring(from: .hidden, to: .compact).dampingRatio, 1, accuracy: 1e-9, "no bounce")
        XCTAssertFalse(IslandMotion(reduceMotion: true).bumps)
    }

    func testOpenIslandWingsStayClearOfTheNotch() {
        for notch in [CGSize(width: 180, height: 32), CGSize(width: 220, height: 38)] {
            let m = IslandModel(notch: notch)
            let f = IslandFrame(model: m, pose: m.pose(for: .expanded), pulse: 0, canvas: CGSize(width: 560, height: 260))
            XCTAssertLessThanOrEqual(f.switchRect.maxX, 280 - notch.width / 2 - 4, "the music/timer switch stays left of the notch")
            XCTAssertGreaterThanOrEqual(f.batteryRect.minX, 280 + notch.width / 2 + 4, "the battery stays right of it")
            XCTAssertGreaterThanOrEqual(f.switchRect.minX, f.shapeRect.minX + 10)
            XCTAssertLessThanOrEqual(f.batteryRect.maxX, f.shapeRect.maxX - 10)
            XCTAssertGreaterThanOrEqual(f.timerBodyRect.height, 2 * 29 + 8, "two rows of timer lengths fit")
        }
    }

    func testFullScreenReachStripSitsJustUnderTheNotch() {
        let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        let notch = CGRect(x: 790, y: 1131, width: 220, height: 38)
        let reach = IslandGeometry.reachArea(notch: notch, screenFrame: screen)
        XCTAssertTrue(reach.contains(CGPoint(x: 900, y: 1131 - 10)), "a little under the notch opens it")
        XCTAssertFalse(reach.contains(CGPoint(x: 900, y: 1169)), "the top edge is the menu bar's, not the strip's")
        XCTAssertFalse(reach.contains(CGPoint(x: 900, y: 1131 - 40)), "further down is the app's")
        XCTAssertFalse(reach.contains(CGPoint(x: 600, y: 1125)), "and only under the notch")
    }

    func testActivityMessagesParseAndRejectJunk() {
        let now = Date(timeIntervalSinceReferenceDate: 5000)
        let ok = IslandActivity.parse(#"{"v":1,"id":"a.1","app":"com.example.app","kind":"download","state":"update","title":"Starfall","progress":1.7,"alert":true}"#, now: now)
        XCTAssertEqual(ok?.activity.kind, .download)
        XCTAssertEqual(ok?.activity.progress, 1, "progress is clamped to 0…1")
        XCTAssertEqual(ok?.activity.value, "100%")
        XCTAssertEqual(ok?.alert, true)
        XCTAssertEqual(IslandActivity.parse(#"{"id":"a","app":"b","kind":"steam-update"}"#, now: now)?.activity.kind, .background)
        XCTAssertEqual(IslandActivity.parse(#"{"id":"a","app":"b","kind":"teleport"}"#, now: now)?.activity.kind, .generic)
        XCTAssertNil(IslandActivity.parse(#"{"v":2,"id":"a","app":"b"}"#, now: now), "a future format is ignored")
        XCTAssertNil(IslandActivity.parse(#"{"id":"","app":"b"}"#, now: now))
        XCTAssertNil(IslandActivity.parse(#"{"id":"a","app":"b","state":"explode"}"#, now: now))
        XCTAssertNil(IslandActivity.parse("not json", now: now))
        XCTAssertEqual(IslandActivity.parse(#"{"id":"a","app":"b","title":"\#(String(repeating: "x", count: 300))"}"#, now: now)?.activity.title.count, 80)
    }

    func testActivitiesGoStaleAndTheRightOneIsDrawn() {
        let t0 = Date(timeIntervalSinceReferenceDate: 5000)
        func a(_ id: String, _ kind: IslandActivity.Kind, _ age: Double) -> IslandActivity {
            IslandActivity(id: id, app: "x", kind: kind, title: id, subtitle: "", progress: nil, quiet: false, updated: t0.addingTimeInterval(-age))
        }
        XCTAssertFalse(a("x", .download, 59).isStale(at: t0))
        XCTAssertTrue(a("x", .download, 61).isStale(at: t0), "an app that isn't running: dropped after a minute")
        XCTAssertFalse(a("x", .download, 300).isStale(at: t0, appRunning: true), "a running app's stage can take minutes")
        XCTAssertTrue(a("x", .download, 601).isStale(at: t0, appRunning: true))
        var game = a("g", .launch, 7200); game.quiet = true
        XCTAssertFalse(game.isStale(at: t0, appRunning: true), "a quiet activity lasts while its app runs")
        XCTAssertNil(game.expiry(appRunning: true))
        XCTAssertTrue(game.isStale(at: t0, appRunning: false))
        XCTAssertEqual(IslandActivity.primary([a("bg", .background, 0), a("dl", .download, 5), a("go", .launch, 9)])?.id, "go")
        XCTAssertEqual(IslandActivity.primary([a("old", .download, 9), a("new", .download, 1)])?.id, "new")
        XCTAssertEqual(IslandActivity.primary([a("bg", .background, 0)])?.id, "bg")
        XCTAssertNil(IslandActivity.primary([]))
    }

    func testQuietHidesTheIslandEvenWhenOpenOrPeeking() {
        let s = IslandSettings()
        XCTAssertEqual(IslandModel.mode(playing: true, hovering: true, settings: s, peeking: true, pinned: true, quiet: true), .hidden)
        XCTAssertEqual(IslandModel.mode(playing: false, hovering: false, settings: s, activity: true), .compact, "an activity brings the island out")
    }

    // MARK: macOS widget layout

    private func widgetPrefs(_ items: [(id: String, kind: String, family: Int, app: String, ext: String, origin: [Double], col: Int, row: Int)]) -> [String: Any] {
        var instances: [Data] = []
        var groups: [String: [String: Any]] = [:]
        for it in items {
            let archive = DesktopWidgets.archiveWidget(kind: it.kind, family: it.family, appID: it.app, extensionID: it.ext)!
            instances.append(try! PropertyListSerialization.data(fromPropertyList: ["uuid": it.id, "widget": archive], format: .binary, options: 0))
            let key = "\(it.origin)"
            var g = groups[key] ?? ["Origin": it.origin, "Items": [[String: Any]]()]
            var list = g["Items"] as! [[String: Any]]
            list.append(["Column": it.col, "Row": it.row, "Identifier": it.id, "Size": [["1": "Small", "2": "Medium", "3": "Large"]["\(it.family)"]!: [String: Any]()], "ZOrder": list.count])
            g["Items"] = list; groups[key] = g
        }
        let storage: [String: Any] = ["CompatibilityVersion": 1, "NumberedDisplays": [["Number": 0, "Resolutions": [["Size": [1800.0, 1130.0], "Groups": Array(groups.values)]]]]]
        return ["widgets": ["vers": 1, "instances": instances,
                            "DesktopWidgetPlacementStorage": try! PropertyListSerialization.data(fromPropertyList: storage, format: .binary, options: 0)]]
    }

    func testWidgetChangesTouchOnlyVelvanesWidgets() {
        let ours = DesktopWidgets.extensionID, menu: CGFloat = 39, size = CGSize(width: 1800, height: 1130)
        let prefs = widgetPrefs([("A", "vitrina.label", 2, DesktopWidgets.appID, ours, [8, 8], 0, 0),
                                 ("B", "weather", 1, "com.example.weather", "com.example.weather.widget", [8, 8], 0, 1)])
        let before = DesktopWidgets.placed(in: prefs, menuBar: menu, visibleSize: size)
        XCTAssertEqual(before.first { $0.id == "A" }?.frame.origin, CGPoint(x: 16, y: 55), "same grid as macOS: 8 pt group margin + 8 pt inset under the menu bar")
        XCTAssertEqual(before.first { $0.id == "B" }?.frame.origin, CGPoint(x: 16, y: 235))
        XCTAssertEqual(before.first { $0.id == "A" }?.kind, "vitrina.label")
        XCTAssertEqual(before.first { $0.id == "A" }?.family, 2)

        let (moved, e1) = DesktopWidgets.changed(prefs, .move(id: "A", to: CGPoint(x: 500, y: 300)), menuBar: menu, visibleSize: size)
        XCTAssertNil(e1)
        let after = DesktopWidgets.placed(in: moved!, menuBar: menu, visibleSize: size)
        XCTAssertEqual(after.first { $0.id == "A" }?.frame.origin, CGPoint(x: 500, y: 300))
        XCTAssertEqual(after.first { $0.id == "B" }?.frame, before.first { $0.id == "B" }?.frame, "the other app's widget doesn't move")

        let (refused, e2) = DesktopWidgets.changed(prefs, .remove(id: "B"), menuBar: menu, visibleSize: size)
        XCTAssertNil(refused); XCTAssertNotNil(e2, "another app's widget is never removed")

        let (resized, _) = DesktopWidgets.changed(moved!, .resize(id: "A", family: 1), menuBar: menu, visibleSize: size)
        let r = DesktopWidgets.placed(in: resized!, menuBar: menu, visibleSize: size).first { $0.id == "A" }
        XCTAssertEqual(r?.family, 1); XCTAssertEqual(r?.frame.origin, CGPoint(x: 500, y: 300))

        let (added, _) = DesktopWidgets.changed(resized!, .add(kind: "vitrina.picture.5", family: 1, at: CGPoint(x: 1620, y: 55)), menuBar: menu, visibleSize: size)
        let a = DesktopWidgets.placed(in: added!, menuBar: menu, visibleSize: size)
        XCTAssertEqual(a.count, 3)
        XCTAssertEqual(a.first { $0.kind == "vitrina.picture.5" }?.frame.origin, CGPoint(x: 1620, y: 55))

        let (removed, _) = DesktopWidgets.changed(added!, .remove(id: "A"), menuBar: menu, visibleSize: size)
        XCTAssertEqual(DesktopWidgets.placed(in: removed!, menuBar: menu, visibleSize: size).map(\.id).sorted().first { $0 == "A" }, nil)
        XCTAssertNotNil(DesktopWidgets.placed(in: removed!, menuBar: menu, visibleSize: size).first { $0.id == "B" })
    }

    func testDeskSnapsToTheWidgetGridFromEitherEdge() {
        let geo = DeskGeometry(screen: CGSize(width: 1800, height: 1169), menuBar: 39, notch: nil)
        XCTAssertEqual(geo.snapped(CGPoint(x: 30, y: 70), size: CGSize(width: 164, height: 164)), CGPoint(x: 16, y: 55))
        XCTAssertEqual(geo.snapped(CGPoint(x: 1610, y: 600), size: CGSize(width: 164, height: 164)), CGPoint(x: 1620, y: 595), "lines up from the right edge too")
        XCTAssertEqual(geo.snapped(CGPoint(x: 640, y: 700), size: CGSize(width: 164, height: 164)).x, 640, "far from the grid it stays where it was dropped")
    }

    func testDeskClockHonoursTwentyFourHoursWhateverTheSystemLanguage() {
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 7; c.hour = 14; c.minute = 5; c.second = 9
        let d = Calendar.current.date(from: c)!
        XCTAssertEqual(DeskItemView.time(d, hours24: true, seconds: true), "14:05:09")
        XCTAssertEqual(DeskItemView.time(d, hours24: true, seconds: false), "14:05")
        XCTAssertEqual(DeskItemView.time(d, hours24: false, seconds: false), "2:05 PM")
    }

    func testIslandPagesFollowTheSettingsAndSlide() {
        var s = IslandSettings(); s.timer = false
        s.shelf = false; s.calendar = false
        XCTAssertEqual(IslandModel.pages(for: s), [.music])
        s.timer = true
        XCTAssertEqual(IslandModel.pages(for: s), [.music, .timer])
        s.shelf = true
        XCTAssertEqual(IslandModel.pages(for: s), [.music, .shelf, .timer])
        var m = IslandModel(); m.pages = [.music, .timer]
        let f = IslandFrame(model: m, pose: m.pose(for: .expanded), pulse: 0, canvas: CGSize(width: 600, height: 260), page: 0.25)
        XCTAssertEqual(f.shown(.music), 0.75, accuracy: 1e-9)
        XCTAssertEqual(f.shown(.timer), 0.25, accuracy: 1e-9)
        XCTAssertEqual(f.side(.timer), 0.75, accuracy: 1e-9, "the next page waits on the right")
        XCTAssertEqual(f.side(.music), -0.25, accuracy: 1e-9)
    }

    func testOpenIslandGrowsWithItsPagesButFitsItsPanel() {
        var m = IslandModel(); m.notch = CGSize(width: 200, height: 32)
        m.pages = [.music, .timer]
        XCTAssertEqual(m.size(for: .expanded).width, 420, "two pages: as wide as before")
        m.pages = Array(repeating: .music, count: 5)
        let w = m.size(for: .expanded).width
        XCTAssertGreaterThan(w, 420)
        XCTAssertLessThanOrEqual(w + 2 * 10 + 2 * 18, 600, "room for the shoulders and the shadow in the 600-pt panel")
    }

    func testShelfKeepsNewestLastWithoutDuplicatesAndForgetsDeletedFiles() throws {
        let a = URL(fileURLWithPath: "/tmp/a.pdf"), b = URL(fileURLWithPath: "/tmp/b.png"), c = URL(fileURLWithPath: "/tmp/c.zip")
        XCTAssertEqual(IslandShelf.adding([a, b], to: []), [a, b])
        XCTAssertEqual(IslandShelf.adding([a], to: [a, b]), [b, a], "dropped again: moves to the end")
        XCTAssertEqual(IslandShelf.adding([c], to: [a, b], limit: 2), [b, c], "past the limit the oldest leaves")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let kept = dir.appendingPathComponent("kept.txt"), gone = dir.appendingPathComponent("gone.txt")
        try Data("x".utf8).write(to: kept)
        let store = dir.appendingPathComponent("shelf.json")
        IslandShelf.save([kept, gone], to: store)
        XCTAssertEqual(IslandShelf.load(from: store).map(\.path), [kept.path], "a file that is no longer there is left out")
        XCTAssertEqual(IslandShelf.columns(width: 280), 4)
    }

    func testCalendarFindsCallLinksAndAnnouncesEachEventOnce() {
        XCTAssertEqual(IslandCalendar.meetingLink(in: [nil, "Room 4", "Join: https://us02web.zoom.us/j/123?pwd=x thanks"])?.host, "us02web.zoom.us")
        XCTAssertEqual(IslandCalendar.meetingLink(in: ["https://meet.google.com/abc-defg-hij"])?.absoluteString, "https://meet.google.com/abc-defg-hij")
        XCTAssertNil(IslandCalendar.meetingLink(in: ["https://example.com/zoom.us/fake", "notzoom.us.example.com"]), "only the call services' own hosts")

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func ev(_ id: String, in minutes: Double) -> IslandEvent {
            IslandEvent(id: id, title: id, start: now.addingTimeInterval(minutes * 60), end: now.addingTimeInterval((minutes + 30) * 60))
        }
        let midnight = Calendar.current.startOfDay(for: now)
        let day = IslandEvent(id: "day", title: "day", start: midnight, end: midnight.addingTimeInterval(86400), allDay: true)
        let events = [ev("later", in: 30), ev("soon", in: 4), day]
        XCTAssertEqual(IslandCalendar.dueAlert(events, now: now, lead: 5 * 60, announced: [])?.id, "soon")
        XCTAssertNil(IslandCalendar.dueAlert(events, now: now, lead: 5 * 60, announced: ["soon"]), "once per event")
        XCTAssertNil(IslandCalendar.dueAlert(events, now: now, lead: 0, announced: []), "reminders off")
        XCTAssertNil(IslandCalendar.dueAlert([ev("past", in: -2)], now: now, lead: 300, announced: []), "long started: too late to announce")

        XCTAssertEqual(IslandCalendar.upcoming(events + [ev("over", in: -45)], now: now).map(\.id), ["soon", "later", "day"],
                       "timed ones by start, today's all-day ones after, finished ones gone")
        XCTAssertEqual(IslandCalendar.relative(ev("x", in: 4.2), now: now), "in 5 min")
        XCTAssertEqual(IslandCalendar.relative(ev("x", in: 80), now: now), "in 1 h 20 min")
        XCTAssertEqual(IslandCalendar.relative(ev("x", in: -5), now: now), "now")
    }

    func testBarsFollowTheBassAndTheHighs() {
        func run(_ hz: Double, blocks: Int = 30) -> [Float] {
            var bands = AudioBands(sampleRate: 48000)
            var out: [Float] = []
            var phase = 0.0
            for _ in 0..<blocks {
                let block = (0..<512).map { _ -> Float in phase += 2 * .pi * hz / 48000; return Float(0.5 * sin(phase)) }
                out = block.withUnsafeBufferPointer { bands.process($0, dt: 512.0 / 48000) }
            }
            return out
        }
        let bass = run(100), highs = run(7000)
        XCTAssertGreaterThan(bass[0], 0.8, "a bass note fills the first bar")
        XCTAssertLessThan(bass[3], 0.3)
        XCTAssertGreaterThan(highs[3], 0.8, "a high note fills the last bar")
        XCTAssertLessThan(highs[0], 0.3)
        let quiet = [Float](repeating: 0, count: 512)
        XCTAssertTrue(quiet.withUnsafeBufferPointer { AudioBands.silent($0) })
    }

    func testSwipesNeedADistanceAndOneClearDirection() {
        XCTAssertEqual(IslandSwipe.classify(dx: -60, dy: 5), .left)
        XCTAssertEqual(IslandSwipe.classify(dx: 60, dy: -10), .right)
        XCTAssertEqual(IslandSwipe.classify(dx: 4, dy: 45), .down)
        XCTAssertEqual(IslandSwipe.classify(dx: -3, dy: -45), .up)
        XCTAssertNil(IslandSwipe.classify(dx: 20, dy: 10), "too short")
        XCTAssertNil(IslandSwipe.classify(dx: 50, dy: 45), "diagonal: neither")
    }
}
