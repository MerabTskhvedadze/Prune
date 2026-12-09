#if os(macOS)
import PruneCore
import PruneEngine
import SwiftUI

/// Settings window covering Tier 1 rules, app allowlist, privacy guarantees, and Tier 2 local backends.
public struct SettingsView<Model: PruneAppViewModel>: View {
    @Bindable private var model: Model
    @State private var customBundleID = ""
    @State private var customSite = ""
    @State private var addMessage: String?

    public init(model: Model) {
        self.model = model
    }

    public var body: some View {
        TabView {
            generalTab
                .tabItem { Label("Compression", systemImage: "scissors") }

            allowlistTab
                .tabItem { Label("AI Sessions", systemImage: "app.badge.checkmark") }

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
            Text("Prune watches only AI sessions. Password managers, secure fields and terminals are blocked.")
                .font(.caption)
                .foregroundStyle(.secondary)

            List {
                ForEach(AppCategory.allCases, id: \.self) { category in
                    Section(category.rawValue) {
                        ForEach(AppPolicy.defaultAllowlist.filter { $0.category == category }) { app in
                            allowlistToggle("\(app.displayName)  (\(app.bundleID))", bundleID: app.bundleID)
                        }
                    }
                }
                if !addedApps.isEmpty {
                    Section("Added AI Apps") {
                        ForEach(addedApps, id: \.self) { bundleID in
                            allowlistToggle(bundleID, bundleID: bundleID)
                        }
                    }
                }
                Section("AI Sites") {
                    Text(AppPolicy.defaultAISites.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(model.addedAISites, id: \.self) { site in
                        HStack {
                            Text(site)
                            Spacer()
                            Button("Remove") {
                                model.addedAISites.removeAll { $0 == site }
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)

            HStack {
                TextField("Add an AI app (bundle ID, e.g. com.example.app)", text: $customBundleID)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    let trimmed = customBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                    if AppPolicy.isKnownTerminal(bundleID: trimmed) {
                        addMessage = "Terminals are not supported yet."
                    } else if AppPolicy.isDeniedPasswordManager(bundleID: trimmed) {
                        addMessage = "Password managers are blocked."
                    } else {
                        model.allowlistedBundleIDs.insert(trimmed)
                        addMessage = nil
                        customBundleID = ""
                    }
                }
                .disabled(customBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            HStack {
                TextField("Add an AI site (e.g. chat.example.com)", text: $customSite)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    guard let host = AppPolicy.normalizedSiteHost(customSite) else {
                        addMessage = "Enter a site such as chat.example.com."
                        return
                    }
                    if !AppPolicy.isAISite(host: host, sites: AppPolicy.defaultAISites + model.addedAISites) {
                        model.addedAISites.append(host)
                    }
                    addMessage = nil
                    customSite = ""
                }
                .disabled(customSite.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let addMessage {
                Text(addMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    /// Apps that the user added with "Add an AI app" (not in the built-in list).
    private var addedApps: [String] {
        model.allowlistedBundleIDs.subtracting(AppPolicy.defaultAllowlistedBundleIDs).sorted()
    }

    private func allowlistToggle(_ title: String, bundleID: String) -> some View {
        Toggle(
            title,
            isOn: Binding(
                get: { model.allowlistedBundleIDs.contains(bundleID) },
                set: { _ in model.toggleAllowlist(for: bundleID) }
            )
        )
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
