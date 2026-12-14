import AppKit
import Observation
import SecureTrashCore

enum DropBehaviorMode: String, CaseIterable, Identifiable, Codable {
    case holdInBin
    case instantWithConfirm
    case instantImmediate

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .holdInBin:
            return "Bin Mode"
        case .instantWithConfirm:
            return "Instant (Confirm)"
        case .instantImmediate:
            return "Instant (No Prompt)"
        }
    }

    var descriptionText: String {
        switch self {
        case .holdInBin:
            return "Hold dropped items in the Secure Trashcan until you click Empty Secure Trash."
        case .instantWithConfirm:
            return "Ask for confirmation immediately when files are dropped, then shred."
        case .instantImmediate:
            return "Immediately overwrite and erase files as soon as they are dropped."
        }
    }
}

@MainActor
@Observable
final class TrashStore {
    private enum DefaultsKey {
        static let eraseMethod = "SecureTrash.eraseMethod"
        static let behaviorMode = "SecureTrash.behaviorMode"
        static let alwaysOnTop = "SecureTrash.alwaysOnTop"
        static let stagedPaths = "SecureTrash.stagedPaths"
    }

    var stagedItems: [StagedTrashItem] = [] {
        didSet {
            persistStagedPaths()
            updateDockAppearance()
        }
    }

    var eraseMethod: EraseMethod {
        didSet {
            UserDefaults.standard.set(eraseMethod.rawValue, forKey: DefaultsKey.eraseMethod)
        }
    }

    var behaviorMode: DropBehaviorMode {
        didSet {
            UserDefaults.standard.set(behaviorMode.rawValue, forKey: DefaultsKey.behaviorMode)
        }
    }

    var alwaysOnTop: Bool {
        didSet {
            UserDefaults.standard.set(alwaysOnTop, forKey: DefaultsKey.alwaysOnTop)
            applyWindowLevel()
        }
    }

    var isErasing = false {
        didSet {
            updateDockAppearance()
        }
    }

    var progress: EraseProgress?
    var lastStatusMessage: String?
    var lastStatusIsError = false
    var alertMessage: String?
    var pendingInstantItems: [StagedTrashItem] = []
    var showInstantConfirm = false
    var showEmptyConfirm = false

    private let eraser = SecureEraser()
    private var activeEraseTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        if let rawMethod = defaults.string(forKey: DefaultsKey.eraseMethod),
           let parsedMethod = EraseMethod(rawValue: rawMethod) {
            self.eraseMethod = parsedMethod
        } else {
            self.eraseMethod = .onePassRandom
        }

        if let rawMode = defaults.string(forKey: DefaultsKey.behaviorMode),
           let parsedMode = DropBehaviorMode(rawValue: rawMode) {
            self.behaviorMode = parsedMode
        } else {
            self.behaviorMode = .holdInBin
        }

        self.alwaysOnTop = defaults.bool(forKey: DefaultsKey.alwaysOnTop)

        if let savedPaths = defaults.stringArray(forKey: DefaultsKey.stagedPaths) {
            let urls = savedPaths.map { URL(fileURLWithPath: $0) }
            let restored = urls.compactMap { try? PathSafety.inspect(url: $0) }
            self.stagedItems = restored
        }

        updateDockAppearance()
    }

    var totalQueuedBytes: Int64 {
        stagedItems.reduce(0) { $0 + $1.sizeBytes }
    }

    var totalQueuedFiles: Int {
        stagedItems.reduce(0) { $0 + $1.fileCount }
    }

    func handleIncomingURLs(_ urls: [URL]) {
        guard !isErasing else {
            alertMessage = "Secure Trash is currently shredding files. Please wait until it finishes."
            return
        }

        var accepted: [StagedTrashItem] = []
        var rejections: [String] = []
        let existingPaths = Set(stagedItems.map(\.standardizedPath))

        for url in urls {
            let standardized = url.standardizedFileURL
            if behaviorMode == .holdInBin && existingPaths.contains(standardized.path) {
                continue
            }
            if accepted.contains(where: { $0.standardizedPath == standardized.path }) {
                continue
            }

            do {
                let item = try PathSafety.inspect(url: standardized)
                accepted.append(item)
            } catch {
                rejections.append(error.localizedDescription)
            }
        }

        if !rejections.isEmpty {
            alertMessage = rejections.joined(separator: "\n")
        }

        guard !accepted.isEmpty else { return }

        switch behaviorMode {
        case .holdInBin:
            stagedItems.append(contentsOf: accepted)
            lastStatusMessage = "Added \(accepted.count) item(s) to Secure Trash."
            lastStatusIsError = false
        case .instantWithConfirm:
            pendingInstantItems = accepted
            showInstantConfirm = true
        case .instantImmediate:
            shred(items: accepted, removeFromStageOnSuccess: false)
        }
    }

    func removeFromBin(_ item: StagedTrashItem) {
        stagedItems.removeAll { $0.id == item.id }
    }

    func clearBinWithoutDeleting() {
        stagedItems.removeAll()
        lastStatusMessage = "Cleared Secure Trash list (no files were deleted)."
        lastStatusIsError = false
    }

    func confirmEmptyBin() {
        guard !stagedItems.isEmpty else { return }
        showEmptyConfirm = true
    }

    func emptyBinNow() {
        shred(items: stagedItems, removeFromStageOnSuccess: true)
    }

    func confirmInstantShred() {
        let items = pendingInstantItems
        pendingInstantItems = []
        shred(items: items, removeFromStageOnSuccess: false)
    }

    func cancelInstantShred() {
        pendingInstantItems = []
    }

    func cancelActiveErase() {
        activeEraseTask?.cancel()
    }

    func openFilePicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = behaviorMode == .holdInBin ? "Add to Secure Trash" : "Select to Shred"
        panel.message = "Choose files or folders to securely erase."

        if panel.runModal() == .OK {
            handleIncomingURLs(panel.urls)
        }
    }

    func applyWindowLevel() {
        for window in NSApp.windows where window.title == "SecureTrash" || window.identifier?.rawValue.hasPrefix("main-trash-window") == true {
            window.level = alwaysOnTop ? .floating : .normal
        }
    }

    private func shred(items: [StagedTrashItem], removeFromStageOnSuccess: Bool) {
        guard !items.isEmpty, !isErasing else { return }

        isErasing = true
        progress = nil
        lastStatusMessage = nil
        lastStatusIsError = false

        let urls = items.map(\.url)
        let method = eraseMethod

        activeEraseTask = Task {
            let report = await eraser.erase(urls: urls, method: method) { [weak self] update in
                Task { @MainActor in
                    self?.progress = update
                }
            }

            if removeFromStageOnSuccess {
                let erasedSet = Set(report.erasedItems.map(\.standardizedFileURL.path))
                stagedItems.removeAll { erasedSet.contains($0.standardizedPath) }
            }

            isErasing = false
            progress = nil
            activeEraseTask = nil

            let byteText = ByteCountFormatter.string(fromByteCount: report.bytesOverwritten, countStyle: .file)
            if report.wasCancelled {
                lastStatusMessage = "Cancelled after shredding \(report.filesShredded) file(s) (\(byteText))."
                lastStatusIsError = true
            } else if !report.failures.isEmpty {
                let firstError = report.failures.first?.errorMessage ?? "Unknown error"
                lastStatusMessage = "Shredded \(report.filesShredded) file(s), \(report.failures.count) failed: \(firstError)"
                lastStatusIsError = true
                alertMessage = report.failures
                    .map { "\($0.url.lastPathComponent): \($0.errorMessage)" }
                    .joined(separator: "\n")
            } else {
                lastStatusMessage = "Securely erased \(report.filesShredded) file(s) (\(byteText) overwritten)."
                lastStatusIsError = false
                NSSound(named: "Glass")?.play()
            }
        }
    }

    private func persistStagedPaths() {
        let paths = stagedItems.map(\.standardizedPath)
        UserDefaults.standard.set(paths, forKey: DefaultsKey.stagedPaths)
    }

    func updateDockAppearance() {
        NSApp.applicationIconImage = DockIconRenderer.makeIcon(
            itemCount: stagedItems.count,
            isErasing: isErasing
        )
        NSApp.dockTile.badgeLabel = stagedItems.isEmpty ? nil : "\(stagedItems.count)"
    }
}
