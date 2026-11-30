//
//  AssistantMacSidebar.swift
//  AssistantUI
//
//  Left conversation list sidebar for macOS with live search, grouped date
//  buckets (Pinned / Today / Yesterday / Previous 7 Days / Earlier), executing
//  and approval-waiting badges, inline rename sheet, duplicate/export/delete
//  context actions, and a smooth drag resize handle.
//

import AssistantKit
import SwiftUI

#if os(macOS)
import AppKit

public struct AssistantMacSidebar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var assistant: AssistantManager
    @Binding var selectedTab: AssistantSidebarTab
    let onNewChat: () -> Void
    let onOpenProviders: () -> Void
    let onOpenSkills: () -> Void

    @State private var searchQuery = ""
    @State private var matchingIDs: Set<UUID>?
    @State private var searchTask: Task<Void, Never>?
    @State private var renameTarget: AssistantConversation?
    @State private var renameTitle = ""
    @State private var renameIcon = ""
    @State private var confirmEraseAll = false
    @State private var disintegration = AssistantDisintegrationController()

    public enum AssistantSidebarTab: String, CaseIterable {
        case conversations
    }

    public init(
        assistant: AssistantManager,
        selectedTab: Binding<AssistantSidebarTab> = .constant(.conversations),
        onNewChat: @escaping () -> Void,
        onOpenProviders: @escaping () -> Void,
        onOpenSkills: @escaping () -> Void
    ) {
        self.assistant = assistant
        self._selectedTab = selectedTab
        self.onNewChat = onNewChat
        self.onOpenProviders = onOpenProviders
        self.onOpenSkills = onOpenSkills
    }

    private var sections: [AssistantHistorySection] {
        AssistantHistoryGrouping.sections(
            for: assistant.conversations,
            searchMatchingIDs: matchingIDs
        )
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            searchBar
            Divider()
            conversationList
                .assistantDisintegrationHost(
                    disintegration,
                    toastAlignment: .bottom,
                    toastBottomPadding: 10
                )
            Divider()
            footerBar
        }
        .onChange(of: searchQuery) { _, next in
            scheduleSearch(query: next)
        }
        .sheet(item: $renameTarget) { conv in
            renameSheet(conv)
        }
        .confirmationDialog(
            String(localized: "Erase All Conversations?", bundle: .module),
            isPresented: $confirmEraseAll,
            titleVisibility: .visible
        ) {
            Button(String(localized: "Erase All", bundle: .module), role: .destructive) {
                let ids = sections.flatMap { $0.items.map(\.id) }
                disintegration.disintegrateMultiple(
                    ids: ids,
                    reduceMotion: reduceMotion,
                    toast: String(localized: "All conversations erased", bundle: .module)
                ) {
                    assistant.eraseAllConversations()
                }
            }
            Button(String(localized: "Cancel", bundle: .module), role: .cancel) {}
        } message: {
            Text(String(localized: "This permanently deletes all conversations and message history.", bundle: .module))
        }
    }

    private var headerBar: some View {
        HStack {
            Text(assistant.configuration.assistantName)
                .font(.headline)
            Spacer()
            Button(action: onNewChat) {
                Image(systemName: "square.and.pencil")
                    .font(.callout.weight(.medium))
            }
            .buttonStyle(.borderless)
            .help(String(localized: "New Conversation", bundle: .module))
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(String(localized: "Search conversations…", bundle: .module), text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.callout)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                    matchingIDs = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private var conversationList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(section.title)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)

                        ForEach(section.items) { conv in
                            conversationRow(conv)
                        }
                    }
                }
            }
            .padding(8)
        }
    }

    private func conversationRow(_ conv: AssistantConversation) -> some View {
        let isSelected = conv.id == assistant.activeConversationID
        let isExecuting = assistant.executingConversationIDs.contains(conv.id)
        let hasApproval = assistant.hasPendingApproval(for: conv.id)

        return Button {
            assistant.selectConversation(conv.id)
        } label: {
            HStack(spacing: 8) {
                Text(conv.icon)
                    .font(.callout)

                VStack(alignment: .leading, spacing: 2) {
                    Text(conv.title)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if !conv.lastMessagePreview.isEmpty {
                        Text(conv.lastMessagePreview)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if hasApproval {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if isExecuting {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.75)
                } else if conv.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .assistantDisintegrationTarget(id: conv.id, controller: disintegration)
        .contextMenu {
            Button {
                assistant.togglePin(conv.id)
            } label: {
                Label(
                    conv.isPinned
                        ? String(localized: "Unpin", bundle: .module)
                        : String(localized: "Pin", bundle: .module),
                    systemImage: conv.isPinned ? "pin.slash" : "pin"
                )
            }

            Button {
                renameTitle = conv.title
                renameIcon = conv.icon
                renameTarget = conv
            } label: {
                Label(String(localized: "Rename…", bundle: .module), systemImage: "pencil")
            }

            Button {
                assistant.duplicateConversation(conv.id)
            } label: {
                Label(String(localized: "Duplicate", bundle: .module), systemImage: "plus.square.on.square")
            }

            Button {
                AssistantPasteboard.copy(assistant.exportMarkdown(for: conv.id))
            } label: {
                Label(String(localized: "Copy as Markdown", bundle: .module), systemImage: "doc.on.doc")
            }

            Divider()

            Button(role: .destructive) {
                disintegration.disintegrate(
                    id: conv.id,
                    reduceMotion: reduceMotion,
                    toast: String(localized: "Conversation deleted", bundle: .module)
                ) {
                    assistant.deleteConversation(conv.id)
                }
            } label: {
                Label(String(localized: "Delete", bundle: .module), systemImage: "trash")
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button(action: onOpenProviders) {
                Label(String(localized: "Models", bundle: .module), systemImage: "cpu")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.borderless)

            Button(action: onOpenSkills) {
                Label(String(localized: "Skills", bundle: .module), systemImage: "wand.and.stars")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.borderless)

            Spacer()

            Menu {
                Button(role: .destructive) {
                    confirmEraseAll = true
                } label: {
                    Label(String(localized: "Erase All History…", bundle: .module), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func renameSheet(_ conv: AssistantConversation) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Rename Conversation", bundle: .module))
                .font(.headline)

            HStack(spacing: 10) {
                TextField("💬", text: $renameIcon)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 52)
                TextField(String(localized: "Title", bundle: .module), text: $renameTitle)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button(String(localized: "Cancel", bundle: .module)) {
                    renameTarget = nil
                }
                Button(String(localized: "Save", bundle: .module)) {
                    assistant.renameConversation(conv.id, title: renameTitle, icon: renameIcon)
                    renameTarget = nil
                }
                .buttonStyle(.borderedProminent)
                .disabled(renameTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 340)
    }

    private func scheduleSearch(query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            matchingIDs = nil
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            let matches = await assistant.searchConversationIDs(query: trimmed)
            if !Task.isCancelled {
                matchingIDs = matches
            }
        }
    }
}

public struct AssistantSidebarResizeHandle: View {
    @Binding var width: CGFloat
    let minWidth: CGFloat
    let maxWidth: CGFloat

    @State private var dragStartWidth: CGFloat?

    public init(width: Binding<CGFloat>, minWidth: CGFloat = 200, maxWidth: CGFloat = 340) {
        self._width = width
        self.minWidth = minWidth
        self.maxWidth = maxWidth
    }

    public var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(width: 1)
            .overlay {
                Color.clear
                    .frame(width: 7)
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if hovering {
                            NSCursor.resizeLeftRight.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                if dragStartWidth == nil {
                                    dragStartWidth = width
                                }
                                let proposed = (dragStartWidth ?? width) + value.translation.width
                                width = min(max(proposed, minWidth), maxWidth)
                            }
                            .onEnded { _ in
                                dragStartWidth = nil
                            }
                    )
            }
    }
}
#endif
