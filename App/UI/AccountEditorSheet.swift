import SwiftUI
import UIKit

struct AccountEditorSheet: View {
    private enum StartDestinationChoice: String, CaseIterable, Identifiable {
        case remoteControl
        case remoteAgents
        case customHandoff

        var id: String { rawValue }

        var title: String {
            switch self {
            case .remoteControl: return "Remote Control"
            case .remoteAgents: return "Remote Agents"
            case .customHandoff: return "自定义 CLI 链接"
            }
        }

        var subtitle: String {
            switch self {
            case .remoteControl: return "https://antigravity.google.com/"
            case .remoteAgents: return "https://antigravity.google.com/remote"
            case .customHandoff: return "https://antigravity.google.com/r/..."
            }
        }
    }

    @ObservedObject var accountStore: AccountStore
    let existingProfile: AccountProfile?
    let onSaved: (AccountProfile) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var displayName: String
    @State private var emailHint: String
    @State private var colorTag: AccountColorTag
    @State private var destinationChoice: StartDestinationChoice
    @State private var customURLText: String
    private let preservedViewportPreference: ViewportPreference

    init(
        accountStore: AccountStore,
        existingProfile: AccountProfile? = nil,
        onSaved: @escaping (AccountProfile) -> Void
    ) {
        self.accountStore = accountStore
        self.existingProfile = existingProfile
        self.onSaved = onSaved

        _displayName = State(initialValue: existingProfile?.displayName ?? "")
        _emailHint = State(initialValue: existingProfile?.emailHint ?? "")
        _colorTag = State(initialValue: existingProfile?.colorTag ?? .blue)
        self.preservedViewportPreference = existingProfile?.viewportPreference ?? .mobile

        switch existingProfile?.startDestination {
        case .remoteAgents:
            _destinationChoice = State(initialValue: .remoteAgents)
            _customURLText = State(initialValue: "")
        case .customHandoff(let url):
            _destinationChoice = State(initialValue: .customHandoff)
            _customURLText = State(initialValue: url.absoluteString)
        default:
            _destinationChoice = State(initialValue: .remoteControl)
            _customURLText = State(initialValue: "")
        }
    }

    private var palette: AntigravityPalette {
        AntigravityTheme.palette(for: colorScheme)
    }

    private var trimmedDisplayName: String {
        displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedEmailHint: String? {
        let trimmed = emailHint.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var customURLValidation: Result<URL, RemoteURLValidationError>? {
        guard destinationChoice == .customHandoff else { return nil }
        let trimmed = customURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.emptyInput) }
        return RemoteURLValidator.validateHandoffURL(trimmed)
    }

    private var resolvedDestination: RemoteDestination? {
        switch destinationChoice {
        case .remoteControl:
            return .remoteControl
        case .remoteAgents:
            return .remoteAgents
        case .customHandoff:
            if case .success(let url) = customURLValidation {
                return .customHandoff(url)
            }
            return nil
        }
    }

    private var canSave: Bool {
        !trimmedDisplayName.isEmpty && resolvedDestination != nil
    }

    private var previewInitials: String {
        let candidate = trimmedDisplayName.isEmpty ? "A" : trimmedDisplayName
        let parts = candidate.split(whereSeparator: { $0.isWhitespace })
        if parts.count >= 2, let first = parts[0].first, let second = parts[1].first {
            return String([first, second]).uppercased()
        }
        return String(candidate.prefix(1)).uppercased()
    }

    var body: some View {
        NavigationStack {
            Form {
                previewSection
                identitySection
                colorSection
                destinationSection
            }
            .navigationTitle(existingProfile == nil ? "添加新账号" : "编辑账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existingProfile == nil ? "创建并登录" : "保存") { saveProfile() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
        }
    }

    private var previewSection: some View {
        Section {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(colorTag.color(for: colorScheme))
                        .frame(width: 44, height: 44)
                    Text(previewInitials)
                        .font(.headline)
                        .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(trimmedDisplayName.isEmpty ? "新账号" : trimmedDisplayName)
                        .font(.headline)
                        .foregroundStyle(palette.primaryText)
                    Text(trimmedEmailHint ?? destinationChoice.subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }

                Spacer()
            }
            .padding(.vertical, 4)
        }
    }

    private var identitySection: some View {
        Section {
            TextField("账号名称（如：工作、个人小号）", text: $displayName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()

            TextField("备注或邮箱（可选）", text: $emailHint)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } header: {
            Text("账号信息")
        } footer: {
            Text("创建后将立即打开独立登录空间并加载 antigravity.google.com，本应用绝不保存密码。")
        }
    }

    private var colorSection: some View {
        Section("色标") {
            HStack(spacing: 14) {
                ForEach(AccountColorTag.allCases) { tag in
                    let isSelected = tag == colorTag
                    Button {
                        colorTag = tag
                    } label: {
                        ZStack {
                            Circle()
                                .fill(tag.color(for: colorScheme))
                                .frame(width: 34, height: 34)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.caption.bold())
                                    .foregroundStyle(colorScheme == .dark ? Color.black : Color.white)
                            }
                        }
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    isSelected ? palette.primaryText : Color.clear,
                                    lineWidth: 2
                                )
                                .frame(width: 40, height: 40)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tag.displayName)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    private var destinationSection: some View {
        Section {
            Picker("默认起始页", selection: $destinationChoice) {
                ForEach(StartDestinationChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .pickerStyle(.segmented)

            if destinationChoice == .customHandoff {
                HStack(spacing: 8) {
                    TextField("https://antigravity.google.com/r/...", text: $customURLText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button("粘贴") {
                        if let clip = UIPasteboard.general.string {
                            customURLText = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if let validation = customURLValidation {
                    switch validation {
                    case .success(let url):
                        Label(
                            RemoteURLValidator.isCLIInteractiveHandoffURL(url)
                                ? "已校验 CLI 交接深链"
                                : "已校验官方 Antigravity 链接",
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(palette.successAccent)
                    case .failure(let error):
                        Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(palette.errorAccent)
                    }
                }
            } else {
                Text(destinationChoice.subtitle)
                    .font(.caption.monospaced())
                    .foregroundStyle(palette.secondaryText)
            }
        } header: {
            Text("启动目标")
        } footer: {
            Text("自定义起始页仅允许 https://antigravity.google.com/ 域名。")
        }
    }

    private func saveProfile() {
        guard let destination = resolvedDestination, !trimmedDisplayName.isEmpty else { return }

        if var updated = existingProfile {
            updated.displayName = trimmedDisplayName
            updated.emailHint = trimmedEmailHint
            updated.colorTag = colorTag
            updated.startDestination = destination
            updated.viewportPreference = preservedViewportPreference
            updated.launchMode = .embeddedContainer
            updated.updatedAt = Date()
            accountStore.updateProfile(updated)
            onSaved(updated)
        } else {
            let created = accountStore.addProfile(
                displayName: trimmedDisplayName,
                emailHint: trimmedEmailHint,
                colorTag: colorTag,
                startDestination: destination,
                viewportPreference: .mobile,
                launchMode: .embeddedContainer
            )
            onSaved(created)
        }

        dismiss()
    }
}
