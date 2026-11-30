//
//  AssistantMacSkillsSheet.swift
//  AssistantUI
//
//  macOS Skills manager sheet supporting category filtering, pinning to active
//  conversations, importing SKILL.md from URL/file/Markdown, and one-click run.
//

import AssistantKit
import SwiftUI
import UniformTypeIdentifiers

#if os(macOS)

public struct AssistantMacSkillsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var assistant: AssistantManager

    @State private var searchQuery = ""
    @State private var selectedCategoryID: String?
    @State private var selectedSkillID: String?
    @State private var showImportURL = false
    @State private var showFileImporter = false
    @State private var showCreateSkill = false
    @State private var importURLString = ""
    @State private var importError: String?
    @State private var isImporting = false

    public init(assistant: AssistantManager) {
        self.assistant = assistant
    }

    private var store: AssistantSkillStore {
        assistant.skillStore
    }

    private var filteredSkills: [AssistantSkill] {
        store.skills.filter { skill in
            if let selectedCategoryID, skill.category != selectedCategoryID {
                return false
            }
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return skill.name.lowercased().contains(q)
                || skill.description.lowercased().contains(q)
                || skill.id.lowercased().contains(q)
        }
    }

    private var selectedSkill: AssistantSkill? {
        guard let selectedSkillID else { return filteredSkills.first }
        return store.skills.first { $0.id == selectedSkillID } ?? filteredSkills.first
    }

    public var body: some View {
        VStack(spacing: 0) {
            toolbarHeader
            Divider()
            HStack(spacing: 0) {
                sidebarPane
                    .frame(width: 260)
                Divider()
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            bottomBar
        }
        .frame(minWidth: 720, idealWidth: 780, minHeight: 500, idealHeight: 560)
        .onAppear {
            if selectedSkillID == nil {
                selectedSkillID = filteredSkills.first?.id
            }
        }
        .sheet(isPresented: $showImportURL) {
            importURLSheet
        }
        .sheet(isPresented: $showCreateSkill) {
            AssistantMacNewSkillSheet(store: store) { created in
                selectedSkillID = created.id
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.plainText, UTType(filenameExtension: "md") ?? .text],
            allowsMultipleSelection: true
        ) { result in
            if case let .success(urls) = result {
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let raw = try? String(contentsOf: url, encoding: .utf8) {
                        let created = store.importFromMarkdown(raw)
                        selectedSkillID = created.id
                    }
                }
            }
        }
    }

    private var toolbarHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(localized: "Assistant Skills", bundle: .module))
                    .font(.headline)
                Spacer()
                TextField(String(localized: "Search skills…", bundle: .module), text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
            }

            if store.categories.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        categoryChip(id: nil, title: String(localized: "All", bundle: .module), systemImage: "square.grid.2x2")
                        ForEach(store.categories) { category in
                            categoryChip(id: category.id, title: category.displayName, systemImage: category.systemImage)
                        }
                    }
                }
            }
        }
        .padding(14)
    }

    private func categoryChip(id: String?, title: String, systemImage: String) -> some View {
        let isSelected = selectedCategoryID == id
        return Button {
            selectedCategoryID = id
        } label: {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
                )
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    private var sidebarPane: some View {
        List(selection: $selectedSkillID) {
            ForEach(filteredSkills) { skill in
                HStack(spacing: 8) {
                    Image(systemName: store.categoryDescriptor(for: skill.category).systemImage)
                        .font(.caption)
                        .foregroundStyle(skill.isEnabled ? .purple : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(skill.name)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        Text(skill.description)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if assistant.pinnedSkillIDs.contains(skill.id) {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.purple)
                    }
                }
                .tag(skill.id)
                .opacity(skill.isEnabled ? 1 : 0.55)
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder
    private var detailPane: some View {
        if let skill = selectedSkill {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(skill.name)
                                .font(.title3.weight(.semibold))
                            Text(skill.description)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer()

                        Toggle("", isOn: Binding(
                            get: { skill.isEnabled },
                            set: { _ in store.toggleEnabled(id: skill.id) }
                        ))
                        .labelsHidden()
                    }

                    HStack(spacing: 8) {
                        let isPinned = assistant.pinnedSkillIDs.contains(skill.id)
                        Button {
                            assistant.togglePinnedSkill(skill.id)
                        } label: {
                            Label(
                                isPinned
                                    ? String(localized: "Pinned to Chat", bundle: .module)
                                    : String(localized: "Pin to Active Chat", bundle: .module),
                                systemImage: isPinned ? "pin.fill" : "pin"
                            )
                        }
                        .buttonStyle(.bordered)
                        .tint(isPinned ? .purple : .secondary)

                        Button {
                            assistant.send(skill.effectiveRunPrompt)
                            dismiss()
                        } label: {
                            Label(String(localized: "Run Now", bundle: .module), systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!assistant.isReadyToChat)

                        Spacer()

                        if !skill.isBuiltIn {
                            Button(role: .destructive) {
                                store.deleteSkill(id: skill.id)
                                selectedSkillID = filteredSkills.first?.id
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    Divider()

                    Text(skill.instructions)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.primary.opacity(0.045))
                        )
                }
                .padding(20)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "wand.and.stars")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(String(localized: "No Skills Available", bundle: .module))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Button {
                showCreateSkill = true
            } label: {
                Label(String(localized: "New Skill…", bundle: .module), systemImage: "plus")
            }
            .buttonStyle(.bordered)

            Button {
                showFileImporter = true
            } label: {
                Label(String(localized: "Import File…", bundle: .module), systemImage: "doc")
            }
            .buttonStyle(.bordered)

            Button {
                importError = nil
                showImportURL = true
            } label: {
                Label(String(localized: "Import URL…", bundle: .module), systemImage: "link")
            }
            .buttonStyle(.bordered)

            Spacer()

            Button(String(localized: "Done", bundle: .module)) {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var importURLSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Import SKILL.md from URL or GitHub", bundle: .module))
                .font(.headline)

            TextField("https://github.com/owner/repo/blob/main/SKILL.md", text: $importURLString)
                .textFieldStyle(.roundedBorder)

            if let importError {
                Text(importError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(String(localized: "Cancel", bundle: .module)) {
                    showImportURL = false
                }
                Button(String(localized: "Import", bundle: .module)) {
                    isImporting = true
                    importError = nil
                    Task {
                        do {
                            let created = try await store.importFromURL(importURLString)
                            selectedSkillID = created.id
                            importURLString = ""
                            showImportURL = false
                        } catch {
                            importError = error.localizedDescription
                        }
                        isImporting = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isImporting || importURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 440)
    }
}

private struct AssistantMacNewSkillSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: AssistantSkillStore
    let onCreated: (AssistantSkill) -> Void

    @State private var name = ""
    @State private var description = ""
    @State private var instructions = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "New Skill", bundle: .module))
                .font(.headline)

            TextField(String(localized: "Name", bundle: .module), text: $name)
                .textFieldStyle(.roundedBorder)
            TextField(String(localized: "Description", bundle: .module), text: $description)
                .textFieldStyle(.roundedBorder)

            TextEditor(text: $instructions)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 160)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                )

            HStack {
                Spacer()
                Button(String(localized: "Cancel", bundle: .module)) { dismiss() }
                Button(String(localized: "Create", bundle: .module)) {
                    let skill = AssistantSkill(
                        id: SkillMDParser.slugify(name),
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                        category: store.categories.first?.id ?? "general",
                        instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    store.addSkill(skill)
                    onCreated(skill)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 460)
    }
}
#endif
