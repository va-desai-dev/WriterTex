import SwiftUI

extension CiteTexInbox {
    /// WriterTex's own App Group, so captures from TypeNBash's extension never
    /// land here. Keep this line, the extension's copy, and both entitlements
    /// files identical.
    static let writerTexAppGroup = "URGQW7YQ67.group.VD.WriterTex"

    /// Tests opt in explicitly; macOS also sets CFFIXED_USER_HOME for sandboxed apps.
    static var writerTex: CiteTexInbox? {
        #if DEBUG
        if let directory = ProcessInfo.processInfo.environment["WRITERTEX_TEST_CITETEX_INBOX"] {
            return CiteTexInbox(directory: URL(fileURLWithPath: directory))
        }
        #endif
        return CiteTexInbox(appGroup: writerTexAppGroup)
    }
}

/// Every open project's bibliography, and which one Safari captures land in.
///
/// There is one CiteTex inbox and possibly several open projects. Rather than
/// guessing from which window was key last, the user picks the target from
/// the menu bar, which stays reachable while they are in Safari.
@MainActor
@Observable
final class CiteTexTargets {
    static let shared = CiteTexTargets()

    struct Target: Identifiable {
        let id: UUID
        var projectName: String
        weak var library: BibLibrary?
    }

    private(set) var targets: [Target] = []

    /// The target that receives captures. Bound to the menu bar picker.
    var activeID: UUID? {
        didSet {
            guard activeID != oldValue else { return }
            targets.first { $0.id == activeID }?.library?.becomeCaptureTarget()
            if let id = targets.first(where: { $0.id == activeID })?.library?.managedID {
                UserDefaults.standard.set(id.uuidString, forKey: "WriterTex.captureLibrary")
            }
        }
    }

    private init() {}

    /// Lists a project's library. The first one listed receives captures
    /// until the user picks another.
    @discardableResult
    func register(_ library: BibLibrary, projectName: String, id: UUID = UUID(), activate: Bool = true) -> UUID {
        targets.removeAll { $0.library == nil }
        let target = Target(id: id, projectName: projectName, library: library)
        targets.append(target)
        if activate { restorePreferredTarget() }
        return target.id
    }

    func restorePreferredTarget() {
        guard activeID == nil || !targets.contains(where: { $0.id == activeID }) else { return }
        let preferred = UserDefaults.standard.string(forKey: "WriterTex.captureLibrary").flatMap(UUID.init(uuidString:))
        activeID = targets.first(where: { $0.id == preferred })?.id ?? targets.first?.id
    }

    /// A manuscript saved under a new name keeps its place in the menu.
    func rename(_ id: UUID, to projectName: String) {
        guard let index = targets.firstIndex(where: { $0.id == id }) else { return }
        targets[index].projectName = projectName
    }

    /// Removes a closed project. If it was the target, captures move to the
    /// next open project instead of waiting for one that is gone.
    func unregister(_ id: UUID) {
        targets.removeAll { $0.id == id || $0.library == nil }
        if !targets.contains(where: { $0.id == activeID }) {
            activeID = targets.first?.id
        }
    }
}

/// The menu bar's Safari menu: which open project's .bib CiteTex fills.
struct CiteTexMenu: View {
    @Bindable var targets: CiteTexTargets

    var body: some View {
        Picker("Send Safari Citations To", selection: $targets.activeID) {
            ForEach(targets.targets) { target in
                if let library = target.library {
                    CiteTexTargetLabel(projectName: target.projectName, library: library)
                        .tag(Optional(target.id))
                }
            }
        }
        .pickerStyle(.inline)
    }
}

/// Observes the library so the row follows the project's current .bib.
private struct CiteTexTargetLabel: View {
    let projectName: String
    @ObservedObject var library: BibLibrary

    var body: some View {
        if let displayName = library.displayName {
            Text("\(projectName) — \(displayName)")
        } else {
            Text("\(projectName) — no bibliography chosen")
        }
    }
}
