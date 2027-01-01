import Testing
@testable import DocaCore

@Suite struct NativeWidgetTests {
    @Test(arguments: NativeWidget.allCases)
    func roundTripsThroughItsPersistedValue(widget: NativeWidget) {
        #expect(NativeWidget(persistedValue: widget.persistedValue) == widget)
    }

    @Test(arguments: ["doca:", "doca:hologram", "calendar", "external:doca:cpu", ""])
    func rejectsValuesThatAreNotOurs(value: String) {
        #expect(NativeWidget(persistedValue: value) == nil)
    }

    @Test(arguments: NativeWidget.allCases)
    func describesItself(widget: NativeWidget) {
        #expect(!widget.title.isEmpty)
        #expect(!widget.subtitle.isEmpty)
        #expect(!widget.symbolName.isEmpty)
        #expect(widget.supportedSpanCounts.contains(widget.defaultSpanCount))
    }

    @Test func titlesAndOwnersAreUnique() {
        #expect(Set(NativeWidget.allCases.map(\.title)).count == NativeWidget.allCases.count)
        #expect(Set(NativeWidget.allCases.map(\.ownerIdentifier)).count == NativeWidget.allCases.count)
    }
}
