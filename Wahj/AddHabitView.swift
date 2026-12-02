//
//  AddHabitView.swift
//  Wahj
//
//  Created by ghala alshreef on 07/06/1448 AH.
//

import SwiftUI

// صفحة إضافة/تعديل العادة: تصميم غلا مع وظائف صفحة لميس
// (عدد المرات في اليوم، وضع التعديل، والحفظ في HabitStore المشترك).
struct AddHabitView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(HabitStore.self) private var store

    @AppStorage("selectedStarIndex")
    private var selectedStar = 0

    // بعد أول عادة ينتقل التطبيق من صفحات البداية إلى الصفحات الرئيسية.
    @AppStorage("hasCompletedOnboarding")
    private var hasCompletedOnboarding = false

    // عند تمرير عادة، الصفحة تعدّلها بدل إضافة عادة جديدة.
    private let editing: Habit?

    @State private var habitName: String
    @State private var selectedIcon: String

    // أرقام الأيام بترتيب الأسبوع: السبت = ٠ ... الجمعة = ٦ (مثل HabitStore)
    @State private var selectedDays: Set<Int>

    @State private var reminderEnabled: Bool

    @State private var reminderTime: Date

    @State private var dailyGoal: Int
    @State private var duration: Int
    @State private var showTimePicker = false
    // Tapping the duration opens a wheel (faster than many + / - taps).
    @State private var showDurationPicker = false
    @State private var pendingDuration = 21
    private let durationRange = 1...365
    @State private var showSavedMessage = false
    @State private var errorMessage = ""
    @State private var showError = false

    @FocusState private var nameFocused: Bool

    init(editing: Habit? = nil) {
        self.editing = editing
        _habitName = State(initialValue: editing?.name ?? "")
        _selectedIcon = State(initialValue: editing?.icon ?? "book")
        _selectedDays = State(initialValue: editing?.days ?? Set(0...4))
        _reminderEnabled = State(initialValue: editing?.reminderEnabled ?? true)
        _reminderTime = State(
            initialValue: editing?.reminderTime
                ?? Calendar.current.date(
                    bySettingHour: 20, minute: 30, second: 0, of: .now
                ) ?? .now
        )
        _dailyGoal = State(initialValue: editing?.dailyGoal ?? 1)
        _duration = State(initialValue: editing?.durationDays ?? 21)
    }

    private let pink = AppTheme.accent

    private let surface = AppTheme.field

    private let rowColor = AppTheme.surface

    private let borderColor = AppTheme.border

    private let icons = [
        "book", "waterbottle", "figure.walk", "heart", "clock",
        "figure.run", "dumbbell", "fork.knife", "bed.double", "moon.stars",
        "pencil", "leaf", "pills", "music.note", "hands.sparkles"
    ]

    // أسماء الأيقونات لـ VoiceOver
    private let iconNames = [
        "book": String(localized: "كتاب"), "waterbottle": String(localized: "مويه"),
        "figure.walk": String(localized: "مشي"), "heart": String(localized: "قلب"),
        "clock": String(localized: "ساعة"), "figure.run": String(localized: "جري"),
        "dumbbell": String(localized: "رياضة"), "fork.knife": String(localized: "أكل"),
        "bed.double": String(localized: "نوم"), "moon.stars": String(localized: "ليل"),
        "pencil": String(localized: "كتابة"), "leaf": String(localized: "طبيعة"),
        "pills": String(localized: "دواء"), "music.note": String(localized: "موسيقى"),
        "hands.sparkles": String(localized: "نظافة")
    ]

    private let dayLabels = [String(localized: "س"), String(localized: "ح"), String(localized: "ن"), String(localized: "ث"), String(localized: "ر"), String(localized: "خ"), String(localized: "ج")]

    private let dayNames = [
        String(localized: "السبت"), String(localized: "الأحد"), String(localized: "الاثنين"),
        String(localized: "الثلاثاء"), String(localized: "الأربعاء"), String(localized: "الخميس"), String(localized: "الجمعة")
    ]

    private var canSave: Bool {
        !habitName.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty && !selectedDays.isEmpty
    }

    var body: some View {
        ZStack {
            SpaceBackground()

            VStack(spacing: 24) {
                header

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        nameSection
                        iconSection
                        daysSection

                        reminderSection
                            .padding(.top, 14)

                        dailyGoalSection

                        durationSection
                    }
                    .padding(.top, 10)
                    .padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.interactively)

                Button {
                    saveHabit()
                } label: {
                    Text(editing == nil ? String(localized: "ابدأ رحلتك") : String(localized: "حفظ"))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(
                            AppTheme.background
                        )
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
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.55)
                .padding(.horizontal, 10)
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)
        }
        .foregroundStyle(AppTheme.text)
        .environment(\.layoutDirection, appLayoutDirection)
        .sheet(isPresented: $showTimePicker) {
            timePickerSheet
        }
        .sheet(isPresented: $showDurationPicker) {
            durationPickerSheet
        }
        .toolbar(.hidden, for: .navigationBar)
        .alert("تم حفظ عادتك", isPresented: $showSavedMessage) {
            Button("تمام") {
                hasCompletedOnboarding = true
                dismiss()
            }
        } message: {
            Text("حفظنا اسم العادة وأيامها ومدتها ووقت التذكير.")
        }
        .alert("تعذر الحفظ", isPresented: $showError) {
            Button("تمام", role: .cancel) {}
        } message: {
            Text(errorMessage)
        }
    }

    private var header: some View {
        // زر الرجوع أول شي = على اليمين بالعربي، والسهم يأشر يمين
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(pink)
                    .frame(width: 44, height: 44)
                    .background(WahjGlass(shape: Circle()))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("رجوع")

            Text(editing == nil ? String(localized: "أضف عادة") : String(localized: "تعديل العادة"))
                .font(.system(size: 24, weight: .bold))

            Spacer()
        }
    }

    private var nameSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(String(localized: "اسم العادة"))

            TextField("قراءة ١٠ صفحات", text: $habitName)
                .font(.system(size: 16))
                .multilineTextAlignment(.leading)
                .tint(pink)
                .padding(.horizontal, 18)
                .frame(height: 56)
                .background(
                    surface,
                    in: RoundedRectangle(cornerRadius: 18)
                )
                .focused($nameFocused)
                .submitLabel(.done)
                .onSubmit {
                    nameFocused = false
                }
        }
    }

    private var iconSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(String(localized: "الأيقونة"))

            // صف واحد يتسحب يمين ويسار؛ الأيقونة السادسة تبان نصها عشان يعرف إن فيه أكثر
            ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(icons, id: \.self) { icon in
                    Button {
                        selectedIcon = icon
                    } label: {
                        Image(systemName: icon)
                            .font(.system(size: 22))
                            .foregroundStyle(pink)
                            .frame(width: 60, height: 56)
                            // Selected: a soft tint of the theme's accent (mauve in Purple,
                            // starlight blue in Navy) with a thin outline.
                            .background(
                                selectedIcon == icon ? pink.opacity(0.22) : surface,
                                in: RoundedRectangle(cornerRadius: 18)
                            )
                            .overlay {
                                if selectedIcon == icon {
                                    RoundedRectangle(cornerRadius: 18)
                                        .stroke(pink.opacity(0.55), lineWidth: 1.5)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(iconNames[icon] ?? String(localized: "أيقونة"))
                    .accessibilityAddTraits(
                        selectedIcon == icon ? .isSelected : []
                    )
                }
            }
            }
            // الصف يوصل لطرف الشاشة بدل ما ينقص عند الهامش
            .padding(.horizontal, -22)
            .contentMargins(.horizontal, 22, for: .scrollContent)
        }
    }

    private var daysSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(String(localized: "الأيام"))

            HStack(spacing: 7) {
                ForEach(dayLabels.indices, id: \.self) { index in
                    let day = index
                    let selected = selectedDays.contains(day)

                    Button {
                        if selected {
                            selectedDays.remove(day)
                        } else {
                            selectedDays.insert(day)
                        }
                    } label: {
                        Text(dayLabels[index])
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(
                                selected ? surface : pink
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                selected ? pink : rowColor,
                                in: RoundedRectangle(cornerRadius: 14)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(pink, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(dayNames[index])
                    .accessibilityAddTraits(
                        selected ? .isSelected : []
                    )
                }
            }
        }
    }

    private var reminderSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(String(localized: "وقت التذكير"))

            HStack(spacing: 12) {
                Button {
                    nameFocused = false
                    showTimePicker = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bell")
                            .font(.system(size: 20))
                            .foregroundStyle(pink)

                        Text(
                            reminderTime,
                            format: .dateTime.hour().minute()
                        )
                        .font(.system(size: 15))

                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("اختيار وقت التذكير")

                Toggle("تفعيل التذكير", isOn: $reminderEnabled)
                    .labelsHidden()
                    .tint(pink)
                    .scaleEffect(0.85)
                    .fixedSize()
            }
            .padding(.horizontal, 14)
            .background(
                rowColor,
                in: RoundedRectangle(cornerRadius: 18)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .stroke(borderColor, lineWidth: 1)
            }
        }
    }

    private var dailyGoalSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(String(localized: "عدد المرات في اليوم"))

            HStack {
                Button {
                    dailyGoal = min(dailyGoal + 1, 50)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(surface)
                        .frame(width: 40, height: 40)
                        .background(pink, in: Circle())
                }
                .disabled(dailyGoal == 50)
                .accessibilityLabel("زيادة عدد المرات")

                Spacer()

                Text(timesText(dailyGoal))
                    .font(.system(size: 17, weight: .bold))
                    .monospacedDigit()

                Spacer()

                Button {
                    dailyGoal = max(1, dailyGoal - 1)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 20, weight: .bold))
                        .frame(width: 40, height: 40)
                        .overlay {
                            Circle().stroke(pink, lineWidth: 1)
                        }
                }
                .disabled(dailyGoal == 1)
                .opacity(dailyGoal == 1 ? 0.4 : 1)
                .accessibilityLabel("إنقاص عدد المرات")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(
                rowColor,
                in: RoundedRectangle(cornerRadius: 18)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .stroke(borderColor, lineWidth: 1)
            }
        }
    }

    private var durationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel(String(localized: "المدة (أنت تحددها)"))

            HStack {
                Button {
                    duration = min(duration + 1, durationRange.upperBound)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(surface)
                        .frame(width: 40, height: 40)
                        .background(pink, in: Circle())
                }
                .accessibilityLabel("زيادة المدة يومًا")

                Spacer()

                // Tap the number to pick it on a wheel
                Button {
                    pendingDuration = duration
                    showDurationPicker = true
                } label: {
                    HStack(spacing: 6) {
                        Text(daysText(duration))
                            .font(.system(size: 17, weight: .bold))
                            .monospacedDigit()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "المدة: \(daysText(duration))"))
                .accessibilityHint("اختيار المدة من قائمة")

                Spacer()

                Button {
                    duration = max(durationRange.lowerBound, duration - 1)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 20, weight: .bold))
                        .frame(width: 40, height: 40)
                        .overlay {
                            Circle().stroke(pink, lineWidth: 1)
                        }
                }
                .disabled(duration == 1)
                .opacity(duration == 1 ? 0.4 : 1)
                .accessibilityLabel("تقليل المدة يومًا")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(
                rowColor,
                in: RoundedRectangle(cornerRadius: 18)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .stroke(borderColor, lineWidth: 1)
            }
        }
    }

    // The duration on a wheel, like the reminder time: every valid value (1–365 days).
    private var durationPickerSheet: some View {
        VStack(spacing: 12) {
            Text("المدة")
                .font(.system(size: 20, weight: .bold))
                .padding(.top, 24)

            Picker(String(localized: "المدة"), selection: $pendingDuration) {
                ForEach(Array(durationRange), id: \.self) { days in
                    Text(daysText(days)).tag(days)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)

            Button {
                duration = pendingDuration
                showDurationPicker = false
            } label: {
                Text("تم")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(surface)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(pink, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .presentationDetents([.height(350)])
        .presentationDragIndicator(.visible)
        .presentationBackground(rowColor)
        .environment(\.layoutDirection, appLayoutDirection)
    }

    // Days. Arabic: يوم واحد، يومين، ٣ أيام … ١٠ أيام، then ١١ يوم … English: 1 day, N days.
    private func daysText(_ n: Int) -> String {
        guard appUsesArabic else { return n == 1 ? "1 day" : "\(n) days" }
        switch n {
        case 1: return "يوم واحد"
        case 2: return "يومين"
        case 3...10: return "\(arabicNumber(n)) أيام"
        default: return "\(arabicNumber(n)) يوم"
        }
    }

    private var timePickerSheet: some View {
        VStack(spacing: 12) {
            Text("وقت التذكير")
                .font(.system(size: 20, weight: .bold))
                .padding(.top, 24)

            // Hours on the left and minutes on the right in both languages
            // (Lamis/TimeWheelPicker.swift); digits and ص/م follow the app's language.
            TimeWheelPicker(selection: $reminderTime)
                .frame(maxWidth: .infinity)
                .frame(height: 216)
                .accessibilityLabel(String(localized: "وقت التذكير"))

            Button {
                showTimePicker = false
            } label: {
                Text("تم")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(surface)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(pink, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .presentationDetents([.height(350)])
        .presentationDragIndicator(.visible)
        .presentationBackground(rowColor)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func arabicNumber(_ value: Int) -> String {
        let formatter = NumberFormatter()
        // أرقام عربية بالعربي، وأرقام إنجليزية بالإنجليزي
        formatter.locale = appLocale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    // Times per day. Arabic: مرة واحدة، مرتين، ثلاث مرات … عشر مرات، then ١١ مرة، ٢٠ مرة …
    // (from 11 the noun is singular). English: 1 time, 2 times.
    private func timesText(_ n: Int) -> String {
        guard appUsesArabic else { return n == 1 ? "1 time" : "\(n) times" }
        let words = [1: "مرة واحدة", 2: "مرتين", 3: "ثلاث مرات", 4: "أربع مرات", 5: "خمس مرات",
                     6: "ست مرات", 7: "سبع مرات", 8: "ثماني مرات", 9: "تسع مرات", 10: "عشر مرات"]
        return words[n] ?? "\(arabicNumber(n)) مرة"
    }

    private func saveHabit() {
        guard canSave else { return }
        nameFocused = false

        let name = habitName.trimmingCharacters(in: .whitespacesAndNewlines)

        if var habit = editing {
            // التعديل يحافظ على التقدم ويغيّر الإعدادات فقط.
            habit.name = name
            habit.icon = selectedIcon
            habit.days = selectedDays
            habit.reminderEnabled = reminderEnabled
            habit.reminderTime = reminderTime
            habit.durationDays = duration
            habit.dailyGoal = dailyGoal
            store.update(habit)
            dismiss()
        } else {
            store.add(Habit(
                name: name,
                icon: selectedIcon,
                days: selectedDays,
                reminderEnabled: reminderEnabled,
                reminderTime: reminderTime,
                durationDays: duration,
                dailyGoal: dailyGoal,
                constellationIndex: selectedStar
            ))
            showSavedMessage = true
        }
    }
}

#Preview {
    AddHabitView()
        .environment(HabitStore.preview)
}
