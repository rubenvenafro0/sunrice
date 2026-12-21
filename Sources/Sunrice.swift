// Sunrice: a pomodoro timer for macOS, designed by Ruben Venafro (by.erro).
//
// The sun travels along the arc: the left segment is 25 minutes of focus,
// the right segment is a 5-minute break. One focus + one break is a "grain"
// of rice. The grains under the arc say how many cycles run back to back.
//
// Every coordinate below comes from the 325 x 325 Figma frames.

import SwiftUI
import AppKit
import UserNotifications

// The Command Line Tools for macOS 27 turn `@State` into a SwiftUI macro whose
// plugin ships only with Xcode. Using the property wrapper under another name
// keeps the exact same behaviour and builds with the Command Line Tools alone.
typealias ViewState = SwiftUI.State

// MARK: - App

@main
struct SunriceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var model = TimerModel()

    var body: some Scene {
        Window("Sunrice", id: "main") {
            RootView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
        Notifier.setUp()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

// MARK: - Design constants (from Figma)

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

enum D {
    static let size: CGFloat = 325

    // Arc: both segments share this centre.
    static let arcCenter = CGPoint(x: 163.181, y: 217.391)

    // The sun (radius 21) rides at this distance from the centre (start position from frame 18).
    static let sunRadius: CGFloat = 21
    static let sunPath: CGFloat = 125.0
    // Angles in degrees, 180 = left end, 0 = right end. The sun stays inside its segment
    // and never crosses the gap (39.24 to 42.77 degrees).
    static let focusStart: Double = 170.15
    static let focusEnd: Double = 52.62
    static let breakStart: Double = 29.39
    static let breakEnd: Double = 9.85

    // Buttons
    static let playIdle = CGRect(x: 108, y: 188, width: 107, height: 58)
    static let playActive = CGRect(x: 77, y: 189, width: 107, height: 58)
    static let restart = CGRect(x: 191, y: 188, width: 49, height: 58)

    // Grains
    static let grainWidth: CGFloat = 9
    static let grainHeight: CGFloat = 21
    static let grainGap: CGFloat = 2
    static let grainRowCenter = CGPoint(x: 163, y: 295.5)
    static let dragStep: CGFloat = 8
    static let minCycles = 1
    static let maxCycles = 24

    // Title: centred in the window, grows equally on both sides
    // until the pill is 13 pt from each window edge.
    static let titleSideMargin: CGFloat = 13

    /// Everything (timer and launch logo) is drawn this much lower than in the
    /// Figma frames, to sit centred in the window under the macOS 27 title bar.
    static let contentOffsetY: CGFloat = 20
    // Halfway between the window buttons (bottom at y = 23) and the arc top (y = 98),
    // once contentOffsetY is added: (23 + 98) / 2 - 20.
    static let pillCenterY: CGFloat = 40.5
    static let pillHeight: CGFloat = 26
    static let pillPadding: CGFloat = 8
    static var maxTitleWidth: CGFloat { return size - titleSideMargin * 2 - pillPadding * 2 }

    // Time pill shown when hovering the sun (frame 15), relative to the sun centre.
    static let timePillOffset = CGSize(width: 71.05, height: -45.7)
    static let timePillHeight: CGFloat = 37
}

enum Palette {
    static let background = Color(hex: 0xFFFEFD)
    static let focusArc = Gradient(colors: [Color(hex: 0xFFD8BD), Color(hex: 0x462020)])
    static let breakArc = Gradient(stops: [
        Gradient.Stop(color: Color(hex: 0xFFD8BD), location: 0.163462),
        Gradient.Stop(color: Color(hex: 0xFFCC00), location: 0.456731)
    ])
    static let sun = Gradient(colors: [Color(hex: 0xFBE19A), Color(hex: 0xFFBB00)])
    static let play = Gradient(colors: [Color(hex: 0xDBF0C2), Color(hex: 0x50A35B)])
    static let pause = Gradient(colors: [Color(hex: 0xCDEEFA), Color(hex: 0x5F96A3)])
    static let restart = Gradient(colors: [Color(hex: 0xE3DFF3), Color(hex: 0x444E37)])
    static let grainDone = Color(hex: 0xFFD8BD)
    static let grainTodo = Color(hex: 0xEEEEEE)
    static let title = Color(hex: 0x9B6573)
    static let placeholder = Color(hex: 0x9B6573, opacity: 0.45)
    static let pill = Color(hex: 0xEEEEEE)
    static let ring = Color(hex: 0x9B6573)
    static let timeText = Color(hex: 0xA18A8A)
    static let logoGlow = Color(hex: 0xFFE7C8, opacity: 0.98)

    /// Figma drop shadow (spread 74, blur 71.9) of the moving sun, as a radial profile.
    static let sunGlow = Gradient(stops: [
        (0.0000, 0.9848), (0.0714, 0.9807), (0.1429, 0.9672), (0.2143, 0.9398),
        (0.2857, 0.8927), (0.3571, 0.8206), (0.4286, 0.7217), (0.5000, 0.6003),
        (0.5714, 0.4670), (0.6429, 0.3367), (0.7143, 0.2231), (0.7857, 0.1349),
        (0.8571, 0.0741), (0.9286, 0.0368), (1.0000, 0.0000)
    ].map { Gradient.Stop(color: Color(hex: 0xFFF8EF, opacity: $0.1), location: $0.0) })
    static let sunGlowRadius: CGFloat = 21 + 74 + 71.9
}

// MARK: - Paths exported from Figma (SVG path data, absolute frame coordinates)

enum SVGPath {
    /// Parses the absolute commands Figma exports (M, L, H, V, C, Z).
    static func parse(_ d: String, offset: CGPoint = .zero) -> Path {
        var tokens: [String] = []
        var number = ""
        func flush() {
            if !number.isEmpty { tokens.append(number); number = "" }
        }
        for ch in d {
            if ch.isLetter && ch != "e" && ch != "E" {
                flush()
                tokens.append(String(ch))
            } else if ch == " " || ch == "," || ch == "\n" || ch == "\t" {
                flush()
            } else if ch == "-" {
                if let last = number.last, last != "e", last != "E" { flush() }
                number.append(ch)
            } else if ch == "." && number.contains(".") {
                flush()
                number.append(ch)
            } else {
                number.append(ch)
            }
        }
        flush()

        var path = Path()
        var index = 0
        var command = "M"
        var current = CGPoint.zero
        func next() -> CGFloat {
            let value = CGFloat(Double(tokens[index]) ?? 0)
            index += 1
            return value
        }
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            return CGPoint(x: x - offset.x, y: y - offset.y)
        }
        while index < tokens.count {
            if let first = tokens[index].first, first.isLetter {
                command = tokens[index]
                index += 1
                if command == "Z" || command == "z" {
                    path.closeSubpath()
                    continue
                }
            }
            switch command {
            case "M":
                current = point(next(), next())
                path.move(to: current)
                command = "L"
            case "L":
                current = point(next(), next())
                path.addLine(to: current)
            case "H":
                current = CGPoint(x: next() - offset.x, y: current.y)
                path.addLine(to: current)
            case "V":
                current = CGPoint(x: current.x, y: next() - offset.y)
                path.addLine(to: current)
            case "C":
                let c1 = point(next(), next())
                let c2 = point(next(), next())
                current = point(next(), next())
                path.addCurve(to: current, control1: c1, control2: c2)
            default:
                index += 1
            }
        }
        return path
    }
}

enum Art {
    static let focusArc = SVGPath.parse("M163.181 78C199.581 78 232.721 91.9534 257.547 114.802C260.193 117.237 261.516 118.454 262.092 120.122C262.574 121.516 262.581 123.253 262.109 124.65C261.544 126.322 260.126 127.645 257.292 130.291L250.889 136.268C248.026 138.941 246.594 140.277 245.102 140.756C243.694 141.208 242.473 141.229 241.051 140.825C239.543 140.397 237.912 138.974 234.65 136.129C215.56 119.481 190.555 109.391 163.181 109.391C107.052 109.391 60.8769 151.816 55.2557 206.209C54.8106 210.515 54.5881 212.669 53.7782 214.01C53.014 215.275 52.1072 216.093 50.77 216.723C49.3528 217.391 47.3956 217.391 43.4812 217.391H34.9915C31.1 217.391 29.1543 217.391 27.5977 216.55C26.2969 215.848 25.1163 214.57 24.5193 213.217C23.805 211.599 23.9483 209.797 24.2348 206.192C29.9383 134.446 89.968 78.0003 163.181 78Z")

    static let breakArc = SVGPath.parse("M261.774 136.473C264.765 133.681 266.261 132.285 268.049 131.853C269.54 131.493 271.345 131.684 272.727 132.349C274.385 133.146 275.469 134.702 277.636 137.814C291.353 157.505 300.119 180.901 302.129 206.201C302.415 209.8 302.558 211.6 301.844 213.218C301.247 214.571 300.066 215.849 298.765 216.551C297.209 217.391 295.263 217.391 291.372 217.391H282.382C278.468 217.391 276.51 217.391 275.093 216.723C273.756 216.093 272.848 215.274 272.084 214.008C271.274 212.666 271.053 210.514 270.61 206.209C268.802 188.629 262.775 172.298 253.561 158.246C251.346 154.869 250.239 153.18 250.001 151.707C249.776 150.318 249.915 149.161 250.463 147.865C251.043 146.49 252.379 145.243 255.051 142.749L261.774 136.473Z")

    // Icons, relative to their button's top-left corner.
    static let playIcon = SVGPath.parse("M166.788 215.638C167.52 216.089 167.886 216.314 168.011 216.604C168.12 216.857 168.12 217.143 168.011 217.396C167.886 217.686 167.52 217.911 166.788 218.362L160.189 222.426C159.392 222.917 158.994 223.162 158.665 223.134C158.379 223.11 158.117 222.964 157.946 222.733C157.75 222.468 157.75 222 157.75 221.064L157.75 212.936C157.75 212 157.75 211.532 157.946 211.267C158.117 211.036 158.379 210.89 158.665 210.866C158.994 210.838 159.392 211.083 160.189 211.574L166.788 215.638Z", offset: CGPoint(x: 108, y: 188))

    static let pauseIcon: Path = {
        var path = SVGPath.parse("M130.314 222.542C130.314 223.102 130.314 223.382 130.205 223.596C130.109 223.784 129.956 223.937 129.768 224.033C129.554 224.142 129.274 224.142 128.714 224.142L128.257 224.142C127.697 224.142 127.417 224.142 127.203 224.033C127.015 223.937 126.862 223.784 126.766 223.596C126.657 223.382 126.657 223.102 126.657 222.542L126.657 214.428C126.657 213.868 126.657 213.588 126.766 213.375C126.862 213.186 127.015 213.033 127.203 212.937C127.417 212.828 127.697 212.828 128.257 212.828L128.714 212.828C129.274 212.828 129.554 212.828 129.768 212.937C129.956 213.033 130.109 213.186 130.205 213.375C130.314 213.588 130.314 213.868 130.314 214.428L130.314 222.542Z", offset: CGPoint(x: 77, y: 189))
        path.addPath(SVGPath.parse("M136.314 222.542C136.314 223.102 136.314 223.382 136.205 223.596C136.109 223.784 135.956 223.937 135.768 224.033C135.554 224.142 135.274 224.142 134.714 224.142L134.257 224.142C133.697 224.142 133.417 224.142 133.203 224.033C133.015 223.937 132.862 223.784 132.766 223.596C132.657 223.382 132.657 223.102 132.657 222.542L132.657 214.428C132.657 213.868 132.657 213.588 132.766 213.375C132.862 213.186 133.015 213.033 133.203 212.937C133.417 212.828 133.697 212.828 134.257 212.828L134.714 212.828C135.274 212.828 135.554 212.828 135.768 212.937C135.956 213.033 136.109 213.186 136.205 213.375C136.314 213.588 136.314 213.868 136.314 214.428L136.314 222.542Z", offset: CGPoint(x: 77, y: 189)))
        return path
    }()

    static let restartIcon: Path = {
        var path = SVGPath.parse("M213.836 212.59C216.907 211.658 220.153 213.392 221.085 216.463C221.423 217.577 221.408 218.714 221.108 219.756C220.684 221.226 219.688 222.506 218.297 223.26C217.957 223.444 217.595 223.596 217.211 223.713L216.923 223.792C213.939 224.535 210.864 222.814 209.961 219.838C209.801 219.31 210.099 218.752 210.627 218.591C211.156 218.431 211.714 218.729 211.875 219.258C212.467 221.209 214.484 222.338 216.441 221.851L216.63 221.799C216.693 221.78 216.755 221.758 216.816 221.736C216.938 221.692 217.057 221.643 217.172 221.588C217.345 221.506 217.51 221.411 217.665 221.305C217.768 221.235 217.868 221.16 217.962 221.081C218.105 220.962 218.238 220.833 218.361 220.696C218.484 220.559 218.596 220.414 218.697 220.261C218.731 220.21 218.764 220.159 218.795 220.106C218.933 219.875 219.044 219.629 219.131 219.373C219.162 219.282 219.192 219.19 219.216 219.096C219.237 219.016 219.253 218.935 219.269 218.854C219.379 218.27 219.355 217.652 219.17 217.044C219.169 217.04 219.168 217.035 219.166 217.031C218.55 215.024 216.427 213.894 214.416 214.503C213.888 214.664 213.33 214.365 213.169 213.837C213.009 213.308 213.307 212.75 213.836 212.59Z", offset: CGPoint(x: 191, y: 188))
        path.addEllipse(in: CGRect(x: 215.376 - 2.5 - 191, y: 213.75 - 2.5 - 188, width: 5, height: 5))
        return path
    }()
}

/// Draws a fixed path inside a frame whose top-left matches the path's origin.
struct FixedPath: Shape {
    let path: Path
    func path(in rect: CGRect) -> Path {
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

// MARK: - Easing (cubic bezier, like Figma)

struct CubicBezier {
    let x1: Double, y1: Double, x2: Double, y2: Double

    static let easeOut = CubicBezier(x1: 0, y1: 0, x2: 0.58, y2: 1)

    func value(_ t: Double) -> Double {
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        var s = t
        for _ in 0..<8 {
            let error = bx(s) - t
            if abs(error) < 1e-6 { break }
            let slope = dbx(s)
            if abs(slope) < 1e-6 { break }
            s -= error / slope
        }
        if s < 0 || s > 1 || abs(bx(s) - t) > 1e-4 {
            var lo = 0.0
            var hi = 1.0
            s = t
            for _ in 0..<40 {
                if bx(s) < t { lo = s } else { hi = s }
                s = (lo + hi) / 2
            }
        }
        return by(s)
    }

    private func bx(_ s: Double) -> Double {
        let u = 1 - s
        return 3 * u * u * s * x1 + 3 * u * s * s * x2 + s * s * s
    }

    private func by(_ s: Double) -> Double {
        let u = 1 - s
        return 3 * u * u * s * y1 + 3 * u * s * s * y2 + s * s * s
    }

    private func dbx(_ s: Double) -> Double {
        let u = 1 - s
        return 3 * u * u * x1 + 6 * u * s * (x2 - x1) + 3 * s * s * (1 - x2)
    }
}

/// Progress (0...1) of a keyframe track that starts at `start` and lasts `duration` seconds.
func track(_ t: Double, start: Double, duration: Double, _ ease: CubicBezier) -> Double {
    return ease.value((t - start) / duration)
}

// MARK: - Notifications and sounds

final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        return [.banner, .list]
    }
}

enum Notifier {
    static let presenter = NotificationPresenter()

    static func setUp() {
        let center = UNUserNotificationCenter.current()
        center.delegate = presenter
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func schedule(id: String, title: String, body: String, after seconds: TimeInterval) {
        guard seconds >= 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        // No notification sound: the app plays its own sound for each phase.
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: id, content: content, trigger: trigger),
            withCompletionHandler: nil)
    }

    static func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}

/// Plays Resources/Sounds/focus.* and break.* if they exist, otherwise a system sound.
enum Sounds {
    private static var current: NSSound?
    private static let extensions = ["wav", "aiff", "aif", "caf", "m4a", "mp3"]

    static func focus() { play("focus", fallback: "Glass") }
    static func rest() { play("break", fallback: "Purr") }

    private static func play(_ name: String, fallback: String) {
        current?.stop()
        for ext in extensions {
            let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Sounds")
                ?? Bundle.main.url(forResource: name, withExtension: ext)
            if let url = url, let sound = NSSound(contentsOf: url, byReference: true) {
                current = sound
                sound.play()
                return
            }
        }
        current = NSSound(named: NSSound.Name(fallback))
        current?.play()
    }
}

// MARK: - Timer logic

final class TimerModel: ObservableObject {
    enum Status { case idle, running, paused }
    enum Phase { case focus, rest }

    static let focusLength: TimeInterval = 25 * 60
    static let breakLength: TimeInterval = 5 * 60

    static let placeholders = [
        "late night coding...", "plank workout...", "deep work session...",
        "reading a chapter...", "inbox zero...", "studying for the exam...",
        "writing the first draft...", "sketching new ideas...", "practicing guitar...",
        "tidying up the desk..."
    ]

    @Published private(set) var status: Status = .idle
    @Published private(set) var phase: Phase = .focus
    @Published private(set) var cycleIndex = 0      // cycle in progress, from 0
    @Published private(set) var completed = 0       // filled grains
    @Published private(set) var cycles: Int
    @Published private(set) var now = Date()
    @Published private(set) var sunKey = 0          // changes every time the sun "teleports"
    @Published var title = ""                       // not saved between launches
    let placeholder: String

    private var phaseEnd = Date()
    private var pausedRemaining: TimeInterval = 0
    private var ticker: Timer?
    private var activity: NSObjectProtocol?
    private let defaults = UserDefaults.standard

    private static let cyclesKey = "cycles"
    private static let placeholderKey = "placeholderIndex"
    private static let teleport = Animation.easeInOut(duration: 0.4)

    init() {
        let store = UserDefaults.standard
        store.register(defaults: [TimerModel.cyclesKey: 8, TimerModel.placeholderKey: 0])
        let saved = store.integer(forKey: TimerModel.cyclesKey)
        _cycles = Published(initialValue: min(D.maxCycles, max(D.minCycles, saved)))

        // A different suggestion at every launch.
        let list = TimerModel.placeholders
        let index = store.integer(forKey: TimerModel.placeholderKey)
        placeholder = list[((index % list.count) + list.count) % list.count]
        store.set((index + 1) % list.count, forKey: TimerModel.placeholderKey)

        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    // State
    var isRunning: Bool { return status == .running }
    var isActive: Bool { return status != .idle }

    var phaseLength: TimeInterval {
        return phase == .focus ? TimerModel.focusLength : TimerModel.breakLength
    }

    var remaining: TimeInterval {
        switch status {
        case .idle: return TimerModel.focusLength
        case .paused: return pausedRemaining
        case .running: return max(0, phaseEnd.timeIntervalSince(now))
        }
    }

    var progress: Double {
        return min(1, max(0, 1 - remaining / phaseLength))
    }

    var sunAngle: Double {
        guard isActive else { return D.focusStart }
        if phase == .focus { return D.focusStart + (D.focusEnd - D.focusStart) * progress }
        return D.breakStart + (D.breakEnd - D.breakStart) * progress
    }

    var sunCenter: CGPoint {
        let a = sunAngle * Double.pi / 180
        return CGPoint(x: D.arcCenter.x + D.sunPath * CGFloat(cos(a)),
                       y: D.arcCenter.y - D.sunPath * CGFloat(sin(a)))
    }

    var timeLeft: String {
        let total = max(0, Int((remaining - 0.001).rounded(.up)))
        return String(format: "%02ld:%02ld left", total / 60, total % 60)
    }

    /// Fewest grains allowed right now: never fewer than the cycles already done or running.
    var minimumCycles: Int {
        return isActive ? max(D.minCycles, cycleIndex + 1) : D.minCycles
    }

    // Actions
    func playPause() {
        switch status {
        case .idle:
            cycleIndex = 0
            completed = 0
            phase = .focus
            now = Date()
            phaseEnd = now.addingTimeInterval(TimerModel.focusLength)
            status = .running
            keepAwake(true)
            scheduleNotifications()
        case .running:
            pausedRemaining = max(0, phaseEnd.timeIntervalSinceNow)
            status = .paused
            keepAwake(false)
            Notifier.cancelAll()
        case .paused:
            now = Date()
            phaseEnd = now.addingTimeInterval(pausedRemaining)
            status = .running
            keepAwake(true)
            scheduleNotifications()
        }
    }

    /// Short click on Restart: only the current cycle starts over.
    func restartCycle() {
        guard isActive else { return }
        withAnimation(TimerModel.teleport) {
            phase = .focus
            sunKey += 1
            if status == .running {
                now = Date()
                phaseEnd = now.addingTimeInterval(TimerModel.focusLength)
            } else {
                pausedRemaining = TimerModel.focusLength
            }
        }
        if status == .running { scheduleNotifications() }
    }

    /// Restart held for 3 seconds: back to the first grain.
    func restartAll() {
        guard isActive else { return }
        withAnimation(.easeOut(duration: 0.3)) {
            completed = 0
            cycleIndex = 0
        }
        restartCycle()
    }

    func setCycles(_ value: Int) {
        let clamped = min(D.maxCycles, max(minimumCycles, value))
        guard clamped != cycles else { return }
        cycles = clamped
        defaults.set(clamped, forKey: TimerModel.cyclesKey)
        if status == .running { scheduleNotifications() }
    }

    // Clock
    private func tick() {
        guard status == .running else { return }
        now = Date()
        while status == .running && now >= phaseEnd {
            advance()
        }
    }

    private func advance() {
        if phase == .focus {
            withAnimation(TimerModel.teleport) {
                phase = .rest
                sunKey += 1
            }
            phaseEnd = phaseEnd.addingTimeInterval(TimerModel.breakLength)
            Sounds.rest()
        } else if cycleIndex + 1 >= cycles {
            // Last break is over: grains empty out, the timer stops, the count stays.
            withAnimation(TimerModel.teleport) {
                completed = 0
                cycleIndex = 0
                phase = .focus
                status = .idle
                sunKey += 1
            }
            keepAwake(false)
            Sounds.focus()
        } else {
            withAnimation(TimerModel.teleport) {
                completed = cycleIndex + 1
                cycleIndex += 1
                phase = .focus
                sunKey += 1
            }
            phaseEnd = phaseEnd.addingTimeInterval(TimerModel.focusLength)
            Sounds.focus()
        }
    }

    private func scheduleNotifications() {
        Notifier.cancelAll()
        guard status == .running else { return }
        let name = title.trimmingCharacters(in: .whitespaces)
        let prefix = name.isEmpty ? "" : name + " \u{00B7} "
        var at = phaseEnd.timeIntervalSinceNow
        var stepPhase = phase
        var index = cycleIndex
        var count = 0
        while count < 60 {
            if stepPhase == .focus {
                Notifier.schedule(id: "sunrice.\(count)", title: "Break time \u{2600}\u{FE0F}",
                                  body: prefix + "5 minutes off. Grain \(index + 1) of \(cycles) almost done.",
                                  after: at)
                stepPhase = .rest
                at += TimerModel.breakLength
            } else if index + 1 >= cycles {
                Notifier.schedule(id: "sunrice.\(count)", title: "All grains done \u{1F33E}",
                                  body: prefix + "\(cycles) of \(cycles) grains. Nice work.", after: at)
                break
            } else {
                index += 1
                Notifier.schedule(id: "sunrice.\(count)", title: "Focus time \u{1F305}",
                                  body: prefix + "Grain \(index + 1) of \(cycles).", after: at)
                stepPhase = .focus
                at += TimerModel.focusLength
            }
            count += 1
        }
    }

    private func keepAwake(_ on: Bool) {
        if on {
            if activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(
                    options: .userInitiatedAllowingIdleSystemSleep, reason: "Sunrice timer running")
            }
        } else if let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }
}

// MARK: - Root: logo first, then the timer

struct RootView: View {
    @ObservedObject var model: TimerModel
    @ViewState private var showMain = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Palette.background
            // The timer is built right away, hidden, while the logo plays.
            MainView(model: model)
                .offset(y: D.contentOffsetY)
                .opacity(showMain ? 1 : 0)
                .allowsHitTesting(showMain)
            if !showMain {
                LogoView {
                    withAnimation(.easeInOut(duration: 0.45)) { showMain = true }
                }
                .offset(y: D.contentOffsetY)
                .transition(.opacity)
            }
        }
        .frame(width: D.size, height: D.size)
        .ignoresSafeArea()
        .background(WindowConfigurator())
        .preferredColorScheme(.light)
    }
}

/// Fixed-size window: no resizing, no zoom, no full screen.
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { return ConfiguratorView() }
    func updateNSView(_ nsView: NSView, context: Context) { }

    final class ConfiguratorView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window = window else { return }
            window.styleMask.remove(.resizable)
            window.collectionBehavior.insert(.fullScreenNone)
            window.standardWindowButton(.zoomButton)?.isEnabled = false
            window.backgroundColor = NSColor(srgbRed: 1, green: 254.0 / 255, blue: 253.0 / 255, alpha: 1)
            // On macOS 27 the SwiftUI content view sits above the titlebar and its
            // opaque background hides the close/minimise/zoom dots: bring them back on top.
            raiseTitlebar(of: window)
            DispatchQueue.main.async { [weak window] in
                if let window = window { self.raiseTitlebar(of: window) }
            }
        }

        private func raiseTitlebar(of window: NSWindow) {
            guard let container = window.standardWindowButton(.closeButton)?.superview?.superview,
                  let frameView = container.superview,
                  frameView.subviews.last !== container else { return }
            frameView.addSubview(container, positioned: .above, relativeTo: nil)
        }
    }
}

// MARK: - Logo animation (Figma frame 19, 2 s timeline)

struct LogoView: View {
    let onFinish: () -> Void
    @ViewState private var start = Date()

    var body: some View {
        TimelineView(.animation) { context in
            LogoFrame(t: context.date.timeIntervalSince(start))
        }
        .background(Palette.background)
        .onAppear {
            start = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { onFinish() }
        }
    }
}

/// One frame of the logo animation at time `t` (seconds from launch).
struct LogoFrame: View {
    let t: Double

    private static let glowMove = CubicBezier(x1: 0.7860655, y1: 0.1960870, x2: 0.1043238, y2: 0.9940396)
    private static let sunMove = CubicBezier(x1: 0.7937433, y1: 0.0783944, x2: 0.1080617, y2: 1.0069706)
    private static let letterMove = CubicBezier(x1: 0, y1: 0, x2: 0.4031519, y2: 1.0020878)
    private static let letters = Array("Sunrice")

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Glow: slides up 200 pt in 1.12 s, fades in from 0.45 s.
            Circle()
                .fill(Palette.logoGlow)
                .frame(width: 187, height: 187)
                .blur(radius: 26)
                .opacity(track(t, start: 0.446111, duration: 0.5, .easeOut))
                .position(x: 162.5, y: 162.5 + 200 * (1 - track(t, start: 0, duration: 1.122755, LogoFrame.glowMove)))

            // Sun: slides up 196 pt in 1.12 s.
            Circle()
                .fill(LinearGradient(gradient: Palette.sun,
                                     startPoint: UnitPoint(x: 0.5, y: 0),
                                     endPoint: UnitPoint(x: 1.2167, y: 1.3583)))
                .frame(width: 68, height: 68)
                .position(x: 163, y: 163 + 196 * (1 - track(t, start: 0, duration: 1.122755, LogoFrame.sunMove)))

            // "Sunrice": over the sun, centred on it (as in Animazione.mp4); letters rise
            // 40 pt from the centre outwards, fading in from 0.66 s.
            HStack(spacing: -0.8) {
                ForEach(0..<LogoFrame.letters.count, id: \.self) { i in
                    Text(String(LogoFrame.letters[i]))
                        .font(.system(size: 35, weight: .bold))
                        .foregroundColor(.black)
                        .offset(y: 40 * (1 - letterProgress(i, t)))
                }
            }
            .fixedSize()
            .opacity(track(t, start: 0.66261, duration: 0.5, .easeOut))
            .position(x: 163, y: 162)
        }
        .frame(width: D.size, height: D.size)
    }

    /// Text stagger: centre-out order, 88% overlap, 1.146 s in total starting at 0.123 s.
    private func letterProgress(_ i: Int, _ t: Double) -> Double {
        let count = LogoFrame.letters.count
        let center = Double(count - 1) / 2
        let order = abs(Double(i) - center).rounded(.up)
        let groups = center.rounded(.up)
        let overlapStep = 0.12 * groups
        let perLetter = 1.146281 / (overlapStep + 1)
        let start = 0.123125 + order * perLetter * 0.12
        return track(t, start: start, duration: perLetter, LogoFrame.letterMove)
    }
}

// MARK: - Main timer view

struct MainView: View {
    @ObservedObject var model: TimerModel
    @FocusState private var titleFocused: Bool
    @ViewState private var editingTitle = false
    @ViewState private var hoveringSun = false

    private static let buttonSpring = Animation.spring(response: 0.45, dampingFraction: 0.62)

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Clicking anywhere empty ends title editing.
            Palette.background
                .padding(.top, -D.contentOffsetY)
                .padding(.bottom, -D.contentOffsetY * 2)
                .contentShape(Rectangle())
                .onTapGesture { titleFocused = false }

            ArcView()
                .allowsHitTesting(false)

            SunView()
                .position(model.sunCenter)
                .id(model.sunKey)
                .transition(.opacity)
                .allowsHitTesting(false)

            // Invisible hover target on the sun.
            Circle()
                .fill(Color.white.opacity(0.001))
                .frame(width: D.sunRadius * 2, height: D.sunRadius * 2)
                .onHover { inside in
                    withAnimation(.easeOut(duration: 0.3)) { hoveringSun = inside }
                }
                .position(model.sunCenter)

            buttons

            GrainsView(model: model)

            TitleView(model: model, editing: $editingTitle, focus: $titleFocused)

            if hoveringSun {
                TimePill(text: model.timeLeft)
                    .position(timePillCenter)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: D.size, height: D.size)
    }

    private var buttons: some View {
        let main = model.isActive ? D.playActive : D.playIdle
        return ZStack(alignment: .topLeading) {
            Button {
                withAnimation(MainView.buttonSpring) { model.playPause() }
            } label: {
                MainButtonFace(running: model.isRunning)
            }
            .buttonStyle(BounceStyle())
            .keyboardShortcut(editingTitle ? nil : KeyboardShortcut(.space, modifiers: []))
            .help(model.isRunning ? "Pause (Space)" : "Start (Space)")
            .position(x: main.midX, y: main.midY)

            if model.isActive {
                RestartButton(onTap: { model.restartCycle() },
                              onHold: { model.restartAll() })
                    .position(x: D.restart.midX, y: D.restart.midY)
                    .transition(.asymmetric(
                        insertion: .offset(x: -44).combined(with: .opacity),
                        removal: .offset(x: -44).combined(with: .opacity)))
            }
        }
        .frame(width: D.size, height: D.size, alignment: .topLeading)
        .animation(MainView.buttonSpring, value: model.isActive)
    }

    private var timePillCenter: CGPoint {
        let sun = model.sunCenter
        let halfWidth: CGFloat = 62
        let x = min(D.size - 8 - halfWidth, max(8 + halfWidth, sun.x + D.timePillOffset.width))
        let y = max(8 + D.timePillHeight / 2, sun.y + D.timePillOffset.height)
        return CGPoint(x: x, y: y)
    }
}

struct ArcView: View {
    var body: some View {
        Canvas { ctx, _ in
            ctx.fill(Art.focusArc, with: .linearGradient(
                Palette.focusArc,
                startPoint: CGPoint(x: 163.181, y: 78),
                endPoint: CGPoint(x: 116.056, y: 435.763)))
            ctx.fill(Art.breakArc, with: .linearGradient(
                Palette.breakArc,
                startPoint: CGPoint(x: 170.578, y: 83.0145),
                endPoint: CGPoint(x: 307.346, y: 487.109)))
        }
        .frame(width: D.size, height: D.size)
    }
}

struct SunView: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(gradient: Palette.sunGlow, center: .center,
                                     startRadius: 0, endRadius: Palette.sunGlowRadius))
                .frame(width: Palette.sunGlowRadius * 2, height: Palette.sunGlowRadius * 2)
            Circle()
                .fill(LinearGradient(gradient: Palette.sun,
                                     startPoint: UnitPoint(x: 0.5, y: 0),
                                     endPoint: UnitPoint(x: 1.2167, y: 1.3583)))
                .frame(width: D.sunRadius * 2, height: D.sunRadius * 2)
        }
    }
}

// MARK: - Buttons

/// Press: shrinks a little and springs back.
struct BounceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

struct MainButtonFace: View {
    let running: Bool

    var body: some View {
        ZStack {
            // Play (green), from Figma: gradient handles relative to the 107 x 58 pill.
            Capsule()
                .fill(LinearGradient(gradient: Palette.play,
                                     startPoint: UnitPoint(x: 0.5725, y: -0.2790),
                                     endPoint: UnitPoint(x: 1.1832, y: 2.1741)))
                .opacity(running ? 0 : 1)
            // Pause (blue) with the 9% white veil.
            ZStack {
                Capsule()
                    .fill(LinearGradient(gradient: Palette.pause,
                                         startPoint: UnitPoint(x: 0.4019, y: -0.1552),
                                         endPoint: UnitPoint(x: 1.0687, y: 1.1843)))
                Capsule().fill(Color.white.opacity(0.09))
            }
            .opacity(running ? 1 : 0)

            if running {
                FixedPath(path: Art.pauseIcon).fill(Color.white)
            } else {
                FixedPath(path: Art.playIcon).fill(Color.white)
            }
        }
        .frame(width: D.playIdle.width, height: D.playIdle.height)
        .contentShape(Capsule())
        .animation(.easeOut(duration: 0.2), value: running)
    }
}

/// Click (under 200 ms): restart the current grain.
/// Hold: a 3 pt ring closes in 3 s, then everything goes back to the first grain.
/// Releasing early rewinds the ring.
struct RestartButton: View {
    let onTap: () -> Void
    let onHold: () -> Void

    @ViewState private var pressed = false
    @ViewState private var ring: CGFloat = 0
    @ViewState private var pressStart: Date?
    @ViewState private var holdWork: DispatchWorkItem?
    @ViewState private var doneWork: DispatchWorkItem?
    @ViewState private var fired = false

    var body: some View {
        ZStack {
            Capsule()
                .fill(LinearGradient(gradient: Palette.restart,
                                     startPoint: UnitPoint(x: 0.2377, y: 0.2421),
                                     endPoint: UnitPoint(x: 2.1010, y: 1.4793)))
            FixedPath(path: Art.restartIcon).fill(Color.white)
            Capsule()
                .inset(by: 1.5)
                .trim(from: 0, to: ring)
                .stroke(Palette.ring, style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .frame(width: D.restart.width, height: D.restart.height)
        .contentShape(Capsule())
        .scaleEffect(pressed ? 0.92 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.5), value: pressed)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in begin() }
                .onEnded { _ in end() }
        )
        .help("Restart this grain. Hold to start over from the first one.")
    }

    private func begin() {
        guard pressStart == nil else { return }
        pressStart = Date()
        pressed = true
        fired = false
        let hold = DispatchWorkItem {
            withAnimation(.linear(duration: 3)) { ring = 1 }
        }
        let done = DispatchWorkItem {
            fired = true
            onHold()
            withAnimation(.easeOut(duration: 0.35).delay(0.15)) { ring = 0 }
        }
        holdWork = hold
        doneWork = done
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: hold)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: done)
    }

    private func end() {
        guard let started = pressStart else { return }
        pressStart = nil
        pressed = false
        holdWork?.cancel()
        if fired { return }
        doneWork?.cancel()
        if Date().timeIntervalSince(started) < 0.2 {
            onTap()
        } else {
            withAnimation(.easeOut(duration: 0.35)) { ring = 0 }
        }
    }
}

// MARK: - Grains

struct GrainsView: View {
    @ObservedObject var model: TimerModel
    @ViewState private var dragStart: Int?
    @ViewState private var cursorPushed = false

    var body: some View {
        HStack(spacing: D.grainGap) {
            ForEach(0..<model.cycles, id: \.self) { i in
                Capsule()
                    .fill(i < model.completed ? Palette.grainDone : Palette.grainTodo)
                    .frame(width: D.grainWidth, height: D.grainHeight)
            }
        }
        .frame(minWidth: 120)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside && !cursorPushed {
                NSCursor.resizeLeftRight.push()
                cursorPushed = true
            } else if !inside && cursorPushed {
                NSCursor.pop()
                cursorPushed = false
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if dragStart == nil { dragStart = model.cycles }
                    let steps = Int((value.translation.width / D.dragStep).rounded(.towardZero))
                    model.setCycles((dragStart ?? model.cycles) + steps)
                }
                .onEnded { _ in dragStart = nil }
        )
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: model.cycles)
        .animation(.easeOut(duration: 0.3), value: model.completed)
        .position(D.grainRowCenter)
        .help("Drag left or right to change the number of grains")
    }
}

// MARK: - Title

enum Measure {
    static func width(_ text: String, _ weight: NSFont.Weight) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 16, weight: weight)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

struct TitleView: View {
    @ObservedObject var model: TimerModel
    @Binding var editing: Bool
    var focus: FocusState<Bool>.Binding
    @ViewState private var draft = ""
    @ViewState private var lastValid = ""

    var body: some View {
        let shown = editing ? draft : model.title
        let empty = shown.isEmpty
        let textWidth = empty
            ? Measure.width(model.placeholder, .semibold)
            : Measure.width(shown, .bold)
        let contentWidth = min(D.maxTitleWidth, textWidth) + (editing ? 2 : 0)

        ZStack(alignment: .center) {
            if empty {
                Text(model.placeholder)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Palette.placeholder)
                    .lineLimit(1)
                    .fixedSize()
            }
            if editing {
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Palette.title)
                    .multilineTextAlignment(.center)
                    .focused(focus)
                    .onSubmit { commit() }
                    .onExitCommand { commit() }
                    .onChange(of: draft) { value in limit(value) }
            } else if !empty {
                Text(model.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Palette.title)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(width: contentWidth, alignment: .center)
        .padding(.horizontal, D.pillPadding)
        .frame(height: D.pillHeight)
        .background(Capsule().fill(Palette.pill).opacity(editing ? 1 : 0))
        .contentShape(Capsule())
        .simultaneousGesture(TapGesture().onEnded { if !editing { beginEditing() } })
        .onChange(of: focus.wrappedValue) { focused in
            if !focused && editing { commit() }
        }
        .animation(.easeOut(duration: 0.15), value: editing)
        .position(x: D.size / 2, y: D.pillCenterY)
    }

    private func beginEditing() {
        draft = model.title
        lastValid = draft
        editing = true
        DispatchQueue.main.async { focus.wrappedValue = true }
    }

    /// Enter and Esc both save.
    private func commit() {
        model.title = draft.trimmingCharacters(in: .whitespaces)
        editing = false
        focus.wrappedValue = false
    }

    /// One line only, and the pill must stay clear of the window buttons.
    private func limit(_ value: String) {
        let clean = value.replacingOccurrences(of: "\n", with: " ")
        if Measure.width(clean, .bold) > D.maxTitleWidth {
            draft = lastValid
        } else {
            if clean != value { draft = clean }
            lastValid = clean
        }
    }
}

// MARK: - Time pill (liquid glass on macOS 26+, blurred material before)

struct TimePill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 16, weight: .bold).monospacedDigit())
            .foregroundColor(Palette.timeText)
            .padding(.horizontal, 16)
            .frame(height: D.timePillHeight)
            .modifier(GlassPill())
    }
}

struct GlassPill: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .background(Capsule().fill(Color(hex: 0xE9E9E9, opacity: 0.2)))
                .glassEffect(.regular, in: Capsule())
        } else {
            content.background(Capsule().fill(.ultraThinMaterial))
        }
        #else
        content.background(Capsule().fill(.ultraThinMaterial))
        #endif
    }
}
