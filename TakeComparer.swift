import Cocoa
import AVKit
import AVFoundation

// MARK: - Data models

struct Marker: Codable {
    let key: String
    let start: Double
    let end: Double
}

struct TimelineData: Codable {
    let events: [Marker]?
    let duration: Double?
}

// MARK: - Timeline view

final class TimelineView: NSView {
    // Recorded this session
    var liveMarkers: [Marker] = [] { didSet { needsDisplay = true } }
    // Loaded from a reference JSON file
    var refMarkers: [Marker] = [] { didSet { needsDisplay = true } }
    // Currently-held key bars (key -> start time)
    var activeKeys: [String: Double] = [:] { didSet { needsDisplay = true } }
    var duration: Double = 1 { didSet { needsDisplay = true } }
    var currentTime: Double = 0 { didSet { needsDisplay = true } }
    var onScrub: ((Double) -> Void)?
    var pxPerSec: CGFloat = 80

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    private let rulerH: CGFloat = 16
    private let trackH: CGFloat = 36
    private let pad:    CGFloat = 4

    func xFor(_ t: Double) -> CGFloat { CGFloat(t) * pxPerSec }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        NSColor(white: 0.07, alpha: 1).setFill()
        b.fill()

        // -- Ruler: draw only ticks in the dirty rect for performance --
        let tStart = max(0, Double(dirtyRect.minX / pxPerSec) - 1)
        let tEnd   = min(duration + 1, Double(dirtyRect.maxX / pxPerSec) + 1)

        // Minor tick every 1s, medium every 5s, major every 30s
        var t = floor(tStart)
        while t <= tEnd {
            let x = xFor(t)
            let sec = Int(t)
            let isMajor  = sec % 30 == 0
            let isMedium = sec % 5  == 0
            let tickH: CGFloat = isMajor ? 13 : isMedium ? 8 : 4
            let path = NSBezierPath()
            path.move(to: NSPoint(x: x, y: 0)); path.line(to: NSPoint(x: x, y: tickH))
            path.lineWidth = isMajor ? 1.2 : 0.6
            NSColor(white: isMajor ? 0.45 : 0.25, alpha: 1).setStroke()
            path.stroke()
            if isMedium {
                let s = Int(t)
                let lbl = s >= 60 ? String(format: "%d:%02d", s/60, s%60) : "\(s)s"
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: isMajor ? 9 : 8,
                                                       weight: isMajor ? .medium : .regular),
                    .foregroundColor: NSColor(white: isMajor ? 0.6 : 0.38, alpha: 1)
                ]
                NSAttributedString(string: lbl, attributes: attrs).draw(at: NSPoint(x: x + 2, y: 0))
            }
            t += 1
        }

        // -- Track row helper --
        func drawBar(x1: CGFloat, x2: CGFloat, yBase: CGFloat, color: NSColor, alpha: CGFloat, live: Bool) {
            let bx2 = max(x2, x1 + 3)
            let by1 = yBase + pad, by2 = yBase + trackH - pad
            color.withAlphaComponent(alpha).setFill()
            NSRect(x: x1, y: by1, width: bx2 - x1, height: by2 - by1).fill()
            // highlight top
            NSColor(white: 1, alpha: 0.25 * alpha).setFill()
            NSRect(x: x1, y: by1, width: bx2 - x1, height: 2).fill()
            // live edge pulse
            if live {
                NSColor.white.withAlphaComponent(0.6).setFill()
                NSRect(x: bx2 - 3, y: by1, width: 3, height: by2 - by1).fill()
            }
        }

        let aY = rulerH                  // A track (top)
        let bY = rulerH + trackH + 1     // B track (bottom)

        let colA = NSColor(red: 1.0, green: 0.30, blue: 0.30, alpha: 1)
        let colB = NSColor(red: 0.25, green: 0.55, blue: 1.0, alpha: 1)

        // -- Row labels --
        func rowLabel(_ s: String, y: CGFloat, col: NSColor) {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9, weight: .bold),
                .foregroundColor: col
            ]
            NSAttributedString(string: s, attributes: attrs).draw(at: NSPoint(x: 4, y: y + pad + 1))
        }
        rowLabel("A", y: aY, col: colA)
        rowLabel("B", y: bY, col: colB)

        // separator between tracks
        NSColor(white: 0.2, alpha: 0.8).setFill()
        NSRect(x: 0, y: rulerH + trackH, width: b.width, height: 1).fill()

        // -- Reference markers (dimmed, sorted into A/B rows) --
        for m in refMarkers {
            let isB = m.key.lowercased() == "b"
            drawBar(x1: xFor(m.start), x2: xFor(m.end),
                    yBase: isB ? bY : aY,
                    color: isB ? colB : colA, alpha: 0.45, live: false)
        }

        // -- Live markers (sorted into A/B rows) --
        for m in liveMarkers {
            let isB = m.key.lowercased() == "b"
            drawBar(x1: xFor(m.start), x2: xFor(m.end),
                    yBase: isB ? bY : aY,
                    color: isB ? colB : colA, alpha: 0.9, live: false)
        }

        // -- Currently-held keys (live extending bars) --
        for (key, startT) in activeKeys {
            let isB = key == "b"
            drawBar(x1: xFor(startT), x2: xFor(currentTime),
                    yBase: isB ? bY : aY,
                    color: isB ? colB : colA, alpha: 0.9, live: true)
        }

        // -- Playhead --
        let px = xFor(currentTime)
        let ph = NSBezierPath()
        ph.move(to: NSPoint(x: px, y: 0)); ph.line(to: NSPoint(x: px, y: b.height))
        ph.lineWidth = 2
        NSColor.white.withAlphaComponent(0.9).setStroke()
        ph.stroke()

        let tri = NSBezierPath()
        tri.move(to: NSPoint(x: px - 5, y: 0))
        tri.line(to: NSPoint(x: px + 5, y: 0))
        tri.line(to: NSPoint(x: px, y: 8))
        tri.close()
        NSColor.white.setFill(); tri.fill()
    }

    override func mouseDown(with event: NSEvent)    { scrub(event) }
    override func mouseDragged(with event: NSEvent) { scrub(event) }

    private func scrub(_ event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        let t = max(0, min(Double(x / pxPerSec), duration))
        onScrub?(t)
    }
}

// MARK: - Main window controller

final class MainWindowController: NSWindowController, NSWindowDelegate {
    private let player    = AVPlayer()
    private let playerView = AVPlayerView()
    private let timeline  = TimelineView()
    private let timelineScroll = NSScrollView()
    private let playPauseBtn = NSButton()
    private let zoomInBtn  = NSButton()
    private let zoomOutBtn = NSButton()
    private let timeLabel     = NSTextField(labelWithString: "0:00.00")
    private let durationLabel = NSTextField(labelWithString: "")

    private var liveMarkers: [Marker] = []
    private var activeKeys:  [String: Double] = [:]   // key -> press start time
    private var duration: Double = 1

    private var tickTimer:    Timer?
    private var timeObserver: Any?
    private var keyDownMon:   Any?
    private var keyUpMon:     Any?

    var currentTime: Double {
        let t = player.currentTime().seconds
        return t.isNaN || t.isInfinite ? 0 : t
    }

    convenience init() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        win.title = "Take Comparer"
        win.center()
        self.init(window: win)
        win.delegate = self
        buildUI()
        buildMenu()
        startTick()
        installKeyHandlers()
    }

    deinit {
        if let o = timeObserver  { player.removeTimeObserver(o) }
        if let m = keyDownMon    { NSEvent.removeMonitor(m) }
        if let m = keyUpMon      { NSEvent.removeMonitor(m) }
    }

    // MARK: - UI

    private func buildUI() {
        guard let win = window else { return }
        win.appearance = NSAppearance(named: .darkAqua)

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.08, alpha: 1).cgColor

        playerView.player = player
        playerView.controlsStyle = .none
        playerView.wantsLayer = true
        playerView.layer?.backgroundColor = NSColor.black.cgColor

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30), queue: .main
        ) { [weak self] t in
            guard let self else { return }
            let s = t.seconds.isNaN ? 0 : t.seconds
            self.timeLabel.stringValue = self.timeStr(s)
        }

        playPauseBtn.bezelStyle = .rounded
        playPauseBtn.font = NSFont.systemFont(ofSize: 18)
        playPauseBtn.isBordered = false
        playPauseBtn.target = self
        playPauseBtn.title = "▶"; playPauseBtn.action = #selector(togglePlay)

        timeLabel.font     = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        timeLabel.textColor = .white
        durationLabel.font  = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        durationLabel.textColor = NSColor(white: 0.4, alpha: 1)

        // Key hint badges
        let hintA = makeBadge("A", color: NSColor(red: 1, green: 0.3, blue: 0.3, alpha: 1))
        let hintB = makeBadge("B", color: NSColor(red: 0.3, green: 0.6, blue: 1, alpha: 1))
        let hintLbl = NSTextField(labelWithString: "hold to mark")
        hintLbl.font = NSFont.systemFont(ofSize: 10); hintLbl.textColor = NSColor(white: 0.45, alpha: 1)

        for btn in [zoomOutBtn, zoomInBtn] {
            btn.bezelStyle = .rounded
            btn.font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
            btn.isBordered = false
            btn.target = self
        }
        zoomOutBtn.title = "−"; zoomOutBtn.action = #selector(zoomOut)
        zoomInBtn.title  = "+"; zoomInBtn.action  = #selector(zoomIn)
        let zoomLbl = NSTextField(labelWithString: "zoom")
        zoomLbl.font = NSFont.systemFont(ofSize: 10); zoomLbl.textColor = NSColor(white: 0.4, alpha: 1)

        let left   = NSStackView(views: [timeLabel, durationLabel])
        left.spacing = 6; left.alignment = .centerY
        let center = NSStackView(views: [playPauseBtn])
        center.spacing = 8
        let right  = NSStackView(views: [hintA, hintB, hintLbl,
                                         NSView(), zoomLbl, zoomOutBtn, zoomInBtn])
        right.spacing = 6; right.alignment = .centerY

        let ctrlRow = NSStackView(views: [left, NSView(), center, NSView(), right])
        ctrlRow.spacing = 8
        ctrlRow.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
        ctrlRow.wantsLayer = true
        ctrlRow.layer?.backgroundColor = NSColor(white: 0.1, alpha: 1).cgColor

        // Wrap timeline in a scroll view
        timelineScroll.documentView = timeline
        timelineScroll.hasHorizontalScroller = true
        timelineScroll.hasVerticalScroller = false
        timelineScroll.autohidesScrollers = true
        timelineScroll.drawsBackground = false
        timeline.frame = NSRect(x: 0, y: 0, width: 900, height: 100)

        let main = NSStackView(views: [playerView, timelineScroll, ctrlRow])
        main.orientation = .vertical; main.spacing = 0
        main.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(main)

        NSLayoutConstraint.activate([
            main.topAnchor.constraint(equalTo: root.topAnchor),
            main.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            main.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            main.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            playerView.heightAnchor.constraint(greaterThanOrEqualToConstant: 300),
            timelineScroll.heightAnchor.constraint(equalToConstant: 100),
        ])

        win.contentView = root
        timeline.onScrub = { [weak self] t in self?.seek(to: t) }
    }

    private func makeBadge(_ text: String, color: NSColor) -> NSView {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        lbl.textColor = color
        lbl.wantsLayer = true
        lbl.layer?.cornerRadius = 4
        lbl.layer?.borderWidth = 1
        lbl.layer?.borderColor = color.withAlphaComponent(0.5).cgColor
        return lbl
    }

    // MARK: - Menu

    private func buildMenu() {
        let bar = NSMenu()

        let appItem = NSMenuItem(); bar.addItem(appItem)
        let appMenu = NSMenu(title: "TakeComparer"); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About Take Comparer", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Take Comparer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileItem = NSMenuItem(); bar.addItem(fileItem)
        let fileMenu = NSMenu(title: "File"); fileItem.submenu = fileMenu
        fileMenu.addItem(withTitle: "Open Video…",          action: #selector(openVideo),    keyEquivalent: "o").target = self
        fileMenu.addItem(withTitle: "Load Reference Markers…", action: #selector(loadRef),   keyEquivalent: "l").target = self
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Save Markers…",        action: #selector(saveMarkers),  keyEquivalent: "s").target = self
        fileMenu.addItem(withTitle: "Clear Markers",        action: #selector(clearMarkers), keyEquivalent: "").target = self

        let pbItem = NSMenuItem(); bar.addItem(pbItem)
        let pbMenu = NSMenu(title: "Playback"); pbItem.submenu = pbMenu
        pbMenu.addItem(withTitle: "Play / Pause", action: #selector(togglePlay), keyEquivalent: " ").target = self

        NSApp.mainMenu = bar
    }

    // MARK: - Key handlers (A / B record)

    private func installKeyHandlers() {
        keyDownMon = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self else { return ev }
            let k = ev.charactersIgnoringModifiers?.lowercased() ?? ""
            if k == "a" || k == "b" {
                if !ev.isARepeat && self.activeKeys[k] == nil {
                    self.activeKeys[k] = self.currentTime
                }
                return nil  // consume repeats too so no beep
            }
            return ev
        }
        keyUpMon = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] ev in
            guard let self else { return ev }
            let k = ev.charactersIgnoringModifiers?.lowercased() ?? ""
            if let startT = self.activeKeys[k] {
                let endT = self.currentTime
                self.activeKeys.removeValue(forKey: k)
                if endT > startT {
                    let m = Marker(key: k, start: startT, end: endT)
                    self.liveMarkers.append(m)
                    self.timeline.liveMarkers = self.liveMarkers
                }
                return nil
            }
            return ev
        }
    }

    // MARK: - File actions

    @objc func openVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video, .quickTimeMovie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.updateDuration() }
    }

    @objc func loadRef() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url) else { return }
        var loaded: [Marker] = []
        if let td = try? JSONDecoder().decode(TimelineData.self, from: data), let evts = td.events {
            loaded = evts
            if let dur = td.duration, dur > 0 { duration = max(duration, dur); timeline.duration = duration }
        } else if let evts = try? JSONDecoder().decode([Marker].self, from: data) {
            loaded = evts
        }
        timeline.refMarkers = loaded
        resizeTimeline()
    }

    @objc func saveMarkers() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "markers.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data = TimelineData(events: liveMarkers, duration: duration)
        if let json = try? JSONEncoder().encode(data) {
            try? json.write(to: url)
        }
    }

    @objc func clearMarkers() {
        liveMarkers = []
        timeline.liveMarkers = []
    }

    private func updateDuration() {
        guard let item = player.currentItem else { return }
        let d = item.asset.duration.seconds
        if d.isFinite && d > 0 {
            duration = max(duration, d)
            durationLabel.stringValue = "/ \(timeStr(d))"
            timeline.duration = duration
            resizeTimeline()
        }
    }

    private func resizeTimeline() {
        let visW = timelineScroll.contentView.bounds.width
        let w = max(CGFloat(duration) * timeline.pxPerSec + 40, visW)
        timeline.frame = NSRect(x: 0, y: 0, width: w, height: timeline.bounds.height)
    }

    // MARK: - Zoom

    @objc func zoomIn()  { applyZoom(timeline.pxPerSec * 1.5) }
    @objc func zoomOut() { applyZoom(timeline.pxPerSec / 1.5) }

    private func applyZoom(_ newPx: CGFloat) {
        let t = currentTime
        timeline.pxPerSec = max(10, min(newPx, 600))
        resizeTimeline()
        // After resizing, re-center on current time
        let px = timeline.xFor(t)
        let visW = timelineScroll.contentView.bounds.width
        let targetX = max(0, px - visW * 0.5)
        timelineScroll.contentView.scroll(to: NSPoint(x: targetX, y: 0))
        timelineScroll.reflectScrolledClipView(timelineScroll.contentView)
        timeline.needsDisplay = true
    }

    // MARK: - Playback

    @objc func togglePlay() {
        player.timeControlStatus == .playing ? player.pause() : player.play()
    }

    func seek(to t: Double) {
        player.seek(to: CMTimeMakeWithSeconds(max(0, min(t, duration)), preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // MARK: - Tick

    private func startTick() {
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0/30, repeats: true) { [weak self] _ in
            guard let self else { return }
            let t = self.currentTime
            self.timeline.currentTime = t
            self.timeline.activeKeys  = self.activeKeys
            self.playPauseBtn.title   = self.player.timeControlStatus == .playing ? "⏸" : "▶"

            // Keep playhead pinned to center while playing
            if self.player.timeControlStatus == .playing {
                let px = self.timeline.xFor(t)
                let visW = self.timelineScroll.contentView.bounds.width
                let targetX = max(0, px - visW * 0.5)
                self.timelineScroll.contentView.scroll(to: NSPoint(x: targetX, y: 0))
                self.timelineScroll.reflectScrolledClipView(self.timelineScroll.contentView)
            }
        }
    }

    private func timeStr(_ t: Double) -> String {
        let s = Int(max(0, t))
        return String(format: "%d:%02d.%02d", s/60, s%60, Int((t - Double(s)) * 100))
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
}

// MARK: - Entry point

class AppDelegate: NSObject, NSApplicationDelegate {
    var wc: MainWindowController?
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        wc = MainWindowController()
        wc?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let delegate = AppDelegate()
let app = NSApplication.shared
app.delegate = delegate
app.run()
