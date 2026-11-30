//
//  GlassButtonStyle.swift
//  Wahj
//
//  A restrained, theme-tinted glass look for secondary controls only ("Continue without
//  an account", back and close buttons): a light translucent material, a very light tint
//  of the theme's sky color (purple in Purple, navy in Navy) and a fine border. It stays
//  visually below the white Sign in with Apple button, and the text keeps the theme's
//  normal text color for contrast.
//

import SwiftUI

// The glass surface itself, for any shape.
struct WahjGlass<S: Shape>: View {
    let shape: S
    var isPressed = false

    var body: some View {
        shape
            .fill(.ultraThinMaterial)
            .overlay(shape.fill(AppTheme.elevated.opacity(isPressed ? 0.30 : 0.18)))
            .overlay(shape.stroke(AppTheme.text.opacity(0.18), lineWidth: 0.75))
    }
}

// A secondary pill button ("Continue without an account").
struct GlassCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(AppTheme.text)
            .frame(width: 280, height: 50)
            .background(WahjGlass(shape: Capsule(), isPressed: configuration.isPressed))
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// A round icon button (back, close) with the same glass.
struct GlassCircleButtonStyle: ButtonStyle {
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(AppTheme.text)
            .frame(width: size, height: size)
            .background(WahjGlass(shape: Circle(), isPressed: configuration.isPressed))
            .contentShape(Circle())
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

#Preview {
    ZStack {
        SpaceBackground()
        VStack(spacing: 20) {
            Button("المتابعة بدون حساب") {}
                .buttonStyle(GlassCapsuleButtonStyle())
            Button {} label: { Image(systemName: "chevron.backward").font(.headline) }
                .buttonStyle(GlassCircleButtonStyle())
        }
    }
}
