//
//  ShootingStar.swift
//  Wahj
//
//  Now and then (every 2–4 minutes, at random) one small shooting star crosses the
//  background diagonally with a short glowing trail, then fades out. Nothing else is
//  added to the background. It's drawn only while it flies, never takes touches, and
//  stays off with Reduce Motion.
//

import SwiftUI

struct ShootingStar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // One flight: where it starts and ends (fractions of the screen), and its progress.
    @State private var flight: (start: CGPoint, end: CGPoint)?
    @State private var progress: CGFloat = 0

    private let trailLength: CGFloat = 70

    // Only one shooting star in the whole app at a time (screens can stack backgrounds).
    private static var isFlying = false

    var body: some View {
        GeometryReader { geometry in
            if let flight {
                let size = geometry.size
                let from = CGPoint(x: flight.start.x * size.width, y: flight.start.y * size.height)
                let to = CGPoint(x: flight.end.x * size.width, y: flight.end.y * size.height)
                let angle = Angle(radians: atan2(to.y - from.y, to.x - from.x))

                // The head with its trail behind it: bright at the head, fading away.
                Capsule()
                    .fill(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.85)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: trailLength, height: 2)
                    .shadow(color: .white.opacity(0.7), radius: 3)
                    .rotationEffect(angle, anchor: .trailing)
                    .position(x: from.x + (to.x - from.x) * progress - trailLength / 2,
                              y: from.y + (to.y - from.y) * progress)
                    // Appears, glows across, and fades before the end.
                    .opacity(progress < 0.15 ? Double(progress / 0.15) : Double(max(0, (1 - progress) / 0.4)).clamped)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 120...240)))
                guard !Task.isCancelled else { return }
                await fly()
            }
        }
    }

    private func fly() async {
        guard !Self.isFlying else { return }
        Self.isFlying = true
        defer { Self.isFlying = false }
        // From the upper part of the screen, diagonally down to the other side.
        let leftToRight = Bool.random()
        let startX = leftToRight ? CGFloat.random(in: 0.05...0.4) : CGFloat.random(in: 0.6...0.95)
        let start = CGPoint(x: startX, y: CGFloat.random(in: 0.05...0.3))
        let end = CGPoint(x: start.x + (leftToRight ? 0.45 : -0.45), y: start.y + 0.3)
        progress = 0
        flight = (start, end)
        withAnimation(.easeIn(duration: 1.1)) { progress = 1 }
        try? await Task.sleep(for: .seconds(1.2))
        flight = nil
    }
}

private extension Double {
    var clamped: Double { Swift.min(1, Swift.max(0, self)) }
}

#Preview {
    ZStack {
        SpaceBackground()
        ShootingStar()
    }
}
