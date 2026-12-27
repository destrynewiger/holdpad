import AppKit
import HoldpadCore
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "General"
    case zones = "Zones & Corners"
    case buttons = "Top Buttons"
    case shapes = "Shapes"
    case perApp = "Per-App Layouts"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .zones: "rectangle.split.3x3"
        case .buttons: "square.grid.3x1.below.line.grid.1x2"
        case .shapes: "scribble.variable"
        case .perApp: "app.badge"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ViewState private var selectedSection: SettingsSection = .general
    @ViewState private var selectedLayoutScopeID: UUID? = nil // nil = Global Layout
    @ViewState private var showingShapeRecorder = false
    @ViewState private var showingResetAlert = false

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $selectedSection) { section in
                Label(section.rawValue, systemImage: section.symbol)
                    .tag(section)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 175, ideal: 190, max: 220)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch selectedSection {
                    case .general:
                        generalTab
                    case .zones:
                        zonesTab
                    case .buttons:
                        topButtonsTab
                    case .shapes:
                        shapesTab
                    case .perApp:
                        perAppTab
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 760, minHeight: 540)
        .sheet(isPresented: $showingShapeRecorder) {
            ShapeRecorderSheet(existingShapes: activeEditingLayoutBinding.wrappedValue.shapes) { newShape in
                activeEditingLayoutBinding.wrappedValue.shapes.append(newShape)
            }
        }
        .alert("Reset Holdpad Settings?", isPresented: $showingResetAlert) {
            Button("Reset to Defaults", role: .destructive) {
                selectedLayoutScopeID = nil
                coordinator.resetToDefaults()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces your config.json with the default buttons, zones, corners, and built-in shapes.")
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionHeader(
                title: "General",
                subtitle: "Hold the activation modifier key to turn one finger on your trackpad into a control surface. Releasing the key returns the trackpad to normal immediately."
            )

            settingsCard("Activation & Behavior") {
                Toggle("Enable Holdpad", isOn: $coordinator.config.isEnabled)

                Divider()

                HStack {
                    Text("Activation Key")
                    Spacer()
                    Picker("Activation Key", selection: $coordinator.config.activationModifier) {
                        ForEach(ActivationModifier.allCases) { mod in
                            Text(mod.displayName).tag(mod)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }

                Divider()

                Toggle("Show On-Screen Overlay (HUD)", isOn: $coordinator.config.showOverlay)
                Toggle("Haptic Ticks on Sliders & Actions", isOn: $coordinator.config.hapticsEnabled)

                Divider()

                HStack {
                    Toggle("Launch at Login", isOn: Binding(
                        get: { coordinator.config.launchAtLogin },
                        set: { coordinator.setLaunchAtLogin($0) }
                    ))
                    .disabled(!LaunchAtLogin.isAvailable)

                    if !LaunchAtLogin.isAvailable {
                        Text("(Install Holdpad.app first)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            settingsCard("Permissions") {
                HStack(spacing: 12) {
                    Image(systemName: coordinator.isAccessibilityGranted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(coordinator.isAccessibilityGranted ? .green : .orange)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(coordinator.isAccessibilityGranted ? "Accessibility Permission Granted" : "Accessibility Permission Required")
                            .font(.headline)
                        Text("Holdpad observes only the activation modifier key and suppresses 1-finger pointer movement while active. Fully local — no network access or keystroke logging.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !coordinator.isAccessibilityGranted {
                        Button("Grant Access…") {
                            AccessibilityHelper.requestPermissionPrompt()
                            AccessibilityHelper.openSystemSettings()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }

            settingsCard("Trackpad Hardware") {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        if coordinator.connectedDevices.isEmpty {
                            Label("No trackpad detected — staying idle", systemImage: "moon.zzz")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text("Connect a Magic Trackpad or use a MacBook built-in trackpad. Holdpad attaches automatically via hot-plug.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(coordinator.connectedDevices) { dev in
                                Label(
                                    "\(dev.displayName) (\(Int(dev.widthMM)) × \(Int(dev.heightMM)) mm)",
                                    systemImage: "rectangle.and.hand.point.up.left.fill"
                                )
                                .font(.callout.weight(.medium))
                            }
                        }
                    }
                    Spacer()
                    Button("Rescan") {
                        coordinator.rescanTrackpads()
                    }
                }
            }

            settingsCard("Configuration File") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(coordinator.configFileURL.path)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text("Stored as JSON in Application Support.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button("Reveal in Finder") {
                        coordinator.revealConfigInFinder()
                    }
                    Button("Reset Defaults", role: .destructive) {
                        showingResetAlert = true
                    }
                }
            }
        }
    }

    // MARK: - Zones & Corners Tab

    private var zonesTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionHeader(
                title: "Zones & Corners",
                subtitle: "Adjust trackpad edge bands, slider sensitivity, and corner tap actions."
            )

            settingsCard("Trackpad Layout Preview") {
                HStack(alignment: .top, spacing: 20) {
                    ZonePreviewView(
                        zones: coordinator.config.zones,
                        layout: activeEditingLayoutBinding.wrappedValue
                    )
                    .frame(width: 260)

                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Top Edge (Buttons)", isOn: $coordinator.config.zones.topEdgeEnabled)
                        Toggle("Left Edge (Brightness)", isOn: $coordinator.config.zones.leftEdgeEnabled)
                        Toggle("Right Edge (Volume)", isOn: $coordinator.config.zones.rightEdgeEnabled)
                        Toggle("Bottom Edge (Media Skip)", isOn: $coordinator.config.zones.bottomEdgeEnabled)
                        Toggle("Corner Taps", isOn: $coordinator.config.zones.cornersEnabled)
                        Toggle("Center Area (Draw Shapes)", isOn: $coordinator.config.zones.centerShapesEnabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            settingsCard("Dimensions & Sensitivity") {
                sliderRow("Left Edge Width", value: $coordinator.config.zones.leftEdgeWidth, range: 0.08...0.28, format: .percent)
                sliderRow("Right Edge Width", value: $coordinator.config.zones.rightEdgeWidth, range: 0.08...0.28, format: .percent)
                sliderRow("Top Edge Height", value: $coordinator.config.zones.topEdgeHeight, range: 0.10...0.30, format: .percent)
                sliderRow("Bottom Edge Height", value: $coordinator.config.zones.bottomEdgeHeight, range: 0.08...0.28, format: .percent)
                sliderRow("Corner Tap Size", value: $coordinator.config.zones.cornerSize, range: 0.10...0.25, format: .percent)
                Divider()
                sliderRow("Volume Sensitivity", value: $coordinator.config.zones.volumeSensitivity, range: 0.5...2.5, format: .multiplier)
                sliderRow("Brightness Sensitivity", value: $coordinator.config.zones.brightnessSensitivity, range: 0.5...2.5, format: .multiplier)
                sliderRow("Media Skip Distance", value: $coordinator.config.zones.mediaSkipThreshold, range: 0.08...0.35, format: .percent)
            }

            settingsCard("Corner Tap Actions") {
                layoutScopePicker
                Divider()
                ForEach(CornerPosition.allCases) { corner in
                    HStack(alignment: .center, spacing: 12) {
                        Text(corner.displayName)
                            .frame(width: 96, alignment: .leading)
                            .font(.callout.weight(.medium))

                        ActionEditorView(
                            action: Binding(
                                get: { activeEditingLayoutBinding.wrappedValue.action(for: corner) },
                                set: { activeEditingLayoutBinding.wrappedValue.corners[corner] = $0 }
                            ),
                            compact: true
                        )
                    }
                    if corner != CornerPosition.allCases.last {
                        Divider()
                    }
                }
            }
        }
    }

    // MARK: - Top Buttons Tab

    private var topButtonsTab: some View {
        let buttonsBinding = Binding<[TopButton]>(
            get: { activeEditingLayoutBinding.wrappedValue.topButtons },
            set: { activeEditingLayoutBinding.wrappedValue.topButtons = Array($0.prefix(PadLayout.maxTopButtons)) }
        )

        return VStack(alignment: .leading, spacing: 18) {
            sectionHeader(
                title: "Top Edge Buttons (1–8)",
                subtitle: "Slide across the top edge of the trackpad to highlight a button and lift your finger to run it."
            )

            HStack {
                layoutScopePicker
                Spacer()
                Button {
                    let count = buttonsBinding.wrappedValue.count
                    guard count < PadLayout.maxTopButtons else { return }
                    buttonsBinding.wrappedValue.append(
                        TopButton(
                            title: "Button \(count + 1)",
                            symbol: "star.fill",
                            action: .system(.spotlight)
                        )
                    )
                } label: {
                    Label("Add Button", systemImage: "plus")
                }
                .disabled(buttonsBinding.wrappedValue.count >= PadLayout.maxTopButtons)
            }

            ForEach(Array(buttonsBinding.wrappedValue.enumerated()), id: \.element.id) { index, _ in
                settingsCard("Button \(index + 1)") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Image(systemName: buttonsBinding.wrappedValue[index].symbol)
                                .font(.title3)
                                .frame(width: 28, height: 28)
                                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))

                            TextField("Label", text: buttonsBinding[index].title)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 150)

                            TextField("SF Symbol", text: buttonsBinding[index].symbol)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 150)

                            Spacer()

                            Button {
                                guard index > 0 else { return }
                                buttonsBinding.wrappedValue.swapAt(index, index - 1)
                            } label: {
                                Image(systemName: "arrow.up")
                            }
                            .disabled(index == 0)

                            Button {
                                guard index < buttonsBinding.wrappedValue.count - 1 else { return }
                                buttonsBinding.wrappedValue.swapAt(index, index + 1)
                            } label: {
                                Image(systemName: "arrow.down")
                            }
                            .disabled(index == buttonsBinding.wrappedValue.count - 1)

                            Button(role: .destructive) {
                                guard buttonsBinding.wrappedValue.count > PadLayout.minTopButtons else { return }
                                buttonsBinding.wrappedValue.remove(at: index)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .disabled(buttonsBinding.wrappedValue.count <= PadLayout.minTopButtons)
                        }

                        ActionEditorView(action: buttonsBinding[index].action, compact: true)
                    }
                }
            }
        }
    }

    // MARK: - Shapes Tab

    private var shapesTab: some View {
        let shapesBinding = Binding<[ShapeBinding]>(
            get: { activeEditingLayoutBinding.wrappedValue.shapes },
            set: { activeEditingLayoutBinding.wrappedValue.shapes = $0 }
        )

        return VStack(alignment: .leading, spacing: 18) {
            sectionHeader(
                title: "Center Area Shapes",
                subtitle: "Draw a shape in the center of the trackpad while holding the activation key to run its action."
            )

            HStack {
                layoutScopePicker
                Spacer()
                Button("Restore Built-ins") {
                    let existingIDs = Set(shapesBinding.wrappedValue.map(\.id))
                    let missing = ShapeRecognizer.builtInShapes().filter { !existingIDs.contains($0.id) }
                    shapesBinding.wrappedValue.append(contentsOf: missing)
                }
                Button {
                    showingShapeRecorder = true
                } label: {
                    Label("Record New Shape…", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }

            settingsCard("Recognition Threshold") {
                sliderRow(
                    "Minimum Match Score",
                    value: $coordinator.config.zones.shapeMatchThreshold,
                    range: 0.55...0.90,
                    format: .percent
                )
            }

            ForEach(Array(shapesBinding.wrappedValue.enumerated()), id: \.element.id) { index, shape in
                settingsCard(shape.name) {
                    HStack(alignment: .center, spacing: 14) {
                        ShapeThumbnailView(points: shape.points)
                            .frame(width: 58, height: 58)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                            )

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Toggle("Enabled", isOn: shapesBinding[index].isEnabled)
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)

                                TextField("Shape Name", text: shapesBinding[index].name)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 160)

                                if shape.isBuiltIn {
                                    Text("Built-in")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.15), in: Capsule())
                                }

                                Spacer()

                                Button(role: .destructive) {
                                    shapesBinding.wrappedValue.remove(at: index)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }

                            ActionEditorView(action: shapesBinding[index].action, compact: true)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Per-App Layouts Tab

    private var perAppTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionHeader(
                title: "Per-App Layouts",
                subtitle: "Optionally override top buttons, corner taps, and shapes when a specific application is frontmost — or disable Holdpad for that app."
            )

            HStack {
                Menu {
                    ForEach(runningApps(), id: \.bundleID) { app in
                        Button(app.name) {
                            addAppOverride(bundleID: app.bundleID, appName: app.name)
                        }
                    }
                    Divider()
                    Button("Choose Application…") {
                        pickAppBundleForOverride()
                    }
                } label: {
                    Label("Add App Layout", systemImage: "plus")
                }
                .menuStyle(.borderedButton)
                .fixedSize()

                Spacer()
            }

            if coordinator.config.appOverrides.isEmpty {
                settingsCard("No Per-App Overrides Yet") {
                    Text("All applications currently use your Global Layout. Add an app above to give it custom top buttons, corners, or shapes.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(Array(coordinator.config.appOverrides.enumerated()), id: \.element.id) { index, override in
                    settingsCard(override.appName) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(override.bundleIdentifier)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Toggle(
                                    "Disable Holdpad while \(override.appName) is active",
                                    isOn: $coordinator.config.appOverrides[index].disableHoldpad
                                )
                            }
                            Spacer()

                            if !override.disableHoldpad {
                                Button("Edit Buttons") {
                                    selectedLayoutScopeID = override.id
                                    selectedSection = .buttons
                                }
                                Button("Edit Shapes") {
                                    selectedLayoutScopeID = override.id
                                    selectedSection = .shapes
                                }
                            }

                            Button(role: .destructive) {
                                if selectedLayoutScopeID == override.id {
                                    selectedLayoutScopeID = nil
                                }
                                coordinator.config.appOverrides.remove(at: index)
                            } label: {
                                Image(systemName: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private var layoutScopePicker: some View {
        HStack(spacing: 8) {
            Text("Layout:")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize()
            Picker("Layout", selection: $selectedLayoutScopeID) {
                Text("Global Layout").tag(UUID?.none)
                ForEach(coordinator.config.appOverrides) { override in
                    Text(override.appName).tag(Optional(override.id))
                }
            }
            .labelsHidden()
            .frame(width: 140)
        }
    }

    private var activeEditingLayoutBinding: Binding<PadLayout> {
        if let scopeID = selectedLayoutScopeID,
           let idx = coordinator.config.appOverrides.firstIndex(where: { $0.id == scopeID }) {
            return $coordinator.config.appOverrides[idx].layout
        }
        return $coordinator.config.globalLayout
    }

    private func sectionHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title2.weight(.semibold))
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func settingsCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
            )
        }
    }

    private enum SliderFormat {
        case percent
        case multiplier
    }

    private func sliderRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: SliderFormat
    ) -> some View {
        HStack {
            Text(title)
                .frame(width: 165, alignment: .leading)
            Slider(value: value, in: range)
            Text(format == .percent
                 ? "\(Int((value.wrappedValue * 100).rounded()))%"
                 : String(format: "%.2fx", value.wrappedValue))
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
    }

    private struct AppOption {
        let bundleID: String
        let name: String
    }

    private func runningApps() -> [AppOption] {
        var seen = Set<String>()
        var options: [AppOption] = []
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier,
                  let name = app.localizedName,
                  !seen.contains(bundleID) else { continue }
            seen.insert(bundleID)
            options.append(AppOption(bundleID: bundleID, name: name))
        }
        return options.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func addAppOverride(bundleID: String, appName: String) {
        guard !coordinator.config.appOverrides.contains(where: { $0.bundleIdentifier == bundleID }) else {
            return
        }
        let override = AppLayoutOverride(
            bundleIdentifier: bundleID,
            appName: appName,
            disableHoldpad: false,
            layout: coordinator.config.globalLayout
        )
        coordinator.config.appOverrides.append(override)
        selectedLayoutScopeID = override.id
    }

    private func pickAppBundleForOverride() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bundle = Bundle(url: url)
        let bundleID = bundle?.bundleIdentifier ?? url.lastPathComponent
        let appName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        addAppOverride(bundleID: bundleID, appName: appName)
    }
}
