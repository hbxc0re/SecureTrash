import AppKit
import SwiftUI

struct FileDropOverlay: NSViewRepresentable {
    @Binding var isTargeted: Bool
    let onDropURLs: ([URL]) -> Void

    func makeNSView(context: Context) -> FileDropNSView {
        let view = FileDropNSView()
        view.onTargetedChanged = { targeted in
            DispatchQueue.main.async {
                self.isTargeted = targeted
            }
        }
        view.onDropURLs = onDropURLs
        return view
    }

    func updateNSView(_ nsView: FileDropNSView, context: Context) {
        nsView.onDropURLs = onDropURLs
    }
}

final class FileDropNSView: NSView {
    var onTargetedChanged: ((Bool) -> Void)?
    var onDropURLs: (([URL]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Let clicks pass through to underlying SwiftUI controls; only handle drags.
        return nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let urls = extractURLs(from: sender.draggingPasteboard)
        let valid = !urls.isEmpty
        onTargetedChanged?(valid)
        return valid ? .move : []
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let urls = extractURLs(from: sender.draggingPasteboard)
        return urls.isEmpty ? [] : .move
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onTargetedChanged?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onTargetedChanged?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onTargetedChanged?(false)
        let urls = extractURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        DispatchQueue.main.async {
            self.onDropURLs?(urls)
        }
        return true
    }

    private func extractURLs(from pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        guard let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] else {
            return []
        }
        return objects.map { $0.standardizedFileURL }
    }
}
