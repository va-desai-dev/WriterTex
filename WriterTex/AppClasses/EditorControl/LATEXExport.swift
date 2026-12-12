//
//  LATEXExport.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/10/26.
//

import SwiftMath
import Foundation

/// Word math for an equation's LaTeX, or nil when the LaTeX doesn't parse.
func convertLaTeXToOMML(_ latex: String) -> String? {
    var error: NSError?
    guard let mathList = MTMathListBuilder.build(fromString: latex, error: &error), error == nil else {
        return nil
    }
    let innerOMML = serializeMathList(mathList)
    return """
    <m:oMath xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math">\(innerOMML)</m:oMath>
    """
}

/// Run formatting that \color, \textcolor and \colorbox carry down to the math inside them.
struct MathRunStyle {
    var color: String?
    var fill: String?

    static let plain = MathRunStyle()

    /// Word run properties: `w:rPr` for a math run, empty when unstyled.
    var runProperties: String {
        var properties = ""
        if let color { properties += "<w:color w:val=\"\(color)\"/>" }
        if let fill { properties += "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"\(fill)\"/>" }
        return properties.isEmpty ? "" : "<w:rPr>\(properties)</w:rPr>"
    }

    /// Colors a structure's own glyphs (delimiters, bars, accents); the last child of its properties.
    var controlProperties: String {
        let properties = runProperties
        return properties.isEmpty ? "" : "<m:ctrlPr>\(properties)</m:ctrlPr>"
    }
}

/// A TeX color as Word hex, read as SwiftMath reads it: only `#rrggbb` colors; names draw in the text color.
func wordColor(_ colorString: String?) -> String? {
    guard let colorString, colorString.hasPrefix("#") else { return nil }
    var value = UInt64(0)
    let scanner = Scanner(string: colorString)
    scanner.charactersToBeSkipped = CharacterSet(charactersIn: "#")
    guard scanner.scanHexInt64(&value) else { return nil }
    return String(format: "%06X", value & 0xFFFFFF)
}

func serializeMathList(_ list: MTMathList?, style: MathRunStyle = .plain) -> String {
    guard let atoms = list?.atoms else { return "" }
    var xml = ""

    for atom in atoms {
        var baseXML = serializeBaseAtom(atom, style: style)
        var sub = atom.subScript, sup = atom.superScript
        // Braces, \overset and the extensible arrows set the script on their side as a label.
        if let over = atom as? MTOverLine, over.decoration != .line, let label = sup {
            baseXML = "<m:limUpp><m:e>\(baseXML)</m:e><m:lim>\(serializeMathList(label, style: style))</m:lim></m:limUpp>"
            sup = nil
        }
        if let under = atom as? MTUnderLine, under.decoration != .line, let label = sub {
            baseXML = "<m:limLow><m:e>\(baseXML)</m:e><m:lim>\(serializeMathList(label, style: style))</m:lim></m:limLow>"
            sub = nil
        }
        xml += wrapScripts(baseXML: baseXML, sub: sub, sup: sup, style: style)
    }
    return xml
}

func serializeBaseAtom(_ atom: MTMathAtom, style: MathRunStyle = .plain) -> String {
    switch atom.type {
    case .fraction:
        guard let frac = atom as? MTFraction else { return "" }
        let num = serializeMathList(frac.numerator, style: style)
        let den = serializeMathList(frac.denominator, style: style)
        // \binom and \atop: no bar, and \binom's parentheses around it.
        let properties = (frac.hasRule ? "" : #"<m:type m:val="noBar"/>"#) + style.controlProperties
        let fraction = "<m:f>" + (properties.isEmpty ? "" : "<m:fPr>\(properties)</m:fPr>")
            + "<m:num>\(num)</m:num><m:den>\(den)</m:den></m:f>"
        if frac.leftDelimiter.isEmpty && frac.rightDelimiter.isEmpty { return fraction }
        return delimited(fraction, left: frac.leftDelimiter, right: frac.rightDelimiter, style: style)

    case .radical:
        guard let rad = atom as? MTRadical else { return "" }
        let radicand = serializeMathList(rad.radicand, style: style)
        if let degree = rad.degree {
            let degXML = serializeMathList(degree, style: style)
            let properties = style.controlProperties.isEmpty ? "" : "<m:radPr>\(style.controlProperties)</m:radPr>"
            return "<m:rad>\(properties)<m:deg>\(degXML)</m:deg><m:e>\(radicand)</m:e></m:rad>"
        } else {
            return "<m:rad><m:radPr><m:degHide m:val=\"1\"/>\(style.controlProperties)</m:radPr><m:deg/><m:e>\(radicand)</m:e></m:rad>"
        }

    case .inner:
        guard let inner = atom as? MTInner else { return "" }
        let body = serializeMathList(inner.innerList, style: style)
        // A plain {…} group has no boundaries and draws no delimiters.
        if inner.leftBoundary == nil && inner.rightBoundary == nil { return body }
        return delimited(body, left: inner.leftBoundary?.nucleus ?? "", right: inner.rightBoundary?.nucleus ?? "", style: style)

    case .accent:
        guard let accent = atom as? MTAccent else { return "" }
        return "<m:acc><m:accPr><m:chr m:val=\"\(escapeXML(accent.nucleus))\"/>\(style.controlProperties)</m:accPr>"
            + "<m:e>\(serializeMathList(accent.innerList, style: style))</m:e></m:acc>"

    case .overline:
        guard let over = atom as? MTOverLine else { return "" }
        return decorated(serializeMathList(over.innerList, style: style), over.decoration, top: true, style: style)

    case .underline:
        guard let under = atom as? MTUnderLine else { return "" }
        return decorated(serializeMathList(under.innerList, style: style), under.decoration, top: false, style: style)

    case .table:
        guard let table = atom as? MTMathTable else { return "" }
        return matrix(table, style: style)

    case .color:
        guard let color = atom as? MTMathColor else { return "" }
        var colored = style
        colored.color = wordColor(color.colorString) ?? style.color
        return serializeMathList(color.innerList, style: colored)

    case .textcolor:
        guard let color = atom as? MTMathTextColor else { return "" }
        var colored = style
        colored.color = wordColor(color.colorString) ?? style.color
        return serializeMathList(color.innerList, style: colored)

    case .colorBox:
        // Word has no box behind math; the runs are shaded instead.
        guard let box = atom as? MTMathColorbox else { return "" }
        var shaded = style
        shaded.fill = wordColor(box.colorString) ?? style.fill
        return serializeMathList(box.innerList, style: shaded)

    case .boxed:
        let properties = style.controlProperties.isEmpty ? "" : "<m:borderBoxPr>\(style.controlProperties)</m:borderBoxPr>"
        return "<m:borderBox>\(properties)<m:e>\(serializeMathList((atom as? MTBoxed)?.innerList, style: style))</m:e></m:borderBox>"

    case .enclose:
        // \bbox's background shades the runs; Word can't color the frame apart from the text.
        guard let enclose = atom as? MTEnclose else { return "" }
        var shaded = style
        shaded.fill = wordColor(enclose.backgroundColorString) ?? style.fill
        return enclosed(serializeMathList(enclose.innerList, style: shaded), enclose.notation, style: style)

    case .raiseBox:
        return serializeMathList((atom as? MTRaiseBox)?.innerList, style: style)

    case .mathChoice:
        // Word lays equations out in display style.
        return serializeMathList((atom as? MTMathChoice)?.display, style: style)

    case .space, .style, .size, .rule:
        return ""

    case .largeOperator:
        // Handles \sum, \int, \prod (limits attach via subScript/superScript)
        return mathRun(atom.nucleus, style: style)

    case .ordinary, .variable, .number, .binaryOperator, .relation, .punctuation, .open, .close:
        return mathRun(atom.nucleus, style: style)

    default:
        return mathRun(atom.nucleus, style: style)
    }
}

/// Stretchy delimiters around `body`; an empty side (as from `\left.`) draws nothing.
func delimited(_ body: String, left: String, right: String, style: MathRunStyle = .plain) -> String {
    "<m:d><m:dPr><m:begChr m:val=\"\(escapeXML(left))\"/><m:endChr m:val=\"\(escapeXML(right))\"/>\(style.controlProperties)</m:dPr>"
        + "<m:e>\(body)</m:e></m:d>"
}

/// A line, brace or arrow over (`top`) or under the list.
func decorated(_ body: String, _ decoration: MTOverUnderDecoration, top: Bool, style: MathRunStyle = .plain) -> String {
    let position = top ? "top" : "bot"
    func group(_ character: String) -> String {
        "<m:groupChr><m:groupChrPr><m:chr m:val=\"\(character)\"/><m:pos m:val=\"\(position)\"/>"
            + "<m:vertJc m:val=\"\(top ? "bot" : "top")\"/>\(style.controlProperties)</m:groupChrPr><m:e>\(body)</m:e></m:groupChr>"
    }
    switch decoration {
    case .line, .segment:
        return "<m:bar><m:barPr><m:pos m:val=\"\(position)\"/>\(style.controlProperties)</m:barPr><m:e>\(body)</m:e></m:bar>"
    case .brace:
        return group(top ? "\u{23DE}" : "\u{23DF}")
    case .group:
        return group(top ? "\u{23DC}" : "\u{23DD}")
    case .nothing:
        return body
    case .arrow(let arrow):
        // \xrightarrow and the like: the arrow itself, its labels set as limits by the caller.
        return mathRun(arrowCharacter(arrow), style: style) + body
    case .stretchedArrow(let arrow):
        return group(arrowCharacter(arrow))
    }
}

func arrowCharacter(_ arrow: MTExtensibleArrow) -> String {
    switch arrow {
    case .right: "\u{2192}"
    case .left: "\u{2190}"
    case .leftRight: "\u{2194}"
    case .doubleRight: "\u{21D2}"
    case .doubleLeft: "\u{21D0}"
    case .doubleLeftRight: "\u{21D4}"
    case .mapsTo: "\u{21A6}"
    }
}

/// \cancel, \enclose and \bbox as a border box: its sides and strikes from the notation.
func enclosed(_ body: String, _ notation: MTEncloseNotation, style: MathRunStyle = .plain) -> String {
    let boxed = notation.contains(.box) || notation.contains(.roundedBox) || notation.contains(.circle)
    var properties = ""
    if !boxed {
        if !notation.contains(.top) { properties += #"<m:hideTop m:val="1"/>"# }
        if !notation.contains(.bottom) { properties += #"<m:hideBot m:val="1"/>"# }
        if !notation.contains(.left) { properties += #"<m:hideLeft m:val="1"/>"# }
        if !notation.contains(.right) { properties += #"<m:hideRight m:val="1"/>"# }
    }
    if notation.contains(.horizontalStrike) { properties += #"<m:strikeH m:val="1"/>"# }
    if notation.contains(.verticalStrike) { properties += #"<m:strikeV m:val="1"/>"# }
    if notation.contains(.upDiagonalStrike) { properties += #"<m:strikeBLTR m:val="1"/>"# }
    if notation.contains(.downDiagonalStrike) { properties += #"<m:strikeTLBR m:val="1"/>"# }
    properties += style.controlProperties
    return "<m:borderBox>" + (properties.isEmpty ? "" : "<m:borderBoxPr>\(properties)</m:borderBoxPr>")
        + "<m:e>\(body)</m:e></m:borderBox>"
}

/// Matrices, cases and aligned environments as a Word matrix, each column justified as in TeX.
/// Delimiters (pmatrix, cases) come from the enclosing inner atom.
func matrix(_ table: MTMathTable, style: MathRunStyle = .plain) -> String {
    let columns = max(table.numColumns, 1)
    let justification = (0..<columns).map { column -> String in
        let alignment = column < table.alignments.count ? table.alignments[column] : .center
        let value = switch alignment {
        case .left: "left"
        case .right: "right"
        case .center: "center"
        }
        return "<m:mc><m:mcPr><m:count m:val=\"1\"/><m:mcJc m:val=\"\(value)\"/></m:mcPr></m:mc>"
    }
    let rows = table.cells.map { row in
        // Word expects every row to have a cell for each column.
        let cells = (0..<columns).map { column in
            "<m:e>\(column < row.count ? serializeMathList(row[column], style: style) : "")</m:e>"
        }
        return "<m:mr>\(cells.joined())</m:mr>"
    }
    return "<m:m><m:mPr><m:mcs>\(justification.joined())</m:mcs></m:mPr>\(rows.joined())</m:m>"
}

func wrapScripts(baseXML: String, sub: MTMathList?, sup: MTMathList?, style: MathRunStyle = .plain) -> String {
    switch (sub, sup) {
    case let (s?, p?):
        return "<m:sSubSup><m:e>\(baseXML)</m:e><m:sub>\(serializeMathList(s, style: style))</m:sub><m:sup>\(serializeMathList(p, style: style))</m:sup></m:sSubSup>"
    case let (s?, nil):
        return "<m:sSub><m:e>\(baseXML)</m:e><m:sub>\(serializeMathList(s, style: style))</m:sub></m:sSub>"
    case let (nil, p?):
        return "<m:sSup><m:e>\(baseXML)</m:e><m:sup>\(serializeMathList(p, style: style))</m:sup></m:sSup>"
    case (nil, nil):
        return baseXML
    }
}

func mathRun(_ text: String, style: MathRunStyle = .plain) -> String {
    guard !text.isEmpty else { return "" }
    return "<m:r>\(style.runProperties)<m:t>\(escapeXML(text))</m:t></m:r>"
}

func escapeXML(_ string: String) -> String {
    string
        .replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}
