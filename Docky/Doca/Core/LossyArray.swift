//
//  LossyArray.swift
//  Doca
//

import Foundation

/// An array that leaves out the elements it cannot read instead of failing as
/// a whole. A saved dock may hold a widget that only a newer version knows, and
/// that one widget must not cost the person the rest of their dock.
nonisolated struct LossyArray<Element: Decodable>: Decodable {
    let elements: [Element]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        while !container.isAtEnd {
            // Goes through `superDecoder`, which moves past the element even
            // when reading it fails.
            let element = try container.superDecoder()
            do {
                elements.append(try Element(from: element))
            } catch {
                (decoder.userInfo[.skippedElements] as? SkippedElements)?.count += 1
            }
        }
        self.elements = elements
    }
}

/// Counts what every `LossyArray` in one decoding left out.
nonisolated final class SkippedElements {
    fileprivate(set) var count = 0
}

extension CodingUserInfoKey {
    nonisolated static let skippedElements = CodingUserInfoKey(rawValue: "doca.skippedElements")!
}

extension JSONDecoder {
    /// - Returns: The readable elements and how many were left out, or nil when
    ///   the data is not an array at all.
    nonisolated static func decodeReadable<Element: Decodable>(
        _: Element.Type,
        from data: Data
    ) -> (elements: [Element], skipped: Int)? {
        let skipped = SkippedElements()
        let decoder = JSONDecoder()
        decoder.userInfo[.skippedElements] = skipped
        guard let array = try? decoder.decode(LossyArray<Element>.self, from: data) else { return nil }
        return (array.elements, skipped.count)
    }
}
