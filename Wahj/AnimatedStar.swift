//
//  AnimatedStar.swift
//  Wahj
//
//  Created by ghala alshreef on 07/06/1448 AH.
//

import SwiftUI

struct AnimatedStar: View {
    let imageName: String
    var size: CGFloat = 183

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    var body: some View {
        // تطفو بنعومة مثل رائد فضاء: تنجرف شوي يمين ويسار وفوق وتحت وتميل بخفة،
        // وتبقى دايمًا في نفس المكان تقريبًا (وسط المدار).
        // The float and the glow follow one clock (one 7 s glow breath, the same range as
        // before), so they never fight each other or restart when the screen is redrawn.
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            // 0 … 1 … 0, eased like the previous easeInOut glow
            let glow = reduceMotion ? 0 : 0.5 - 0.5 * cos(time * 2 * .pi / 7)

            star(glow: glow)
                .rotationEffect(.degrees(reduceMotion ? 0 : 4 * sin(time * 0.22 + 0.5)))
                .offset(
                    x: reduceMotion ? 0 : size * 0.035 * sin(time * 0.25),
                    y: reduceMotion ? 0 : size * 0.045 * sin(time * 0.35 + 1.3)
                )
        }
    }

    private func star(glow: Double) -> some View {
        Image(imageName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .background {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.yellow.opacity(0.10 + 0.15 * glow),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: size * 0.65
                        )
                    )
                    .frame(width: size * 1.4, height: size * 1.4)
                    .scaleEffect(0.95 + 0.13 * glow)
            }
            .shadow(
                color: .yellow.opacity(0.15 + 0.30 * glow),
                radius: 8 + 12 * glow
            )
            .scaleEffect(1 + 0.03 * glow)
    }
}
