//
//  TimeWheelPicker.swift
//  Wahj
//
//  iOS's own wheel time picker (UIDatePicker), with its columns always laid out left to right
//  (hours on the left, minutes on the right) in Arabic as in English. Wahj forces UIKit views
//  to right-to-left in Arabic (see AppLanguage), which put the hours on the right. The picker
//  keeps the app's language for its digits and AM/PM (ص / م), and the selected time is the
//  bound value itself, so what's shown is exactly what's saved.
//

import SwiftUI
import UIKit

struct TimeWheelPicker: UIViewRepresentable {
    @Binding var selection: Date
    var locale: Locale = appLocale

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .wheels
        picker.semanticContentAttribute = .forceLeftToRight
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        picker.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.parent = self
        picker.locale = locale
        picker.semanticContentAttribute = .forceLeftToRight
        if picker.date != selection { picker.setDate(selection, animated: false) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject {
        var parent: TimeWheelPicker
        init(parent: TimeWheelPicker) { self.parent = parent }

        @objc func changed(_ picker: UIDatePicker) {
            parent.selection = picker.date
        }
    }
}

#Preview {
    TimeWheelPicker(selection: .constant(.now), locale: Locale(identifier: "ar@numbers=arab"))
}
