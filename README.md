# SecureTrash (macOS)

<img width="442" height="511" alt="Screen Shot 2026-12-13 at 10 45 59 PM" src="https://github.com/user-attachments/assets/174df1d2-4b2a-4384-973a-4dc282db3a07" />

A native macOS "second trashcan" app for dragging and dropping files or folders to securely overwrite and permanently delete them.

## Features

- **Second Trashcan Workflow**:
  - **Bin Mode (default)**: Drag files or folders into the drop window or onto the **Dock icon** to queue them, inspect sizes and counts, remove any item without deleting it, and click **Empty Secure Trash** when ready.
  - **Instant / Auto Modes**: Optionally prompt on drop or shred immediately on drop.
  - **Dock Integration**: Accepts Finder drag-and-drop directly onto the Dock icon, displays a live queued-item badge, and switches the Dock icon between empty and full states.
  - **Always-on-Top Pin**: Pin the drop window above other apps while organizing files in Finder.
- **Native Overwrite Engine (`SecureTrashCore`)**:
  - Selectable pass strategies: **1-Pass Random** (default), **1-Pass Zero**, **3-Pass DoD-Style**, and **7-Pass Thorough**.
  - Overwrites regular files in 1 MiB chunks, calls `fcntl(fd, F_FULLFSYNC)` to flush write caches, truncates to 0 bytes, renames to a random filename, and `unlink`s.
  - Recursively processes directories bottom-up and safely unlinks symlinks without touching their targets.
  - Refuses protected system and user root folders (`/`, `/System`, `/Applications`, `~`, `~/Desktop`, etc.).

## Important macOS APFS & SSD Note

Apple removed `srm` and made `rm -P` a no-op on modern macOS (`man rm`) because APFS copy-on-write and SSD wear-leveling prevent user-space programs from guaranteeing that physical flash blocks are overwritten in place. Use **FileVault** full-disk encryption alongside file shredding for strong data protection.

## Build & Test

```bash
cd SecureTrash
swift test
./scripts/build_app.sh
```

The built app bundle is output to `SecureTrash/build/SecureTrash.app`, which you can drag to `/Applications` and keep in your Dock.
