import Foundation
import Testing
@testable import DocaCore

struct SavedStateTests {
    private struct Item: Codable, Equatable { let style: DockStyle }
    private struct Profile: Decodable {
        let name: String
        let items: [Item]

        enum CodingKeys: String, CodingKey { case name, items }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            items = try container.decode(LossyArray<Item>.self, forKey: .items).elements
        }
    }

    @Test func `an unknown element is left out and the rest stays`() throws {
        let json = #"[{"name":"Work","items":[{"style":"glass"},{"style":"hologram"},{"style":"solid"}]},{"name":"Home","items":[]}]"#
        let result = try #require(JSONDecoder.decodeReadable(Profile.self, from: Data(json.utf8)))

        #expect(result.elements.map(\.name) == ["Work", "Home"])
        #expect(result.elements[0].items == [Item(style: .glass), Item(style: .solid)])
        #expect(result.skipped == 1)
    }

    @Test func `data that is not an array is reported as unreadable`() {
        #expect(JSONDecoder.decodeReadable(Item.self, from: Data("{}".utf8)) == nil)
    }

    @Test func `a dock the person set up is saved as it is`() {
        let current: [String: Any] = ["autohide": true, "autohide-delay": 0.5, "orientation": "left"]
        let original = SystemDockSnapshot.original(current: current, docky: ["autohide": false], nullMarker: "null")
        #expect(original["autohide"] as? Bool == true)
        #expect(original["autohide-delay"] as? Double == 0.5)
    }

    @Test func `a dock hidden by Docky goes back to what Docky saved`() {
        let current: [String: Any] = ["autohide": true, "autohide-delay": 1000.0, "orientation": "left"]
        let docky: [String: Any] = ["autohide": false, "autohide-delay": "null", "orientation": "left"]
        let original = SystemDockSnapshot.original(current: current, docky: docky, nullMarker: "null")
        #expect(original["autohide"] as? Bool == false)
    }

    @Test func `a hidden dock nobody saved goes back to the system defaults`() {
        let current: [String: Any] = ["autohide": true, "autohide-delay": 1000, "orientation": "left"]
        let original = SystemDockSnapshot.original(current: current, docky: nil, nullMarker: "null")
        #expect(original["autohide"] as? String == "null")
        #expect(original["autohide-delay"] as? String == "null")
        #expect(original["orientation"] as? String == "left")
    }
}
