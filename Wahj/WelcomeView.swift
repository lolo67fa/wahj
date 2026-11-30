//
//  WelcomeView.swift
//  Wahj
//
//  Created by ghala alshreef on 07/06/1448 AH.
//

import SwiftUI

struct WelcomeView: View {
    @AppStorage("displayName") private var userName = ""

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @State private var animateStar = false
    @State private var showNextMessage = false
    // صفحة الشرح الحالية: ٠ الترحيب، ١ شرح العادات
    @State private var page = 0
    @State private var showStarSelection = false

    private let pageCount = 2

    private let pink = AppTheme.accent

    private let secondary = AppTheme.textSecondary

    private var isLastPage: Bool {
        page == pageCount - 1
    }

    private var greeting: String {
        userName.isEmpty
        ? String(localized: "أهلًا فيك في وهج")
        : String(localized: "أهلًا \(userName) في وهج")
    }

    var body: some View {
        // الخلفية والأزرار والنقاط ثابتة، والمحتوى بالنص بس هو اللي يتقلب بالسحب
        ZStack {
            SpaceBackground()

            VStack(spacing: 0) {
                HStack {
                    Spacer()

                    Button("تخطي") {
                        showStarSelection = true
                    }
                    .font(.subheadline)
                    .foregroundStyle(secondary)
                    .padding(10)
                    // تختفي في آخر صفحة بدون ما يتحرك شي
                    .opacity(isLastPage ? 0 : 1)
                    .disabled(isLastPage)
                }
                .padding(.horizontal, 28)

                TabView(selection: $page) {
                    welcomeContent
                        .tag(0)

                    HabitIntroView(isActive: page == 1)
                        .tag(1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                pageDots
                    .padding(.vertical, 24)

                Button {
                    if isLastPage {
                        showStarSelection = true
                    } else {
                        withAnimation { page += 1 }
                    }
                } label: {
                    Text(isLastPage ? String(localized: "يلا نبدأ") : String(localized: "التالي"))
                        .font(.headline)
                        .foregroundStyle(
                            AppTheme.background
                        )
                        .contentTransition(.opacity)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(pink, in: Capsule())
                        // الظل تحت الزر فقط، مو على النص
                        .compositingGroup()
                        .shadow(
                            color: AppTheme.accentShadow,
                            radius: 0,
                            y: 5
                        )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 28)
                .animation(.easeInOut(duration: 0.25), value: page)
            }
            .padding(.bottom, 55)
        }
        .environment(\.layoutDirection, appLayoutDirection)
        .sensoryFeedback(.selection, trigger: page)
        .fullScreenCover(isPresented: $showStarSelection) {
            StarSelectionView()
        }
        .task(id: reduceMotion) {
            if reduceMotion {
                animateStar = false
            } else {
                withAnimation(
                    .easeInOut(duration: 2)
                    .repeatForever(autoreverses: true)
                ) {
                    animateStar = true
                }
            }
        }
        .alert("الصفحة التالية", isPresented: $showNextMessage) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text("نربط شاشة المجموعة النجمية بعد تصميمها.")
        }
    }

    private var welcomeContent: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("هلا! أنا نُجيمة")
                        .font(.headline)

                    Text("بساعدك على عاداتك كل يوم")
                        .font(.subheadline)
                }
                .foregroundStyle(secondary)
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )
                .padding(22)
                .background(
                    AppTheme.field,
                    in: RoundedRectangle(cornerRadius: 26)
                )

                // نُجيمة جوّا المدار: الحلقة تمر وراها وقدامها
                StarOrbit {
                    AnimatedStar(imageName: "starWink", size: 210)
                }
                .frame(height: 300)
                .accessibilityLabel("نُجيمة")

                VStack(spacing: 12) {
                    Text(greeting)
                        .font(.title.bold())
                        .foregroundStyle(
                            AppTheme.text
                        )

                    Text("كل يوم التزام يقرّبك من نجمتك")
                        .font(.subheadline)
                        .foregroundStyle(secondary)
                }
                .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    // النقطة الطويلة تمشي مع الصفحة الحالية
    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(0..<pageCount, id: \.self) { index in
                Capsule()
                    .fill(index == page ? pink : pink.opacity(0.25))
                    .frame(width: index == page ? 22 : 8, height: 8)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: page)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("صفحة \(page + 1) من \(pageCount)")
    }
}

#Preview {
    WelcomeView()
}
