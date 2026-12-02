//
//  ImportExtension.swift
//  WriterTexSpotlight
//
//  Created by Vedant A. Desai on 12/5/26.
//

import CoreSpotlight
import UniformTypeIdentifiers

class ImportExtension: CSImportExtension {

    final class ImportExtension: CSImportExtension {
        override func update(_ attributes: CSSearchableItemAttributeSet, forFileAt contentURL: URL) throws {
            // 1. Decode your .wrtx or .wrstatx file at contentURL
            // 2. Map its fields to Core Spotlight attributes:
            attributes.title = contentURL.deletingPathExtension().lastPathComponent
            attributes.textContent = "Extracted plain text body, headings, or statistical summary..."
            attributes.authorNames = ["Author Name"]
            attributes.keywords = ["manuscript", "statistics"]
        }
    }
}
