import AppKit
import SwiftUI
import GestureFlowCore

struct GestureSettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @EnvironmentObject private var l10n: LocalizationManager
    @State private var actionPopoverGestureID: UUID?
    @State private var selectedGestureIDs = Set<GestureDefinition.ID>()
    @State private var nameEditDrafts: [UUID: String] = [:]
    @State private var editingGestureID: UUID?
    @State private var isRestoreDefaultsConfirmationPresented = false
    @State private var applicationListWidth: CGFloat = 170
    @State private var dragStartApplicationListWidth: CGFloat?
    @State private var rowContentWidth: CGFloat = 0
    @FocusState private var focusedNameGestureID: UUID?

    private let minApplicationListWidth: CGFloat = 140
    private let maxApplicationListWidth: CGFloat = 240

    var body: some View {
        HStack(spacing: 0) {
            applicationList
            splitResizeHandle
            gestureList
        }
        .onChange(of: actionPopoverGestureID) { _, gestureID in
            // Dismissing the popover can make AppKit focus the settings sidebar.
            guard gestureID == nil,
                  let window = NSApp.keyWindow,
                  let list = window.firstResponder as? NSTableView,
                  list.effectiveStyle == .sourceList else { return }
            window.makeFirstResponder(nil)
        }
    }

    private var splitResizeHandle: some View {
        Color.clear
            .frame(width: 12)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let baseWidth = dragStartApplicationListWidth ?? applicationListWidth
                        if dragStartApplicationListWidth == nil {
                            dragStartApplicationListWidth = applicationListWidth
                        }
                        let proposed = baseWidth + value.translation.width
                        applicationListWidth = min(max(proposed, minApplicationListWidth), maxApplicationListWidth)
                    }
                    .onEnded { _ in
                        dragStartApplicationListWidth = nil
                    }
            )
    }

    private var applicationList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(l10n.string(.gesturesApplicationsLabel))
                    .font(.headline)

                Spacer()

                Button {
                    viewModel.addApplicationFromPanel()
                } label: {
                    Image(systemName: "plus")
                        .frame(height: 12)
                }
                .focusEffectDisabled()
                .help(l10n.string(.gesturesAddApplication))
                .accessibilityLabel(l10n.string(.gesturesAddApplication))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            List(selection: $viewModel.selectedApplicationScope) {
                Text(l10n.string(.gesturesGlobalScope))
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowSeparator(.hidden)
                    .tag(GestureApplicationScope.global)

                ForEach(viewModel.registeredApplicationBundleIdentifiers, id: \.self) { bundleIdentifier in
                    applicationScopeRow(
                        title: viewModel.displayName(for: bundleIdentifier),
                        bundleIdentifier: bundleIdentifier,
                        onDelete: {
                            viewModel.removeApplication(bundleIdentifier: bundleIdentifier)
                        }
                    )
                    .listRowSeparator(.hidden)
                    .tag(GestureApplicationScope.application(bundleIdentifier: bundleIdentifier))
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .frame(width: applicationListWidth)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func applicationScopeRow(
        title: String,
        bundleIdentifier: String,
        onDelete: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            ApplicationBundleIconView(bundleIdentifier: bundleIdentifier)

            Text(title)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDelete) {
                Image(systemName: "minus.circle")
            }
            .focusEffectDisabled()
            .buttonStyle(.plain)
            .help(l10n.string(.gesturesDeleteApplicationHelp))
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var gestureList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(scopeTitle)
                    .font(.headline)

                Spacer()

                Button(l10n.string(.gesturesRestoreDefaults)) {
                    commitEditingGestureIfNeeded(leaving: nil)
                    isRestoreDefaultsConfirmationPresented = true
                }
                .focusEffectDisabled()

                Button {
                    commitEditingGestureIfNeeded(leaving: nil)
                    let newGestureID = viewModel.addGesture()
                    activateGestureEditing(newGestureID)
                    actionPopoverGestureID = newGestureID
                } label: {
                    Image(systemName: "plus")
                        .frame(height: 12)
                }
                .focusEffectDisabled()
                .help(l10n.string(.gesturesAddGestureHelp))

                Button {
                    deleteSelectedGestures()
                } label: {
                    Image(systemName: "minus")
                        .frame(height: 12)
                }
                .focusEffectDisabled()
                .help(l10n.string(.gesturesDeleteGestureHelp))
                .disabled(selectedGestureIDs.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            if let gestureSaveErrorMessage = viewModel.gestureSaveErrorMessage {
                Text(gestureSaveErrorMessage)
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }

            VStack(spacing: 0) {
                gestureListHeader
                    .frame(width: rowContentWidth > 0 ? rowContentWidth : nil)
                    .padding(.leading, 12)
                    .padding(.trailing, rowContentWidth > 0 ? 0 : 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)

                Divider()

                List(scopedGestures, selection: $selectedGestureIDs) { gesture in
                    gestureListRow(for: gesture)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
            .layoutPriority(1)
        }
        .onPreferenceChange(GestureRowWidthPreferenceKey.self) { width in
            if width > 0 {
                rowContentWidth = width
            }
        }
        .onChange(of: selectedGestureIDs) { _, _ in
            commitEditingGestureIfNeeded(leaving: selectedGestureIDs.first)
        }
        .onChange(of: viewModel.selectedApplicationScope) { _, _ in
            commitEditingGestureIfNeeded(leaving: nil)
            actionPopoverGestureID = nil
            selectedGestureIDs.removeAll()
        }
        .onChange(of: focusedNameGestureID) { previousFocus, newFocus in
            if let previousFocus, previousFocus != newFocus {
                commitNameDraft(for: previousFocus)
            }
            if let newFocus {
                activateGestureEditing(newFocus)
                nameEditDrafts[newFocus] = storedGestureName(forGestureID: newFocus)
            }
        }
        .background {
            GestureEditingCommitMonitor {
                commitEditingGestureIfNeeded(leaving: nil)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .frame(minWidth: 412)
        .confirmationDialog(
            l10n.string(.gesturesRestoreDefaultsAlertTitle),
            isPresented: $isRestoreDefaultsConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(l10n.string(.gesturesRestoreDefaultsConfirm), role: .destructive) {
                resetGestureEditingState()
                viewModel.restoreDefaultGestureConfiguration()
            }
            Button(l10n.string(.settingsCancel), role: .cancel) {}
        } message: {
            Text(l10n.string(.gesturesRestoreDefaultsMessage))
        }
    }

    private func resetGestureEditingState() {
        editingGestureID = nil
        focusedNameGestureID = nil
        selectedGestureIDs.removeAll()
        nameEditDrafts.removeAll()
        actionPopoverGestureID = nil
    }

    private var gestureListHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(l10n.string(.gesturesColumnName))
                .lineLimit(1)
                .frame(minWidth: 84, maxWidth: .infinity, alignment: .leading)
            Text(l10n.string(.gesturesColumnSignature))
                .lineLimit(1)
                .frame(width: 56, alignment: .leading)
            Text(l10n.string(.gesturesColumnTrigger))
                .lineLimit(1)
                .frame(width: 44, alignment: .center)
            Text(l10n.string(.gesturesColumnAction))
                .lineLimit(1)
                .frame(minWidth: 96, maxWidth: 260, alignment: .leading)
            Text(l10n.string(.gesturesColumnEnabled))
                .lineLimit(1)
                .frame(width: 56, alignment: .center)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func gestureListRow(for gesture: GestureDefinition) -> some View {
        let isConflicting = viewModel.conflictingGestureIDs.contains(gesture.id)
        let isFirstRow = gesture.id == scopedGestures.first?.id
        return HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 4) {
                nameCell(for: gesture)
                if isConflicting {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .help(viewModel.gestureSaveErrorMessage ?? "")
                }
            }
            .frame(minWidth: 84, maxWidth: .infinity, alignment: .leading)

            signatureCell(for: gesture)
                .frame(width: 56, alignment: .leading)

            triggerCell(for: gesture)
                .frame(width: 44, alignment: .center)

            actionCell(for: gesture)
                .frame(minWidth: 96, maxWidth: 260, alignment: .leading)

            Toggle(
                "",
                isOn: enabledBinding(for: gesture)
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .fixedSize()
            .frame(width: 56, alignment: .center)
        }
        .background {
            if isFirstRow {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: GestureRowWidthPreferenceKey.self,
                        value: proxy.size.width
                    )
                }
            }
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .listRowBackground(isConflicting ? Color(nsColor: .systemRed).opacity(0.10) : nil)
        .onTapGesture {
            activateGestureEditing(gesture.id)
        }
        .tag(gesture.id)
    }

    private var scopeTitle: String {
        switch viewModel.selectedApplicationScope {
        case .global:
            return l10n.string(.gesturesGlobalScope)
        case .application(let bundleIdentifier):
            return viewModel.displayName(for: bundleIdentifier)
        }
    }

    private var scopedGestures: [GestureDefinition] {
        viewModel.gestures(for: viewModel.selectedApplicationScope.targetBundleIdentifier)
    }

    private func nameCell(for gesture: GestureDefinition) -> some View {
        TextField(l10n.string(.gesturesNamePlaceholder), text: nameDraftBinding(for: gesture))
            .textFieldStyle(.plain)
            .focused($focusedNameGestureID, equals: gesture.id)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onSubmit {
                commitNameDraft(for: gesture.id)
                focusedNameGestureID = nil
                if editingGestureID == gesture.id {
                    editingGestureID = nil
                }
            }
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    activateGestureEditing(gesture.id)
                    nameEditDrafts[gesture.id] = storedGestureName(for: gesture)
                        ?? viewModel.localizedGestureName(gesture)
                    focusedNameGestureID = gesture.id
                }
            )
    }

    private func nameDraftBinding(for gesture: GestureDefinition) -> Binding<String> {
        Binding(
            get: {
                if focusedNameGestureID == gesture.id {
                    return nameEditDrafts[gesture.id]
                        ?? storedGestureName(for: gesture)
                        ?? viewModel.localizedGestureName(gesture)
                }
                return viewModel.localizedGestureName(gesture)
            },
            set: { newValue in
                nameEditDrafts[gesture.id] = newValue
            }
        )
    }

    private func storedGestureName(for gesture: GestureDefinition) -> String? {
        storedGestureName(forGestureID: gesture.id) ?? gesture.name
    }

    private func storedGestureName(forGestureID gestureID: UUID) -> String? {
        viewModel.gestureConfiguration.gestures.first(where: { $0.id == gestureID })?.name
    }

    private func signatureCell(for gesture: GestureDefinition) -> some View {
        GestureSignaturePicker(
            selection: signatureBinding(for: gesture),
            gestureSignatures: gestureSignaturesBinding,
            onPersistCustomSignatures: {
                viewModel.commitGestureConfigurationToDisk()
            },
            onPauseGestureRecognition: viewModel.pauseGestureRecognition,
            onResumeGestureRecognition: viewModel.resumeGestureRecognition
        )
        .frame(width: 56, alignment: .leading)
        .simultaneousGesture(
            TapGesture().onEnded {
                commitFocusedNameEditing(for: gesture.id)
            }
        )
    }

    private var gestureSignaturesBinding: Binding<[GestureSignature]> {
        Binding(
            get: { viewModel.gestureConfiguration.gestureSignatures },
            set: { viewModel.gestureConfiguration.gestureSignatures = $0 }
        )
    }

    private func triggerCell(for gesture: GestureDefinition) -> some View {
        let currentTrigger = viewModel.gestureConfiguration.gestures
            .first(where: { $0.id == gesture.id })?.trigger ?? gesture.trigger
        return GestureTriggerButton(trigger: currentTrigger) {
            commitFocusedNameEditing(for: gesture.id)
            activateGestureEditing(gesture.id)
            let nextTrigger: GestureTrigger = (currentTrigger == .rightMouse) ? .middleMouse : .rightMouse
            viewModel.stageGestureUpdate(id: gesture.id) { $0.trigger = nextTrigger }
            viewModel.commitGesture(id: gesture.id)
        }
    }

    private func actionCell(for gesture: GestureDefinition) -> some View {
        GestureActionPicker(
            action: gestureAction(for: gesture),
            availableApplications: viewModel.availableApplicationsForActionPicker,
            displayNameForBundleIdentifier: { viewModel.displayName(for: $0) },
            onPickApplicationFromPanel: { viewModel.pickApplicationBundleIdentifierFromPanel() },
            onLoadInstalledShortcuts: { viewModel.loadInstalledShortcutNames(completion: $0) },
            onCommitAction: { newAction in
                viewModel.stageGestureUpdate(id: gesture.id) { $0.action = newAction }
                viewModel.commitGesture(id: gesture.id)
            },
            onPopoverWillOpen: {
                commitFocusedNameEditing(for: gesture.id)
                activateGestureEditing(gesture.id)
            },
            isPopoverPresented: actionPopoverBinding(for: gesture.id)
        )
    }

    private func actionPopoverBinding(for gestureID: UUID) -> Binding<Bool> {
        Binding(
            get: { actionPopoverGestureID == gestureID },
            set: { isPresented in
                if isPresented {
                    actionPopoverGestureID = gestureID
                } else if actionPopoverGestureID == gestureID {
                    actionPopoverGestureID = nil
                }
            }
        )
    }

    private func gestureAction(for gesture: GestureDefinition) -> GestureAction {
        viewModel.gestureConfiguration.gestures.first(where: { $0.id == gesture.id })?.action
            ?? gesture.action
    }

    private func commitNameDraft(for gestureID: UUID) {
        guard let gesture = viewModel.gestureConfiguration.gestures.first(where: { $0.id == gestureID }) else {
            nameEditDrafts.removeValue(forKey: gestureID)
            return
        }

        let draft = nameEditDrafts[gestureID]
            ?? storedGestureName(for: gesture)
            ?? viewModel.localizedGestureName(gesture)
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let localizedDefault = viewModel.localizedGestureName(gesture)
        let resolvedName: String?
        if trimmed.isEmpty {
            resolvedName = nil
        } else if trimmed == localizedDefault, gesture.name == nil {
            resolvedName = nil
        } else {
            resolvedName = trimmed
        }

        if resolvedName != gesture.name {
            viewModel.stageGestureUpdate(id: gesture.id) { $0.name = resolvedName }
        }

        nameEditDrafts.removeValue(forKey: gestureID)
        viewModel.commitGesture(id: gestureID)
    }

    private func commitFocusedNameEditing(for gestureID: UUID) {
        guard focusedNameGestureID == gestureID else { return }
        commitNameDraft(for: gestureID)
        focusedNameGestureID = nil
    }

    private func activateGestureEditing(_ gestureID: UUID) {
        commitEditingGestureIfNeeded(leaving: gestureID)
        editingGestureID = gestureID
        selectedGestureIDs = [gestureID]
    }

    private func commitEditingGestureIfNeeded(leaving nextGestureID: UUID?) {
        guard let editingGestureID, editingGestureID != nextGestureID else { return }

        commitNameDraft(for: editingGestureID)
        self.editingGestureID = nextGestureID
    }

    private func deleteSelectedGestures() {
        guard !selectedGestureIDs.isEmpty else { return }

        if let editingGestureID, selectedGestureIDs.contains(editingGestureID) {
            commitNameDraft(for: editingGestureID)
            self.editingGestureID = nil
        } else {
            commitEditingGestureIfNeeded(leaving: nil)
        }

        if let openID = actionPopoverGestureID, selectedGestureIDs.contains(openID) {
            actionPopoverGestureID = nil
        }

        viewModel.deleteGestures(withIDs: selectedGestureIDs)
        selectedGestureIDs.removeAll()
    }

    private func signatureBinding(for gesture: GestureDefinition) -> Binding<GestureSignature> {
        Binding(
            get: {
                viewModel.gestureConfiguration.gestures.first(where: { $0.id == gesture.id })?.signature
                    ?? gesture.signature
            },
            set: { newValue in
                commitFocusedNameEditing(for: gesture.id)
                activateGestureEditing(gesture.id)
                viewModel.stageGestureUpdate(id: gesture.id) { $0.signature = newValue }
            }
        )
    }

    private func enabledBinding(for gesture: GestureDefinition) -> Binding<Bool> {
        Binding(
            get: {
                viewModel.gestureConfiguration.gestures.first(where: { $0.id == gesture.id })?.isEnabled
                    ?? gesture.isEnabled
            },
            set: { newValue in
                commitFocusedNameEditing(for: gesture.id)
                activateGestureEditing(gesture.id)
                viewModel.stageGestureUpdate(id: gesture.id) { $0.isEnabled = newValue }
            }
        )
    }
}

private struct GestureRowWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}
