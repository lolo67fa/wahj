import SwiftUI

struct BottomTabBar: View {
    let items: [(title: String, icon: String)] = [
        (String(localized: "الرئيسية"), "tab_home"),
        (String(localized: "عاداتي"), "tab_habits"),
        (String(localized: "نجمتي"), "tab_stars"),
        (String(localized: "أصدقائي"), "tab_friends")
    ]
    @Binding var selected: Int
    
    var body: some View {
        HStack {
            ForEach(items.indices, id: \.self) { i in
                VStack(spacing: 4) {
                    Image(items[i].icon)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 26, height: 26)
                    Text(items[i].title).font(.caption2)
                }
                // التبويب المحدد: خلفية بنفسجي أفتح وأيقونة ونص بالوردي.
                .foregroundStyle(selected == i ? AppTheme.accent : AppTheme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(selected == i ? Theme.tabActive : Color.clear, in: Capsule())
                .accessibilityAddTraits(selected == i ? .isSelected : [])
                .contentShape(Capsule())   // the whole tab is tappable, not only the icon and text
                .onTapGesture { selected = i }
            }
        }
        .padding(6)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
    }
}
