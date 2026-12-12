//
//  DemoStrings.swift
//  AssistantDemoShared
//
//  Shared 5-language localized labels for both macOS and iOS Demo targets,
//  backed by `AssistantDemoShared`'s `Localizable.xcstrings` (`bundle: .module`).
//

import Foundation

public enum DemoStrings {
    public static var attachmentsAndVisionSection: String {
        String(localized: "Attachments & Vision Tests", bundle: .module)
    }

    public static var attachSampleEXIFPhoto: String {
        String(localized: "Attach Sample EXIF Photo", bundle: .module)
    }

    public static var attachSamplePDFText: String {
        String(localized: "Attach Sample PDF (Text)", bundle: .module)
    }

    public static var attachSamplePDFImages: String {
        String(localized: "Attach Sample PDF (Images)", bundle: .module)
    }

    public static var generateAndAttachEXIFPhoto: String {
        String(localized: "Generate & Attach 2600px EXIF Photo", bundle: .module)
    }

    public static var revealSamplePDFInFinder: String {
        String(localized: "Generate Sample PDF & Reveal in Finder (Drag Test)", bundle: .module)
    }

    public static var copyLargeSampleLog: String {
        String(localized: "Copy 1500-Char Log to Clipboard (Test ⌘V Auto-Attach)", bundle: .module)
    }

    public static var copySampleLogMobile: String {
        String(localized: "Copy 1500-Char Log to Clipboard (Paste Auto-Attach)", bundle: .module)
    }

    public static var switchToVisionModel: String {
        String(localized: "Switch to Vision Model (Demo Vision)", bundle: .module)
    }

    public static var switchToTextOnlyModel: String {
        String(localized: "Switch to Text-Only Model (Test VisualInputHintBar)", bundle: .module)
    }

    public static var workflowsSection: String {
        String(localized: "Send Shortcut & Workflows", bundle: .module)
    }

    public static var mobileWorkflowsSection: String {
        String(localized: "Workflows & Sheets", bundle: .module)
    }

    public static func toggleSendKey(current: String) -> String {
        String(localized: "Toggle Send Key (Current: \(current))", bundle: .module)
    }

    public static func sendShortcutSwitched(_ next: String) -> String {
        String(localized: "Send shortcut switched to: \(next)", bundle: .module)
    }

    public static var triggerApprovalCard: String {
        String(localized: "Trigger Tool Approval Card", bundle: .module)
    }

    public static var triggerLocalMCPTool: String {
        String(localized: "Trigger Local MCP Tool", bundle: .module)
    }

    public static var openCopilotSheet: String {
        String(localized: "Open Half-Sheet Copilot", bundle: .module)
    }

    public static var openProvidersAndSettings: String {
        String(localized: "Providers & Haptic Settings", bundle: .module)
    }

    public static var shareSamplePDF: String {
        String(localized: "Share / Export 2-Page Sample PDF", bundle: .module)
    }

    public static var themePreviewSection: String {
        String(localized: "Theme Preview", bundle: .module)
    }

    public static var switchToStandardSurface: String {
        String(localized: "Switch to Standard Card Surface", bundle: .module)
    }

    public static var switchToFrostedSurface: String {
        String(localized: "Switch to Frosted Glass Surface", bundle: .module)
    }

    public static var clearAllDemoConversations: String {
        String(localized: "Clear All Demo Conversations", bundle: .module)
    }

    public static var demoLabTitle: String {
        String(localized: "Demo Lab", bundle: .module)
    }

    public static var chatTabTitle: String {
        String(localized: "Chat", bundle: .module)
    }

    public static var accentColorLabel: String {
        String(localized: "Accent Color", bundle: .module)
    }

    public static var hapticQuickTestLabel: String {
        String(localized: "Haptic Strength", bundle: .module)
    }

    public static var copilotSheetSubtitle: String {
        String(localized: "Compact half-sheet AssistantIOSCopilotSheet with live context attachment support.", bundle: .module)
    }

    public static func serverStatusFootnote(port: UInt16) -> String {
        String(localized: "Mock OpenAI SSE & MCP server running on 127.0.0.1:\(Int(port)). Switch back to Chat to inspect messages or use the floating accessory bar below.", bundle: .module)
    }
}
