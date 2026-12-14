import SecureTrashCore
import SwiftUI

struct SettingsView: View {
    @Bindable var store: TrashStore

    var body: some View {
        Form {
            Section("Overwrite Strategy") {
                Picker("Erase Method", selection: $store.eraseMethod) {
                    ForEach(EraseMethod.allCases) { method in
                        Text(method.displayName).tag(method)
                    }
                }
                .pickerStyle(.radioGroup)

                Text(store.eraseMethod.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Drop Behavior") {
                Picker("When Files Are Dropped", selection: $store.behaviorMode) {
                    ForEach(DropBehaviorMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)

                Text(store.behaviorMode.descriptionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Window") {
                Toggle("Keep SecureTrash window floating above other apps", isOn: $store.alwaysOnTop)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 360)
        .padding(8)
    }
}
