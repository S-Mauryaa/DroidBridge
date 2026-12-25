import SwiftUI
import DroidBridgeCore

private final class DialogInputState: ObservableObject {
    @Published var text: String = ""
}

struct DialogSheetView: View {
    @ObservedObject var viewModel: AppViewModel
    let dialog: PendingDialog
    @Environment(\.dismiss) private var dismiss
    @StateObject private var input = DialogInputState()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch dialog.kind {
            case .newFolder(let location, let parentPath):
                HStack(spacing: 10) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 22))
                        .foregroundStyle(location == .android ? DroidTheme.androidGreen : DroidTheme.macBlue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New Folder")
                            .font(.headline)
                        Text(location == .android ? "Android · \(parentPath)" : "Mac · \(parentPath)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                }
                TextField("Folder name", text: $input.text)
                    .textFieldStyle(.roundedBorder)
                    .focused($isInputFocused)
                    .onSubmit { commitNewFolder(location: location, parentPath: parentPath) }

                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Create") { commitNewFolder(location: location, parentPath: parentPath) }
                        .buttonStyle(.borderedProminent)
                        .disabled(input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .keyboardShortcut(.defaultAction)
                }

            case .rename(let item):
                HStack(spacing: 10) {
                    Image(systemName: DroidTheme.iconName(for: item))
                        .font(.system(size: 22))
                        .foregroundStyle(DroidTheme.iconColor(for: item))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rename")
                            .font(.headline)
                        Text(item.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                TextField("New name", text: $input.text)
                    .textFieldStyle(.roundedBorder)
                    .focused($isInputFocused)
                    .onSubmit { commitRename(item: item) }

                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Rename") { commitRename(item: item) }
                        .buttonStyle(.borderedProminent)
                        .disabled(input.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .keyboardShortcut(.defaultAction)
                }

            case .delete(let items):
                let isMac = items.first?.location == .mac
                HStack(spacing: 12) {
                    Image(systemName: isMac ? "trash.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(isMac ? Color.secondary : Color.red)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(isMac
                             ? "Move \(items.count == 1 ? "“\(items[0].name)”" : "\(items.count) items") to Trash?"
                             : "Delete \(items.count == 1 ? "“\(items[0].name)”" : "\(items.count) items") from Android?")
                            .font(.headline)
                        Text(isMac
                             ? "You can restore these later from the macOS Trash."
                             : "Files deleted on Android are removed permanently and cannot be undone.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(isMac ? "Move to Trash" : "Delete Permanently", role: .destructive) {
                        viewModel.performDelete(items: items)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isMac ? .accentColor : .red)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 400)
        .onAppear {
            if case .rename(let item) = dialog.kind {
                input.text = item.name
            } else if case .newFolder = dialog.kind {
                input.text = "New Folder"
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isInputFocused = true
            }
        }
    }

    private func commitNewFolder(location: FileLocation, parentPath: String) {
        viewModel.performCreateFolder(location: location, parentPath: parentPath, name: input.text)
        dismiss()
    }

    private func commitRename(item: FileItem) {
        viewModel.performRename(item: item, newName: input.text)
        dismiss()
    }
}

struct SettingsPopoverView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Transfer Settings", systemImage: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                Text("No size limit")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DroidTheme.androidGreen)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(DroidTheme.androidGreen.opacity(0.14)))
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Speed Mode")
                    .font(.subheadline.weight(.semibold))
                Picker("Speed Mode", selection: $viewModel.speedMode) {
                    ForEach(TransferSpeedMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                Text(viewModel.speedMode.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("If File Already Exists")
                    .font(.subheadline.weight(.semibold))
                Picker("Conflict Policy", selection: $viewModel.conflictPolicy) {
                    ForEach(TransferConflictPolicy.allCases) { policy in
                        Text(policy.title).tag(policy)
                    }
                }
                .labelsHidden()
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Show hidden files (dotfiles)", isOn: $viewModel.showHiddenFiles)
                Toggle("Preserve timestamps (Android → Mac)", isOn: $viewModel.preserveTimestamps)
                Toggle("Sync only changed files (Mac → Android)", isOn: $viewModel.syncOnlyChanged)
            }
            .font(.system(size: 13))

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ADB Daemon")
                        .font(.caption.weight(.semibold))
                    Text("\(viewModel.adbServerStatus) · Port \(viewModel.adbClient.port)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Restart") {
                    viewModel.restartADBServer()
                }
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}
