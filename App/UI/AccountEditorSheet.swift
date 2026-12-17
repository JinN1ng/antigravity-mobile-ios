import SwiftUI

struct AccountEditorSheet: View {
    @ObservedObject var accountStore: AccountStore
    let existingProfile: AccountProfile?
    let onSaved: (AccountProfile) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var displayName: String
    @State private var emailHint: String
    @State private var colorTag: AccountColorTag
    @State private var planTier: AccountPlanTier
    private let preservedStartDestination: RemoteDestination
    private let preservedViewportPreference: ViewportPreference

    @MainActor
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
        _colorTag = State(initialValue: existingProfile?.colorTag ?? accountStore.nextUnusedColorTag())
        _planTier = State(initialValue: existingProfile?.quotaTracker.planTier ?? .ultra)
        self.preservedStartDestination = existingProfile?.startDestination ?? .remoteControl
        self.preservedViewportPreference = existingProfile?.viewportPreference ?? .mobile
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

    private var canSave: Bool {
        !trimmedDisplayName.isEmpty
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
                planSection
            }
            .navigationTitle(existingProfile == nil ? "添加账号" : "编辑账号")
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

                    HStack(spacing: 6) {
                        if let hint = trimmedEmailHint {
                            Text(hint)
                                .font(.caption)
                                .foregroundStyle(palette.secondaryText)
                                .lineLimit(1)
                        }
                        Text(planTier.shortLabel)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(palette.tonalHighlightText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.tonalHighlight, in: Capsule())
                    }
                }

                Spacer()
            }
            .padding(.vertical, 4)
        }
    }

    private var identitySection: some View {
        Section {
            TextField("名称", text: $displayName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()

            TextField("备注/邮箱（可选）", text: $emailHint)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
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

    private var planSection: some View {
        Section("套餐") {
            Picker("套餐", selection: $planTier) {
                ForEach(AccountPlanTier.allCases) { tier in
                    Text(tier.shortLabel).tag(tier)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private func saveProfile() {
        guard !trimmedDisplayName.isEmpty else { return }

        if var updated = existingProfile {
            updated.displayName = trimmedDisplayName
            updated.emailHint = trimmedEmailHint
            updated.colorTag = colorTag
            updated.startDestination = preservedStartDestination
            updated.viewportPreference = preservedViewportPreference
            updated.launchMode = .embeddedContainer
            let now = Date()
            var shouldCancelReminder = false
            if let target = updated.quotaTracker.resetTargetDate, target <= now {
                updated.quotaTracker.remainingPercent = 100
                updated.quotaTracker.resetTargetDate = nil
                shouldCancelReminder = true
            }
            updated.quotaTracker.planTier = planTier
            if !planTier.supportsFiveHourWindow {
                updated.quotaTracker.resetTargetDate = nil
                shouldCancelReminder = true
            }
            if shouldCancelReminder {
                QuotaNotificationManager.cancelRefreshReminder(for: updated.id)
            }
            updated.quotaTracker.updatedAt = now
            updated.updatedAt = now
            accountStore.updateProfile(updated)
            onSaved(updated)
        } else {
            let created = accountStore.addProfile(
                displayName: trimmedDisplayName,
                emailHint: trimmedEmailHint,
                colorTag: colorTag,
                startDestination: .remoteControl,
                viewportPreference: .mobile,
                launchMode: .embeddedContainer,
                quotaTracker: AccountQuotaTracker(planTier: planTier)
            )
            onSaved(created)
        }

        dismiss()
    }
}
