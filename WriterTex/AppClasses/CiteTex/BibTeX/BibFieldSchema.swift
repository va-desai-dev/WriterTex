//
//  BibFieldSchema.swift
//  WriterTex
//
//  Which fields an entry type shows, in what order, and under what label —
//  the Zotero/EndNote idea of a form that reshapes itself around the kind of
//  source. Field names stay BibTeX's; only the labels change, so `number` reads
//  "Issue" on an article and "Report Number" on a tech report but is written
//  back as `number` either way.
//

import Foundation

nonisolated enum BibFieldSchema {

    struct Field: Sendable, Hashable {
        /// The BibTeX field name, lowercased as the parser stores it.
        let name: String
        let label: String
        /// BibTeX's required fields. A hint for the form, not a save gate:
        /// real .bib files routinely omit them.
        var required = false
    }

    /// A reader-facing name for an entry type, for the type picker.
    static func label(forType type: String) -> String {
        switch type {
        case "article": String(localized: "Journal Article")
        case "book": String(localized: "Book")
        case "booklet": String(localized: "Booklet")
        case "inbook": String(localized: "Book Section")
        case "incollection": String(localized: "Chapter in Edited Book")
        case "inproceedings": String(localized: "Conference Paper")
        case "conference": String(localized: "Conference Paper (legacy)")
        case "proceedings": String(localized: "Conference Proceedings")
        case "phdthesis": String(localized: "PhD Thesis")
        case "mastersthesis": String(localized: "Master’s Thesis")
        case "thesis": String(localized: "Thesis")
        case "techreport": String(localized: "Technical Report")
        case "report": String(localized: "Report")
        case "manual": String(localized: "Manual")
        case "online", "electronic", "www": String(localized: "Web Page")
        case "patent": String(localized: "Patent")
        case "misc": String(localized: "Miscellaneous")
        case "unpublished": String(localized: "Unpublished")
        default: type
        }
    }

    /// The fields the form shows for `type`, most important first. Types the
    /// schema doesn't know fall back to `misc`'s generic set.
    static func fields(for type: String) -> [Field] {
        primary(for: type) + trailing(for: type)
    }

    // MARK: - Per-type

    private static func primary(for type: String) -> [Field] {
        switch type {
        case "article":
            [author(required: true), title(required: true),
             Field(name: "journal", label: String(localized: "Publication"), required: true),
             year(required: true), month,
             Field(name: "volume", label: String(localized: "Volume")),
             Field(name: "number", label: String(localized: "Issue")),
             pages,
             Field(name: "issn", label: String(localized: "ISSN"))]

        case "book":
            [author(required: true), editor, title(required: true),
             Field(name: "edition", label: String(localized: "Edition")),
             Field(name: "volume", label: String(localized: "Volume")),
             Field(name: "series", label: String(localized: "Series")),
             publisher(required: true), place, year(required: true),
             Field(name: "isbn", label: String(localized: "ISBN"))]

        case "booklet":
            [author(), title(required: true),
             Field(name: "howpublished", label: String(localized: "Distributed By")),
             place, year(), month]

        case "inbook":
            [author(required: true), editor,
             Field(name: "chapter", label: String(localized: "Chapter"), required: true),
             title(String(localized: "Book Title"), required: true),
             pages,
             Field(name: "edition", label: String(localized: "Edition")),
             Field(name: "series", label: String(localized: "Series")),
             publisher(required: true), place, year(required: true),
             Field(name: "isbn", label: String(localized: "ISBN"))]

        case "incollection":
            [author(required: true), title(String(localized: "Chapter Title"), required: true),
             Field(name: "booktitle", label: String(localized: "Book Title"), required: true),
             editor, pages,
             Field(name: "edition", label: String(localized: "Edition")),
             Field(name: "series", label: String(localized: "Series")),
             publisher(required: true), place, year(required: true),
             Field(name: "isbn", label: String(localized: "ISBN"))]

        case "inproceedings", "conference":
            [author(required: true), title(required: true),
             Field(name: "booktitle", label: String(localized: "Proceedings Title"), required: true),
             editor, pages,
             Field(name: "series", label: String(localized: "Series")),
             Field(name: "volume", label: String(localized: "Volume")),
             Field(name: "organization", label: String(localized: "Organization")),
             publisher(), place, year(required: true), month]

        case "proceedings":
            [editor, title(required: true),
             Field(name: "series", label: String(localized: "Series")),
             Field(name: "volume", label: String(localized: "Volume")),
             Field(name: "organization", label: String(localized: "Organization")),
             publisher(), place, year(required: true), month,
             Field(name: "isbn", label: String(localized: "ISBN"))]

        case "phdthesis", "mastersthesis":
            [author(required: true), title(required: true),
             Field(name: "school", label: String(localized: "University"), required: true),
             Field(name: "type", label: String(localized: "Thesis Type")),
             place, year(required: true), month]

        case "thesis":
            [author(required: true), title(required: true),
             Field(name: "type", label: String(localized: "Thesis Type"), required: true),
             Field(name: "institution", label: String(localized: "University"), required: true),
             place, year(required: true), month]

        case "techreport", "report":
            [author(required: true), title(required: true),
             Field(name: "institution", label: String(localized: "Institution"), required: true),
             Field(name: "type", label: String(localized: "Report Type")),
             Field(name: "number", label: String(localized: "Report Number")),
             place, year(required: true), month]

        case "manual":
            [author(), title(required: true),
             Field(name: "organization", label: String(localized: "Organization")),
             Field(name: "edition", label: String(localized: "Edition")),
             place, year(), month]

        case "online", "electronic", "www":
            [author(), title(required: true),
             Field(name: "organization", label: String(localized: "Website Title")),
             year(), month]

        case "patent":
            [author(String(localized: "Inventor"), required: true), title(required: true),
             Field(name: "number", label: String(localized: "Patent Number"), required: true),
             Field(name: "holder", label: String(localized: "Assignee")),
             Field(name: "location", label: String(localized: "Country")),
             year(required: true), month]

        case "unpublished":
            [author(required: true), title(required: true), year(), month]

        default: // misc and anything the schema doesn't know
            [author(), title(),
             Field(name: "howpublished", label: String(localized: "Published As")),
             year(), month]
        }
    }

    /// Identifiers and notes every type can carry. Web pages put the URL and
    /// access date near the top of the tail because they are what cite them.
    private static func trailing(for type: String) -> [Field] {
        let isWeb = ["online", "electronic", "www"].contains(type)
        let url = Field(name: "url", label: String(localized: "URL"), required: isWeb)
        let accessed = Field(name: "urldate", label: String(localized: "Accessed"))
        let doi = Field(name: "doi", label: String(localized: "DOI"))
        let rest = [Field(name: "abstract", label: String(localized: "Abstract")),
                    Field(name: "keywords", label: String(localized: "Keywords")),
                    Field(name: "note", label: String(localized: "Note"),
                          required: type == "unpublished")]
        return isWeb ? [url, accessed, doi] + rest : [doi, url, accessed] + rest
    }

    // MARK: - Shared fields

    private static func author(_ label: String = String(localized: "Author"),
                               required: Bool = false) -> Field {
        Field(name: "author", label: label, required: required)
    }

    private static func title(_ label: String = String(localized: "Title"),
                              required: Bool = false) -> Field {
        Field(name: "title", label: label, required: required)
    }

    private static func year(required: Bool = false) -> Field {
        Field(name: "year", label: String(localized: "Year"), required: required)
    }

    private static func publisher(required: Bool = false) -> Field {
        Field(name: "publisher", label: String(localized: "Publisher"), required: required)
    }

    private static var editor: Field { Field(name: "editor", label: String(localized: "Editor")) }
    private static var month: Field { Field(name: "month", label: String(localized: "Month")) }
    private static var pages: Field { Field(name: "pages", label: String(localized: "Pages")) }
    private static var place: Field { Field(name: "address", label: String(localized: "Place")) }
}
