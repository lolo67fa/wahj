//
//  SpaceBackground.swift
//  Wahj
//
//  Created by ghala alshreef on 05/06/1448 AH.
//

import SwiftUI

// الخلفية المشتركة لكل الصفحات
struct SpaceBackground: View {
    // Redraws when the color theme changes (drawn colors follow the theme).
    @Environment(\.wahjColorTheme) private var colorTheme
    var body: some View {
        let _ = colorTheme
        GeometryReader { geometry in
            let sx = geometry.size.width / 402
            let sy = geometry.size.height / 874

            ZStack {
                // نفس البنفسجي المعتمد (داكن) ولون فيقما الفاتح، حسب المظهر
                AppTheme.background

                Canvas { context, _ in
                    let color = AppTheme.orbit

                    // المدارات الكبيرة عند أطراف الشاشة
                    let circles: [CGRect] = [
                        CGRect(x: 174, y: -185, width: 370, height: 370),
                        CGRect(x: 188, y: -171, width: 342, height: 342),
                        CGRect(x: -180, y: 635, width: 380, height: 380),
                        CGRect(x: -163, y: 652, width: 346, height: 346)
                    ]

                    // One scale for both directions keeps them round on every iPhone, and
                    // each stays anchored to its own corner (top-right / bottom-left), so
                    // the same part of the orbit shows on every screen size.
                    let scale = min(sx, sy)
                    for circle in circles {
                        let topRight = circle.minY < 0
                        let width = circle.width * scale
                        let rect = CGRect(
                            x: topRight ? geometry.size.width - (402 - circle.minX) * scale : circle.minX * scale,
                            y: topRight ? circle.minY * scale : geometry.size.height - (874 - circle.minY) * scale,
                            width: width,
                            height: width
                        )

                        context.stroke(
                            Path(ellipseIn: rect),
                            with: .color(color.opacity(0.45)),
                            lineWidth: 1
                        )
                    }

                    // خطوط النجوم على الجانبين
                    let connections: [[CGPoint]] = [
                        [
                            CGPoint(x: 25, y: 168),
                            CGPoint(x: 51, y: 221),
                            CGPoint(x: 25, y: 292)
                        ],
                        [
                            CGPoint(x: 362, y: 189),
                            CGPoint(x: 350, y: 330)
                        ]
                    ]

                    for points in connections {
                        var path = Path()

                        for (index, point) in points.enumerated() {
                            let position = CGPoint(
                                x: point.x * sx,
                                y: point.y * sy
                            )

                            if index == 0 {
                                path.move(to: position)
                            } else {
                                path.addLine(to: position)
                            }
                        }

                        context.stroke(
                            path,
                            with: .color(color.opacity(0.45)),
                            lineWidth: 1
                        )
                    }

                    // نقاط صغيرة موزعة على الخلفية
                    let dots: [CGPoint] = [
                        CGPoint(x: 25, y: 168),
                        CGPoint(x: 51, y: 221),
                        CGPoint(x: 25, y: 292),
                        CGPoint(x: 362, y: 189),
                        CGPoint(x: 350, y: 330),
                        CGPoint(x: 32, y: 590),
                        CGPoint(x: 361, y: 638),
                        CGPoint(x: 23, y: 713),
                        CGPoint(x: 319, y: 763)
                    ]

                    for dot in dots {
                        let rect = CGRect(
                            x: dot.x * sx - 1.5,
                            y: dot.y * sy - 1.5,
                            width: 3,
                            height: 3
                        )

                        context.fill(
                            Path(ellipseIn: rect),
                            with: .color(color.opacity(0.6))
                        )
                    }

                    // لمعات على شكل +
                    let sparkles: [CGPoint] = [
                        CGPoint(x: 40, y: 120),
                        CGPoint(x: 356, y: 290),
                        CGPoint(x: 44, y: 688),
                        CGPoint(x: 318, y: 808)
                    ]

                    for sparkle in sparkles {
                        let x = sparkle.x * sx
                        let y = sparkle.y * sy

                        var path = Path()
                        path.move(to: CGPoint(x: x - 3, y: y))
                        path.addLine(to: CGPoint(x: x + 3, y: y))
                        path.move(to: CGPoint(x: x, y: y - 3))
                        path.addLine(to: CGPoint(x: x, y: y + 3))

                        context.stroke(
                            path,
                            with: .color(color.opacity(0.6)),
                            lineWidth: 1
                        )
                    }
                }
            }
            .clipped()
        }
        // نجمة شهاب صغيرة تمر بين فترة وفترة (Lamis/ShootingStar.swift)
        .overlay { ShootingStar() }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// المدار المحيط بشخصية النجمة. الحلقة المايلة نصها ورا نُجيمة ونصها قدامها،
// فتبان كأنها جوّا المدار، والكوكب يلف حولها (ورا ثم قدام).
// الاستخدام: StarOrbit { AnimatedStar(...) } أو StarOrbit() بدون شخصية.
struct StarOrbit<Center: View>: View {
    // Redraws when the color theme changes (drawn colors follow the theme).
    @Environment(\.wahjColorTheme) private var colorTheme
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @ViewBuilder var center: Center

    private let orbitColor = AppTheme.orbit

    // ثواني اللفة الكاملة: بطيئة وناعمة
    private let planetPeriod = 14.0
    private let ticksPeriod = 60.0

    // الحلقة المايلة
    private let ringWidth: CGFloat = 292
    private let ringHeight: CGFloat = 100
    private let ringTilt = -18.0

    var body: some View {
        let _ = colorTheme
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = reduceMotion
                ? 0
                : timeline.date.timeIntervalSinceReferenceDate
            // نبدأ من مكان الكوكب القديم عشان الشكل الثابت ما يتغير
            let planetAngle = 2.6 + time.truncatingRemainder(dividingBy: planetPeriod)
                / planetPeriod * 2 * .pi
            let ticksAngle = time.truncatingRemainder(dividingBy: ticksPeriod)
                / ticksPeriod * 360

            ZStack {
                backLayer(ticksAngle: ticksAngle, planetAngle: planetAngle)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                center

                frontLayer(planetAngle: planetAngle)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: 310, height: 280)
    }

    // اللي ورا نُجيمة: الدوائر، العلامات اللي تدور، النص الخلفي من الحلقة
    private func backLayer(ticksAngle: Double, planetAngle: Double) -> some View {
        ZStack {
            Circle()
                .stroke(orbitColor.opacity(0.8), lineWidth: 1)
                .frame(width: 248, height: 248)

            Circle()
                .stroke(orbitColor.opacity(0.8), lineWidth: 1)
                .frame(width: 230, height: 230)

            ForEach(0..<12) { index in
                Rectangle()
                    .fill(orbitColor)
                    .frame(width: 1, height: 6)
                    .offset(y: -124)
                    .rotationEffect(.degrees(Double(index) * 30))
            }
            .rotationEffect(.degrees(ticksAngle))

            HalfRing(front: false)
                .stroke(orbitColor.opacity(0.9), lineWidth: 1)
                .frame(width: ringWidth, height: ringHeight)
                .rotationEffect(.degrees(ringTilt))

            if sin(planetAngle) < 0 {
                planet(at: planetAngle)
            }

            Text("+")
                .font(.system(size: 16, weight: .light))
                .foregroundStyle(orbitColor)
                .offset(x: 83, y: -85)

            Text("+")
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(orbitColor)
                .offset(x: -90, y: -105)
        }
    }

    // اللي قدام نُجيمة: النص الأمامي من الحلقة، والكوكب لما يكون قدام
    private func frontLayer(planetAngle: Double) -> some View {
        ZStack {
            HalfRing(front: true)
                .stroke(orbitColor.opacity(0.9), lineWidth: 1)
                .frame(width: ringWidth, height: ringHeight)
                .rotationEffect(.degrees(ringTilt))

            if sin(planetAngle) >= 0 {
                planet(at: planetAngle)
            }
        }
    }

    // الكوكب: أكبر وأوضح شوي لما يكون قدام، عشان يحس بالعمق
    private func planet(at angle: Double) -> some View {
        let depth = (sin(angle) + 1) / 2    // ٠ ورا، ١ قدام

        return Circle()
            .fill(orbitColor)
            .frame(width: 5 + 3 * depth, height: 5 + 3 * depth)
            .opacity(0.6 + 0.4 * depth)
            .offset(
                x: ringWidth / 2 * cos(angle),
                y: ringHeight / 2 * sin(angle)
            )
            .rotationEffect(.degrees(ringTilt))
    }
}

extension StarOrbit where Center == EmptyView {
    init() {
        self.init { EmptyView() }
    }
}

// نص الحلقة: الأمامي (تحت) أو الخلفي (فوق)
private struct HalfRing: Shape {
    let front: Bool

    func path(in rect: CGRect) -> Path {
        Path { path in
            let start = front ? 0.0 : Double.pi
            let steps = 60

            for step in 0...steps {
                let angle = start + Double(step) / Double(steps) * .pi
                let point = CGPoint(
                    x: rect.midX + rect.width / 2 * cos(angle),
                    y: rect.midY + rect.height / 2 * sin(angle)
                )

                if step == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
        }
    }
}
