//
//  DockLayoutSettingsView.swift
//  Doca
//

import SwiftUI

struct DockLayoutSettingsView: View {
    @Bindable private var preferences = DocaPreferences.shared

    var body: some View {
        Form {}
            .formStyle(.grouped)
    }
}
