//
//  ShootingStar.swift
//  Wahj
//
//  Now and then (every 2–4 minutes, at random) one small meteor crosses the background
//  on a shallow diagonal: a bright, softly glowing head and one smooth, tapered trail that
//  fades as it disappears. Nothing else is added to the background.
//
//  One app-wide clock (MeteorClock) decides when a meteor flies, so changing screens
//  doesn't restart the wait, and only the background on top (the most recently shown
//  one) draws it, so there's never more than one. It's drawn frame by frame only during
//  the ~1.4 s flight (no work in between), never takes touches, and is off with Reduce Motion.
//

import SwiftUI

// When the next meteor flies, and which background shows it.
@Observable
final class MeteorClock {
    static let shared = MeteorClock()

    struct Flight: Equatable {
        let id = UUID()
        let start: Date
        let from: CGPoint          // fractions of the screen
        let to: CGPoint
    }

    private(set) var flight: Flight?
    @ObservationIgnored private var viewers: [UUID] = []
    @ObservationIgnored private var loop: Task<Void, Never>?

    static let duration: TimeInterval = 1.4

    // The background on top (shown last) draws the meteor.
    func isTop(_ id: UUID) -> Bool { viewers.last == id }

    func appear(_ id: UUID) {
        viewers.removeAll { $0 == id }
        viewers.append(id)
        startIfNeeded()
    }

    func disappear(_ id: UUID) {
        viewers.removeAll { $0 == id }
    }

    private func startIfNeeded() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.nextWait()))
                guard let self, !Task.isCancelled else { return }
                guard !self.viewers.isEmpty else { continue }
                self.launch()
                try? await Task.sleep(for: .seconds(Self.duration + 0.2))
                self.flight = nil
            }
        }
    }

    // 2–4 minutes. Debug builds launched with -WahjMeteorDemo fly every 3 seconds (to look at it).
    private static func nextWait() -> Double {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-WahjMeteorDemo") { return 3 }
        #endif
        return Double.random(in: 120...240)
    }

    private func launch() {
        // From the upper area, on a shallow diagonal (about 25–30°), toward the other side.
        let leftToRight = Bool.random()
        let startX = leftToRight ? Double.random(in: 0.0...0.3) : Double.random(in: 0.7...1.0)
        let startY = Double.random(in: 0.06...0.32)
        let dx = leftToRight ? 0.75 : -0.75
        flight = Flight(start: .now,
                        from: CGPoint(x: startX, y: startY),
                        to: CGPoint(x: startX + dx, y: startY + 0.18))
    }
}

struct ShootingStar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var id = UUID()
    private let clock = MeteorClock.shared

    var body: some View {
        Group {
            if !reduceMotion, let flight = clock.flight, clock.isTop(id) {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        draw(flight, at: timeline.date, in: &context, size: size)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { clock.appear(id) }
        .onDisappear { clock.disappear(id) }
    }

    private func draw(_ flight: MeteorClock.Flight, at date: Date,
                      in context: inout GraphicsContext, size: CGSize) {
        let t = min(max(date.timeIntervalSince(flight.start) / MeteorClock.duration, 0), 1)
        guard t < 1 else { return }

        let from = CGPoint(x: flight.from.x * size.width, y: flight.from.y * size.height)
        let to = CGPoint(x: flight.to.x * size.width, y: flight.to.y * size.height)
        // Eases in a little, like a meteor catching light.
        let travel = t * t * (3 - 2 * t)
        let head = CGPoint(x: from.x + (to.x - from.x) * travel, y: from.y + (to.y - from.y) * travel)

        let dx = to.x - from.x, dy = to.y - from.y
        let length = max(sqrt(dx * dx + dy * dy), 1)
        let dir = CGPoint(x: dx / length, y: dy / length)
        let normal = CGPoint(x: -dir.y, y: dir.x)

        // Fades in quickly, then out over the last third; the trail grows then shrinks.
        let alpha = t < 0.12 ? t / 0.12 : (t > 0.65 ? (1 - t) / 0.35 : 1)
        let trail = 110 * min(1, t / 0.35) * (0.6 + 0.4 * alpha)
        let tail = CGPoint(x: head.x - dir.x * trail, y: head.y - dir.y * trail)

        // One smooth tapered trail: widest at the head, a point at the tail.
        let width: CGFloat = 1.6
        var path = Path()
        path.move(to: CGPoint(x: head.x + normal.x * width, y: head.y + normal.y * width))
        path.addLine(to: tail)
        path.addLine(to: CGPoint(x: head.x - normal.x * width, y: head.y - normal.y * width))
        path.closeSubpath()
        let fade = Gradient(colors: [.white.opacity(0), .white.opacity(0.85 * alpha)])
        context.fill(path, with: .linearGradient(fade, startPoint: tail, endPoint: head))

        // The head: a soft glow, then a small bright core.
        var glow = context
        glow.addFilter(.blur(radius: 4))
        glow.fill(Path(ellipseIn: CGRect(x: head.x - 4, y: head.y - 4, width: 8, height: 8)),
                  with: .color(.white.opacity(0.55 * alpha)))
        context.fill(Path(ellipseIn: CGRect(x: head.x - 1.6, y: head.y - 1.6, width: 3.2, height: 3.2)),
                     with: .color(.white.opacity(alpha)))
    }
}

#Preview {
    ZStack {
        SpaceBackground()
    }
}
