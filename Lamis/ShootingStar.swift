//
//  ShootingStar.swift
//  Wahj
//
//  Now and then (the first 30–60 s after opening, then every 2–4 minutes, at random) one small meteor crosses the background
//  on a shallow diagonal: a bright, softly glowing head and one smooth, tapered trail that
//  fades as it disappears. Nothing else is added to the background.
//
//  One app-wide clock (MeteorClock) decides when a meteor flies, so changing screens
//  doesn't restart the wait, and only the background on top (the most recently shown
//  one) draws it, so there's never more than one. It's drawn frame by frame only during
//  the ~1.8 s flight (no work in between), never takes touches, and is off with Reduce Motion.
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
    @ObservationIgnored private var flights = 0

    static let duration: TimeInterval = 1.8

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
                try? await Task.sleep(for: .seconds(Self.nextWait(first: self?.flights == 0)))
                guard let self, !Task.isCancelled else { return }
                guard !self.viewers.isEmpty else { continue }
                self.launch()
                self.flights += 1
                try? await Task.sleep(for: .seconds(Self.duration + 0.2))
                self.flight = nil
            }
        }
    }

    // The first one 30–60 s after opening, then every 2–4 minutes. Debug builds launched
    // with -WahjMeteorDemo fly every 3 seconds (to look at it).
    private static func nextWait(first: Bool) -> Double {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-WahjMeteorDemo") { return 3 }
        #endif
        return first ? Double.random(in: 30...60) : Double.random(in: 120...240)
    }

    private func launch() {
        // Through the top band of the screen (above the cards, where the headers are
        // transparent), on a shallow diagonal toward the other side. Lower down it would pass
        // behind the opaque cards and mostly not be seen.
        let leftToRight = Bool.random()
        let startX = leftToRight ? Double.random(in: 0.0...0.25) : Double.random(in: 0.75...1.0)
        let startY = Double.random(in: 0.02...0.08)
        let dx = leftToRight ? 0.8 : -0.8
        flight = Flight(start: .now,
                        from: CGPoint(x: startX, y: startY),
                        to: CGPoint(x: startX + dx, y: startY + 0.12))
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
        let trail = 150 * min(1, t / 0.35) * (0.6 + 0.4 * alpha)
        let tail = CGPoint(x: head.x - dir.x * trail, y: head.y - dir.y * trail)

        // One smooth tapered trail: widest at the head, a point at the tail.
        let width: CGFloat = 2.0
        var path = Path()
        path.move(to: CGPoint(x: head.x + normal.x * width, y: head.y + normal.y * width))
        path.addLine(to: tail)
        path.addLine(to: CGPoint(x: head.x - normal.x * width, y: head.y - normal.y * width))
        path.closeSubpath()
        let fade = Gradient(colors: [.white.opacity(0), .white.opacity(0.85 * alpha)])
        context.fill(path, with: .linearGradient(fade, startPoint: tail, endPoint: head))

        // The head: a soft glow, then a small bright core.
        var glow = context
        glow.addFilter(.blur(radius: 5))
        glow.fill(Path(ellipseIn: CGRect(x: head.x - 5, y: head.y - 5, width: 10, height: 10)),
                  with: .color(.white.opacity(0.6 * alpha)))
        context.fill(Path(ellipseIn: CGRect(x: head.x - 2, y: head.y - 2, width: 4, height: 4)),
                     with: .color(.white.opacity(alpha)))
    }
}

#Preview {
    ZStack {
        SpaceBackground()
    }
}
