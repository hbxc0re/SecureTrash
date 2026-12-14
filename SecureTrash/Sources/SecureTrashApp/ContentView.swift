import AppKit
import SecureTrashCore
import SwiftUI

struct ContentView: View {
    @Bindable var store: TrashStore
    @State private var isDropTargeted = false
    @State private var showSafetyInfo = false

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            ZStack {
                if store.behaviorMode == .holdInBin && !store.stagedItems.isEmpty {
                    queuedListView
                } else {
                    emptyDropZoneView
                }

                FileDropOverlay(isTargeted: $isDropTargeted) { urls in
                    store.handleIncomingURLs(urls)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        isDropTargeted ? Color.red : Color.clear,
                        style: StrokeStyle(lineWidth: 2.5, dash: [7, 5])
                    )
                    .padding(8)
                    .animation(.easeInOut(duration: 0.15), value: isDropTargeted)
            )

            if store.isErasing, let progress = store.progress {
                progressBanner(progress)
            } else if let status = store.lastStatusMessage {
                statusBanner(status, isError: store.lastStatusIsError)
            }

            Divider()
            bottomBar
        }
        .frame(minWidth: 340, minHeight: 380)
        .onAppear {
            store.applyWindowLevel()
        }
        .alert("Permanently Shred Secure Trash?", isPresented: $store.showEmptyConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Shred Permanently", role: .destructive) {
                store.emptyBinNow()
            }
        } message: {
            let size = ByteCountFormatter.string(fromByteCount: store.totalQueuedBytes, countStyle: .file)
            Text("This will overwrite (\(store.eraseMethod.displayName)) and permanently delete \(store.stagedItems.count) item(s) (\(store.totalQueuedFiles) files, \(size)). This cannot be undone.")
        }
        .alert("Permanently Shred Dropped Items?", isPresented: $store.showInstantConfirm) {
            Button("Cancel", role: .cancel) {
                store.cancelInstantShred()
            }
            Button("Shred Permanently", role: .destructive) {
                store.confirmInstantShred()
            }
        } message: {
            let totalBytes = store.pendingInstantItems.reduce(Int64(0)) { $0 + $1.sizeBytes }
            let size = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
            Text("Overwrite (\(store.eraseMethod.displayName)) and permanently delete \(store.pendingInstantItems.count) item(s) (\(size))? This cannot be undone.")
        }
        .alert("SecureTrash Notice", isPresented: Binding(
            get: { store.alertMessage != nil },
            set: { if !$0 { store.alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {
                store.alertMessage = nil
            }
        } message: {
            Text(store.alertMessage ?? "")
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash.slash.fill")
                .font(.title3)
                .foregroundStyle(.red)

            VStack(alignment: .leading, spacing: 1) {
                Text("SecureTrash")
                    .font(.headline)
                Text(store.eraseMethod.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Picker("", selection: $store.behaviorMode) {
                Text("Bin").tag(DropBehaviorMode.holdInBin)
                Text("Instant").tag(DropBehaviorMode.instantWithConfirm)
                Text("Auto").tag(DropBehaviorMode.instantImmediate)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 170)
            .help("Bin: stage files before shredding. Instant: prompt on drop. Auto: shred immediately on drop.")

            Button {
                store.alwaysOnTop.toggle()
            } label: {
                Image(systemName: store.alwaysOnTop ? "pin.fill" : "pin")
                    .foregroundStyle(store.alwaysOnTop ? .red : .secondary)
            }
            .buttonStyle(.borderless)
            .help(store.alwaysOnTop ? "Unpin window from floating on top" : "Keep window floating on top")

            Button {
                showSafetyInfo.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("About secure erase on macOS APFS & SSDs")
            .popover(isPresented: $showSafetyInfo, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("How SecureTrash Works")
                        .font(.headline)
                    Text("SecureTrash overwrites file contents using your chosen pass pattern, flushes disk caches (F_FULLFSYNC), truncates to 0 bytes, renames to a random filename, and unlinks.")
                        .font(.caption)
                    Text("APFS & SSD Note: Apple removed `srm` and made `rm -P` a no-op because modern SSD wear-leveling and APFS copy-on-write may retain previous flash blocks or snapshots. Enabling FileVault full-disk encryption is recommended alongside file shredding.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(width: 300)
            }

            SettingsLink {
                Image(systemName: "gearshape")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Open SecureTrash Settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var emptyDropZoneView: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(isDropTargeted ? Color.red.opacity(0.18) : Color.secondary.opacity(0.09))
                    .frame(width: 108, height: 108)

                Image(systemName: isDropTargeted ? "flame.fill" : "trash.slash.circle.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(isDropTargeted ? .red : .red.opacity(0.85))
                    .scaleEffect(isDropTargeted ? 1.08 : 1.0)
                    .animation(.spring(duration: 0.25), value: isDropTargeted)
            }

            VStack(spacing: 4) {
                Text(isDropTargeted ? "Drop to Stage or Shred" : "Drag & Drop Files or Folders Here")
                    .font(.title3.weight(.semibold))
                Text(store.behaviorMode.descriptionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            Button {
                store.openFilePicker()
            } label: {
                Label("Choose Files…", systemImage: "plus.circle")
            }
            .controlSize(.regular)
            .disabled(store.isErasing)

            Text("Tip: You can also drop files directly onto the SecureTrash icon in your Dock.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var queuedListView: some View {
        VStack(spacing: 0) {
            HStack {
                let totalSize = ByteCountFormatter.string(fromByteCount: store.totalQueuedBytes, countStyle: .file)
                Text("\(store.stagedItems.count) queued (\(store.totalQueuedFiles) files • \(totalSize))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add…") {
                    store.openFilePicker()
                }
                .buttonStyle(.link)
                .font(.caption)
                .disabled(store.isErasing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.05))

            List {
                ForEach(store.stagedItems) { item in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.standardizedPath))
                            .resizable()
                            .frame(width: 28, height: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.body.weight(.medium))
                                .lineLimit(1)
                            Text(item.url.deletingLastPathComponent().path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file))
                                .font(.caption.monospacedDigit())
                            if item.isDirectory {
                                Text("\(item.fileCount) files")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else if item.isSymlink {
                                Text("Symlink")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Button {
                            store.removeFromBin(item)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Remove from Secure Trash without deleting")
                        .disabled(store.isErasing)
                    }
                    .padding(.vertical, 3)
                }
            }
            .listStyle(.inset)
        }
    }

    private func progressBanner(_ progress: EraseProgress) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(progress.currentItemName.isEmpty
                     ? "Finalizing…"
                     : "Shredding \(progress.currentItemName) (Pass \(progress.currentPass)/\(progress.totalPasses))")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer()
                Button("Cancel") {
                    store.cancelActiveErase()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            ProgressView(value: progress.fractionCompleted)
                .progressViewStyle(.linear)
                .tint(.red)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.08))
    }

    private func statusBanner(_ message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")
                .foregroundStyle(isError ? .orange : .green)
            Text(message)
                .font(.caption)
                .lineLimit(2)
            Spacer()
            Button {
                store.lastStatusMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background((isError ? Color.orange : Color.green).opacity(0.08))
    }

    private var bottomBar: some View {
        HStack {
            if store.behaviorMode == .holdInBin {
                Button("Clear List") {
                    store.clearBinWithoutDeleting()
                }
                .disabled(store.stagedItems.isEmpty || store.isErasing)

                Spacer()

                Button(role: .destructive) {
                    store.confirmEmptyBin()
                } label: {
                    Label(
                        store.isErasing ? "Shredding…" : "Empty Secure Trash",
                        systemImage: "flame.fill"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(store.stagedItems.isEmpty || store.isErasing)
            } else {
                Text("Drop files anywhere above to shred using \(store.eraseMethod.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
