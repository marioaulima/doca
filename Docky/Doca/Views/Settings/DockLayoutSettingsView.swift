//
//  DockLayoutSettingsView.swift
//  Doca
//

import SwiftUI

struct DockLayoutSettingsView: View {
    @Bindable var doca = DocaPreferences.shared
    @Bindable private var preferences = DockyPreferences.shared
    private let dockSettings = DockSettingsService.shared

    var body: some View {
        Form {
            Section {
                scenarioPicker
            } header: {
                Text("Where the dock goes")
            }

            Section {
                DescribedToggle(
                    title: "Replace the macOS Dock",
                    detail: "Keeps Apple's Dock out of the way while Doca is running. It comes back when you turn this off or quit Doca.",
                    isOn: $preferences.hidesSystemDock
                )
                DescribedToggle(
                    title: "Hide until the pointer reaches the edge",
                    detail: doca.isFloating
                        ? "A floating dock has no edge to hide behind, so it always stays visible."
                        : "The dock slides away and returns when you push the pointer against its edge.",
                    isOn: $preferences.autohidesWindow
                )
                .disabled(doca.isFloating)
            }

            if doca.isFloating {
                floatingSection
            } else {
                dockedSection
            }

            Section {
                Picker(selection: displayChoice) {
                    ForEach(DisplayChoice.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                } label: {
                    Text("Show the dock on")
                    Text(displayChoice.wrappedValue.detail)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Scenarios

    private var scenario: DockScenario {
        doca.isFloating ? .floating : DockScenario(edge: edge)
    }

    private var edge: DockEdge {
        preferences.windowPosition.resolved(systemOrientation: dockSettings.orientation)
    }

    private func select(_ scenario: DockScenario) {
        // The edge first, so the dock does not visit the old one on the way.
        if let position = scenario.windowPosition {
            preferences.windowPosition = position
        }
        doca.isFloating = scenario == .floating
    }

    private var scenarioPicker: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10, alignment: .top)], spacing: 14) {
            ForEach(DockScenario.allCases) { option in
                ScenarioCard(
                    scenario: option,
                    isSelected: option == scenario,
                    isVerticalFloating: edge.isVertical
                ) {
                    select(option)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dock position")
    }

    // MARK: Docked

    private var fillsEdge: Bool {
        preferences.effectiveWindowAxisSizing == .fullAxis
    }

    private var dockedSection: some View {
        Section {
            Picker(selection: $doca.dockAlignment) {
                ForEach(DockAlignment.allCases) { alignment in
                    Text(alignment.title(isVertical: edge.isVertical)).tag(alignment)
                }
            } label: {
                Text("Alignment")
                if fillsEdge {
                    Text("The dock fills its whole edge, so there is nothing to align.")
                }
            }
            .pickerStyle(.segmented)
            .disabled(fillsEdge)

            LabeledContent {
                HStack {
                    Slider(value: wholeEdgeDistance, in: DocaPreferences.edgeDistanceRange) {
                        Text("Distance from the edge")
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                    .accessibilityValue(distanceText)

                    Text(distanceText)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                        .accessibilityHidden(true)
                }
            } label: {
                Text("Distance from the edge")
            }

            Button("Reset Position") {
                doca.dockAlignment = .center
                doca.dockEdgeDistance = 0
            }
            .disabled(doca.dockAlignment == .center && doca.dockEdgeDistance == 0)
            .accessibilityHint("Centers the dock against its edge")
        }
    }

    /// Whole points, without the tick marks a stepped slider draws.
    private var wholeEdgeDistance: Binding<Double> {
        Binding(
            get: { doca.dockEdgeDistance },
            set: { doca.dockEdgeDistance = $0.rounded() }
        )
    }

    private var distanceText: String {
        String(localized: "\(Int(doca.dockEdgeDistance)) pt")
    }

    // MARK: Floating

    private var isFloatingVertically: Binding<Bool> {
        Binding(
            get: { edge.isVertical },
            set: { preferences.windowPosition = $0 ? .left : .bottom }
        )
    }

    private var floatingSection: some View {
        Section {
            Picker("Direction", selection: isFloatingVertically) {
                Text("Horizontal").tag(false)
                Text("Vertical").tag(true)
            }
            .pickerStyle(.segmented)

            DescribedToggle(
                title: "Lock position",
                detail: "To move the dock, drag an empty part of it. Lock it once it is where you want it.",
                isOn: $doca.isFloatingPositionLocked
            )

            Button("Reset Position") {
                doca.floatingPositions = [:]
            }
            .disabled(doca.floatingPositions.isEmpty)
            .accessibilityHint("Moves the dock back to where it first floated, on every display")
        }
    }

    // MARK: Displays

    private enum DisplayChoice: String, CaseIterable, Identifiable {
        case primary
        case pointer
        case every

        var id: String { rawValue }

        var title: String {
            switch self {
            case .primary: DockWindowDisplayTarget.primaryDisplay.title
            case .pointer: DockWindowDisplayTarget.displayContainingPointer.title
            case .every: String(localized: "Every Display")
            }
        }

        var detail: String {
            switch self {
            case .primary: String(localized: "The dock stays on the display with the menu bar.")
            case .pointer: String(localized: "The dock follows the pointer from display to display.")
            case .every: String(localized: "Each display gets its own copy of the same dock.")
            }
        }
    }

    private var displayChoice: Binding<DisplayChoice> {
        Binding {
            if doca.showsOnAllDisplays { return .every }
            return switch preferences.windowDisplayTarget {
            case .primaryDisplay: .primary
            case .displayContainingPointer: .pointer
            }
        } set: { choice in
            switch choice {
            case .primary: preferences.windowDisplayTarget = .primaryDisplay
            case .pointer: preferences.windowDisplayTarget = .displayContainingPointer
            case .every: break
            }
            doca.showsOnAllDisplays = choice == .every
        }
    }
}

private struct DescribedToggle: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
            Text(detail)
        }
    }
}

private struct ScenarioCard: View {
    let scenario: DockScenario
    let isSelected: Bool
    let isVerticalFloating: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                DockLayoutPicture(scenario: scenario, isVerticalFloating: isVerticalFloating)
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
                    }
                VStack(spacing: 1) {
                    Text(scenario.title)
                        .fontWeight(isSelected ? .semibold : .regular)
                    Text(scenario.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(scenario.title)
        .accessibilityValue(scenario.summary)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
    }
}
