import SwiftUI

// صف الأيام: يتسحب لورا عشان الأيام اللي راحت، ويفتح على اليوم المختار.
// شكل كل يوم نفسه؛ أسبوع كامل (٧ أيام) يبان في الشاشة.
struct WeekDaysView: View {
    let days: [DailyDashboard]
    @Binding var selectedDayID: String

    private let spacing: CGFloat = 6

    var body: some View {
        GeometryReader { geometry in
            // عرض اليوم محسوب عشان ٧ أيام تعبّي العرض مثل قبل
            let tileWidth = (geometry.size.width - spacing * 6) / 7

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: spacing) {
                        ForEach(days) { day in
                            dayButton(day)
                                .frame(width: tileWidth)
                                .id(day.id)
                        }
                    }
                }
                .onAppear {
                    proxy.scrollTo(selectedDayID, anchor: .center)
                }
            }
        }
        .frame(height: 69)
    }

    private func dayButton(_ day: DailyDashboard) -> some View {
        Button {
            selectedDayID = day.id
        } label: {
            VStack(spacing: 6) {
                Text(day.weekdaySymbol)
                    .font(.system(size: 14, weight: .medium))

                Text(day.dayNumber)
                    .font(.system(size: 16, weight: .bold))
            }
            .foregroundStyle(
                selectedDayID == day.id
                ? AppTheme.points
                : Theme.pink
            )
            .frame(maxWidth: .infinity)
            .frame(height: 65)
            .background(Theme.card.opacity(0.8))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .stroke(
                        selectedDayID == day.id
                        ? AppTheme.points
                        : Theme.border,
                        lineWidth: selectedDayID == day.id ? 2 : 1
                    )
            }
            // مساحة للإطار عشان ما ينقص من فوق وتحت
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.dateText)")
    }
}

#Preview {
    WeekDaysView(
        days: SampleDashboardData.days,
        selectedDayID: .constant(SampleDashboardData.days[0].id)
    )
    .padding()
}
