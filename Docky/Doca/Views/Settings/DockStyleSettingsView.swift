//
//  DockStyleSettingsView.swift
//  Doca
//

import SwiftUI

struct DockStyleSettingsView: View {
    @Bindable private var preferences = DocaPreferences.shared

    var body: some View {
        Form {}
            .formStyle(.grouped)
    }
}
