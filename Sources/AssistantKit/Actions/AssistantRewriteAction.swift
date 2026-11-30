//
//  AssistantRewriteAction.swift
//  AssistantKit
//
//  One-tap message rewrite presets with sensible defaults and host extensibility.
//

import Foundation

public nonisolated struct AssistantRewriteAction: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let systemImage: String
    public let prompt: String

    public init(id: String, title: String, systemImage: String, prompt: String) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.prompt = prompt
    }

    public static let summarize = AssistantRewriteAction(
        id: "summarize",
        title: String(localized: "Summarize", bundle: .module),
        systemImage: "text.quote",
        prompt: "Rewrite the content into a crisp, executive summary preserving all key entities, metrics, findings, and risks. Match the original language."
    )

    public static let moreDetails = AssistantRewriteAction(
        id: "moreDetails",
        title: String(localized: "Add More Details", bundle: .module),
        systemImage: "plus.square",
        prompt: "Expand the content with clearer explanations, context, and actionable details without inventing unverified facts. Match the original language."
    )

    public static let drawTable = AssistantRewriteAction(
        id: "drawTable",
        title: String(localized: "Organize as Table", bundle: .module),
        systemImage: "tablecells",
        prompt: "Reorganize the content into clean Markdown table(s) with clear columns and rows for easy scanning. Match the original language."
    )

    public static let listKeyPoints = AssistantRewriteAction(
        id: "listKeyPoints",
        title: String(localized: "List Key Points", bundle: .module),
        systemImage: "list.bullet",
        prompt: "Distill the content into concise bullet points ordered by priority. Match the original language."
    )

    public static let actionChecklist = AssistantRewriteAction(
        id: "actionChecklist",
        title: String(localized: "Extract Action Checklist", bundle: .module),
        systemImage: "checklist",
        prompt: "Extract every actionable step into a clear numbered checklist with exact commands or steps in fenced code blocks where helpful. Match the original language."
    )

    public static var defaultPresets: [AssistantRewriteAction] {
        [summarize, moreDetails, drawTable, listKeyPoints, actionChecklist]
    }
}
