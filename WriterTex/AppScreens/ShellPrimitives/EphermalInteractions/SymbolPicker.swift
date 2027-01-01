//
//  SymbolPicker.swift
//  WriterTex
//
//  Created by Vedant A. Desai on 12/8/26.
//


import SwiftUI

struct SymbolItem: Identifiable, Hashable {
    let id = UUID()
    let char: String
    let name: String
    let category: Category

    enum Category: String, CaseIterable, Identifiable {
        case math = "Math"
        case greek = "Greek"
        case arrows = "Arrows"
        case sets = "Sets"

        var id: String { rawValue }

        var title: LocalizedStringResource {
            switch self {
            case .math: "Math"
            case .greek: "Greek"
            case .arrows: "Arrows"
            case .sets: "Sets"
            }
        }
    }
}

struct SymbolGridPopover: View {
    let onSelect: (String) -> Void

    @State private var selectedCategory: SymbolItem.Category = .math
    @State private var searchText = ""

    private static let catalog: [SymbolItem] = [
        // Math & Operators
        .init(char: "±", name: "plus minus", category: .math),
        .init(char: "×", name: "multiply times", category: .math),
        .init(char: "÷", name: "divide", category: .math),
        .init(char: "≠", name: "not equal", category: .math),
        .init(char: "≈", name: "approximately equal", category: .math),
        .init(char: "≡", name: "identical equivalent", category: .math),
        .init(char: "≤", name: "less than or equal", category: .math),
        .init(char: "≥", name: "greater than or equal", category: .math),
        .init(char: "≪", name: "much less than", category: .math),
        .init(char: "≫", name: "much greater than", category: .math),
        .init(char: "√", name: "square root radical", category: .math),
        .init(char: "∛", name: "cube root", category: .math),
        .init(char: "∞", name: "infinity", category: .math),
        .init(char: "∑", name: "summation sigma", category: .math),
        .init(char: "∏", name: "product pi", category: .math),
        .init(char: "∫", name: "integral", category: .math),
        .init(char: "∂", name: "partial derivative", category: .math),
        .init(char: "∇", name: "nabla gradient", category: .math),
        .init(char: "°", name: "degree", category: .math),
        .init(char: "′", name: "prime", category: .math),
        .init(char: "″", name: "double prime", category: .math),
        .init(char: "‰", name: "per mille", category: .math),
        .init(char: "∝", name: "proportional to", category: .math),
        .init(char: "∠", name: "angle", category: .math),

        // Greek
        .init(char: "α", name: "alpha", category: .greek),
        .init(char: "β", name: "beta", category: .greek),
        .init(char: "γ", name: "gamma", category: .greek),
        .init(char: "δ", name: "delta", category: .greek),
        .init(char: "ε", name: "epsilon", category: .greek),
        .init(char: "ζ", name: "zeta", category: .greek),
        .init(char: "η", name: "eta", category: .greek),
        .init(char: "θ", name: "theta", category: .greek),
        .init(char: "κ", name: "kappa", category: .greek),
        .init(char: "λ", name: "lambda", category: .greek),
        .init(char: "μ", name: "mu micro", category: .greek),
        .init(char: "ν", name: "nu", category: .greek),
        .init(char: "ξ", name: "xi", category: .greek),
        .init(char: "π", name: "pi", category: .greek),
        .init(char: "ρ", name: "rho", category: .greek),
        .init(char: "σ", name: "sigma", category: .greek),
        .init(char: "τ", name: "tau", category: .greek),
        .init(char: "φ", name: "phi", category: .greek),
        .init(char: "χ", name: "chi", category: .greek),
        .init(char: "ψ", name: "psi", category: .greek),
        .init(char: "ω", name: "omega", category: .greek),
        .init(char: "Δ", name: "capital delta", category: .greek),
        .init(char: "Σ", name: "capital sigma", category: .greek),
        .init(char: "Ω", name: "capital omega", category: .greek),

        // Arrows
        .init(char: "←", name: "left arrow", category: .arrows),
        .init(char: "→", name: "right arrow", category: .arrows),
        .init(char: "↑", name: "up arrow", category: .arrows),
        .init(char: "↓", name: "down arrow", category: .arrows),
        .init(char: "↔", name: "left right arrow", category: .arrows),
        .init(char: "⇐", name: "double left arrow", category: .arrows),
        .init(char: "⇒", name: "implies double right arrow", category: .arrows),
        .init(char: "⇔", name: "iff double arrow", category: .arrows),
        .init(char: "↦", name: "maps to", category: .arrows),
        .init(char: "↗", name: "north east arrow", category: .arrows),
        .init(char: "↘", name: "south east arrow", category: .arrows),
        .init(char: "↺", name: "anticlockwise loop", category: .arrows),

        // Logic & Sets
        .init(char: "∀", name: "for all universal", category: .sets),
        .init(char: "∃", name: "there exists", category: .sets),
        .init(char: "∄", name: "does not exist", category: .sets),
        .init(char: "∈", name: "element of in", category: .sets),
        .init(char: "∉", name: "not element of", category: .sets),
        .init(char: "⊂", name: "subset of", category: .sets),
        .init(char: "⊆", name: "subset or equal", category: .sets),
        .init(char: "∪", name: "union", category: .sets),
        .init(char: "∩", name: "intersection", category: .sets),
        .init(char: "∅", name: "empty set null", category: .sets),
        .init(char: "∧", name: "logical and", category: .sets),
        .init(char: "∨", name: "logical or", category: .sets),
        .init(char: "¬", name: "logical not negation", category: .sets),
        .init(char: "∴", name: "therefore", category: .sets),
        .init(char: "∵", name: "because", category: .sets),
        .init(char: "ℝ", name: "real numbers", category: .sets),
        .init(char: "ℤ", name: "integers", category: .sets),
        .init(char: "ℕ", name: "natural numbers", category: .sets),
        .init(char: "ℚ", name: "rational numbers", category: .sets),
        .init(char: "ℂ", name: "complex numbers", category: .sets)
    ]

    private var filteredSymbols: [SymbolItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else {
            return SymbolItem.catalogByCategory[selectedCategory] ?? []
        }
        return SymbolItem.allSymbols.filter {
            $0.char == query || $0.name.contains(query)
        }
    }

    private let columns = Array(repeating: GridItem(.fixed(48), spacing: 6), count: 6)
    private var symbolRows: [[SymbolItem]] {
        stride(from: 0, to: filteredSymbols.count, by: 6).map { start in
            Array(filteredSymbols[start..<min(start + 6, filteredSymbols.count)])
        }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(symbolRows, id: \.first?.id) { row in
                    ForEach(row) { item in
                        Button {
                            onSelect(item.char)
                        } label: {
                            Text(item.char)
                                .font(.system(size: 28))
                                .frame(width: 48, height: 45)
                                .contentShape(Rectangle())
                        }
                        .glassOrMaterial(
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .labelStyle(.iconOnly)
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .menuIndicator(.hidden)
                        .help(item.name.capitalized)
                    }
                }
            }
            .padding(8)
        }
        .frame(height: 220)
        .safeAreaBarOrInset(edge: .top) {
            PaneBar(edge: .top, showsDivider: false) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .font(.body)
                    TextField("Search symbol (e.g., alpha, sum, approx)", text: $searchText)
                        .fixedSize(horizontal: false, vertical: true)
                        .textFieldStyle(.plain)
                        .fontDesign(.serif)
                        .lineLimit(1)
                        .focusEffectDisabled()
                    Spacer()
                    if !searchText.isEmpty {
                        Button("clear", systemImage: "xmark.circle.fill", action: {
                            searchText.removeAll()
                        })
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Color.secondary)
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .fontDesign(.serif)
                    }
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 10)
                .glassOrMaterial()
            } accessory: {
                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    PaneBar {
                        ForEach(SymbolItem.Category.allCases) { category in
                            Button { selectedCategory = category } label: {
                                Text(category.title)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .tag(category.id)
                                    .lineLimit(1)
                                    .padding(.vertical, 3)
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                            }
                            .tintedGlassOrPlainMaterial(
                                in: RoundedRectangle(cornerRadius: 4, style: .continuous),
                                tint: selectedCategory == category ? AppTheme.shared.accent : Color.clear)
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}


extension SymbolItem {
    static let catalogByCategory: [Category: [SymbolItem]] = {
        let blocks: [(category: Category, ranges: [ClosedRange<UInt32>])] = [
            (.math, [0x2200...0x22FF, 0x2A00...0x2AFF, 0x00B1...0x00B1, 0x00D7...0x00D7, 0x00F7...0x00F7, 0x00B0...0x00B0, 0x2032...0x2034]),
            (.greek, [0x0391...0x03A9, 0x03B1...0x03C9]),
            (.arrows, [0x2190...0x21FF, 0x27F0...0x27FF, 0x2900...0x297F]),
            (.sets, [0x2100...0x214F, 0x25A0...0x25FF])
        ]

        var result: [Category: [SymbolItem]] = [:]
        for (category, ranges) in blocks {
            var items: [SymbolItem] = []
            items.reserveCapacity(300)
            for range in ranges {
                for codePoint in range {
                    guard let scalar = UnicodeScalar(codePoint),
                          scalar.properties.isGraphemeBase,
                          !scalar.properties.isWhitespace else { continue }

                    let char = String(scalar)
                    let mutable = NSMutableString(string: char) as CFMutableString
                    CFStringTransform(mutable, nil, kCFStringTransformToUnicodeName, false)
                    let lowerName = (mutable as String)
                        .replacingOccurrences(of: "\\N{", with: "")
                        .replacingOccurrences(of: "}", with: "")
                        .lowercased()

                    items.append(SymbolItem(char: char, name: lowerName, category: category))
                }
            }
            result[category] = items
        }
        return result
    }()

    static let allSymbols: [SymbolItem] = {
        Category.allCases.flatMap { catalogByCategory[$0] ?? [] }
    }()
}
