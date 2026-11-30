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

    @State private var glowing = false

    var body: some View {
        // تطفو بنعومة مثل رائد فضاء: تنجرف شوي يمين ويسار وفوق وتحت وتميل بخفة،
        // وتبقى دايمًا في نفس المكان تقريبًا (وسط المدار).
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate

            star
                .rotationEffect(.degrees(reduceMotion ? 0 : 4 * sin(time * 0.22 + 0.5)))
                .offset(
                    x: reduceMotion ? 0 : size * 0.035 * sin(time * 0.25),
                    y: reduceMotion ? 0 : size * 0.045 * sin(time * 0.35 + 1.3)
                )
        }
    }

    private var star: some View {
        Image(imageName)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .background {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.yellow.opacity(glowing ? 0.25 : 0.10),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: size * 0.65
                        )
                    )
                    .frame(width: size * 1.4, height: size * 1.4)
                    .scaleEffect(glowing ? 1.08 : 0.95)
            }
            .shadow(
                color: .yellow.opacity(glowing ? 0.45 : 0.15),
                radius: glowing ? 20 : 8
            )
            .scaleEffect(glowing ? 1.03 : 1)
            .animation(
                reduceMotion
                ? nil
                : .easeInOut(duration: 3.5)
                    .repeatForever(autoreverses: true),
                value: glowing
            )
            .onAppear {
                glowing = !reduceMotion
            }
            .onChange(of: reduceMotion) { _, newValue in
                glowing = !newValue
            }
    }
}
