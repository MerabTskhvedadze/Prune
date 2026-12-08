#if os(macOS)
import PruneCore
import PruneEngine
import SwiftUI

/// Settings window covering Tier 1 rules, app allowlist, privacy guarantees, and Tier 2 local backends.
public struct SettingsView<Model: PruneAppViewModel>: View {
    @Bindable private var model: Model
    @State private var customBundleID = ""

    public init(model: Model) {
        self.model = model
    }

    public var body: some View {
        TabView {
            generalTab
                .tabItem { Label("Compression", systemImage: "scissors") }

            allowlistTab
                .tabItem { Label("Allowlist", systemImage: "app.badge.checkmark") }

            tier2Tab
                .tabItem { Label("Tier 2 Local AI", systemImage: "cpu") }
        }
        .padding(16)
        .frame(width: 520, height: 420)
        .onAppear {
            model.refreshTier2Availability()
        }
    }

    // MARK: - General / Tier 1 Tab

    private var generalTab: some View {
        Form {
            Section("Live Compression (Tier 1)") {
                Toggle("Enable system-wide prompt suggestions", isOn: $model.isEnabled)

                HStack {
                    Text("Minimum token reduction")
                    Spacer()
                    Text("\(model.minReductionPercent)%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(model.minReductionPercent) },
                        set: { model.minReductionPercent = Int($0.rounded()) }
                    ),
                    in: 5...40,
                    step: 1
                )
            }

            Section("Tier 1 Deterministic Rules") {
                ForEach(RuleCategory.allCases.filter { $0 != .semanticRewrite }, id: \.self) { category in
                    Toggle(
                        category.displayName,
                        isOn: Binding(
                            get: { model.enabledCategories.contains(category) },
                            set: { enabled in
                                if enabled {
                                    model.enabledCategories.insert(category)
                                } else {
                                    model.enabledCategories.remove(category)
                                }
                            }
                        )
                    )
                }
            }

            Section("Safety Invariants (Always On)") {
                Label("Protected zones never modified: fenced/inline code, stack traces, paths, quotes, numbers, flags.", systemImage: "lock.shield")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label("Hard constraints (`must`, `never`, `only`, `do not`) verified before every suggestion.", systemImage: "checkmark.seal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Allowlist Tab

    private var allowlistTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Allow all apps except password managers & secure fields", isOn: $model.allowAllNonDeniedApps)
                .font(.system(size: 12.5, weight: .medium))

            Text("Password managers (1Password, Bitwarden, Apple Passwords, KeePassXC, etc.) and AXSecureTextField inputs are permanently blocked.")
                .font(.caption)
                .foregroundStyle(.secondary)

            List {
                ForEach(AppCategory.allCases, id: \.self) { category in
                    Section(category.rawValue) {
                        ForEach(AppPolicy.defaultAllowlist.filter { $0.category == category }) { app in
                            Toggle(
                                "\(app.displayName)  (\(app.bundleID))",
                                isOn: Binding(
                                    get: { model.allowlistedBundleIDs.contains(app.bundleID) },
                                    set: { _ in model.toggleAllowlist(for: app.bundleID) }
                                )
                            )
                            .disabled(model.allowAllNonDeniedApps)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)

            HStack {
                TextField("Add custom bundle ID (e.g. com.example.app)", text: $customBundleID)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    let trimmed = customBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, !AppPolicy.isDeniedPasswordManager(bundleID: trimmed) else { return }
                    model.allowlistedBundleIDs.insert(trimmed)
                    customBundleID = ""
                }
                .disabled(customBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    // MARK: - Tier 2 Local AI Tab

    private var tier2Tab: some View {
        Form {
            Section("Local Semantic Rewriter (Phase 2 Ready)") {
                Picker("Engine", selection: $model.tier2Preference) {
                    ForEach(Tier2BackendPreference.allCases) { backend in
                        Text(backend.displayName).tag(backend)
                    }
                }

                HStack {
                    Text("Pause trigger delay")
                    Spacer()
                    Text("\(model.tier2PauseDelayMS) ms")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(model.tier2PauseDelayMS) },
                        set: { model.tier2PauseDelayMS = Int($0.rounded()) }
                    ),
                    in: 350...1500,
                    step: 50
                )

                Text("You can also trigger compression manually at any time with ⌥⌘P.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Local Backend Status ($0 Cloud Cost)") {
                LabeledContent("Apple Foundation Models") {
                    Text(model.appleModelsStatus)
                        .foregroundStyle(model.appleModelsStatus == "Ready" ? .green : .secondary)
                }
                LabeledContent("Local Ollama (127.0.0.1)") {
                    Text(model.ollamaStatus)
                        .foregroundStyle(model.ollamaStatus == "Ready" ? .green : .secondary)
                }
                TextField("Ollama Model", text: $model.ollamaModel)
                TextField(
                    "Ollama Port",
                    value: $model.ollamaPort,
                    format: .number.grouping(.never)
                )

                Button("Re-check Local Backends") {
                    model.refreshTier2Availability()
                }
            }
        }
        .formStyle(.grouped)
    }
}
#endif
