//
//  AssistantDemoApp.swift
//  AssistantDemo
//
//  Cross-platform Demo entry point powered by `AssistantDemoShared`.
//

#if canImport(AssistantDemoShared)
import AssistantDemoShared
#endif
import AssistantKit
import AssistantUI
import SwiftUI

#if os(macOS)
import AppKit

final class DemoAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        true
    }
}

@main
struct AssistantDemoApp: App {
    @NSApplicationDelegateAdaptor(DemoAppDelegate.self) private var appDelegate
    @State private var coordinator = DemoCoordinator()

    var body: some Scene {
        WindowGroup("AssistantKit Demo") {
            DemoRootView(coordinator: coordinator)
                .frame(minWidth: 920, minHeight: 640)
        }
        .defaultSize(width: 1120, height: 760)
    }
}

private struct DemoRootView: View {
    @Bindable var coordinator: DemoCoordinator

    var body: some View {
        AssistantMacView(
            assistant: coordinator.assistant,
            codeActions: coordinator.codeActions,
            scopeToolbarContent: {
                demoToolsMenu
            },
            leadingComposerSettings: { EmptyView() },
            extraAttachActions: {
                Button {
                    coordinator.attachSampleEXIFImage()
                } label: {
                    Label(DemoStrings.attachSampleEXIFPhoto, systemImage: "photo.badge.plus")
                }
                Button {
                    coordinator.attachSamplePDFAsText()
                } label: {
                    Label(DemoStrings.attachSamplePDFText, systemImage: "doc.richtext")
                }
                Button {
                    coordinator.attachSamplePDFAsImages()
                } label: {
                    Label(DemoStrings.attachSamplePDFImages, systemImage: "rectangle.stack")
                }
            },
            welcomeSubtitle: {
                Text(coordinator.welcomeSubtitleText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        )
        .assistantTheme(coordinator.currentTheme)
        .overlay(alignment: .bottomTrailing) {
            if let banner = coordinator.bannerMessage {
                Text(banner)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(coordinator.currentTheme.accentSolid, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
                    .padding(16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: coordinator.bannerMessage)
    }

    private var demoToolsMenu: some View {
        Menu {
            Section(DemoStrings.attachmentsAndVisionSection) {
                Button {
                    coordinator.attachSampleEXIFImage()
                } label: {
                    Label(DemoStrings.generateAndAttachEXIFPhoto, systemImage: "photo")
                }
                Button {
                    coordinator.revealSamplePDFInFinder()
                } label: {
                    Label(DemoStrings.revealSamplePDFInFinder, systemImage: "doc.richtext")
                }
                Button {
                    coordinator.copyLargeSampleLogToClipboard()
                } label: {
                    Label(DemoStrings.copyLargeSampleLog, systemImage: "doc.on.clipboard")
                }
                Divider()
                Button {
                    coordinator.switchMockVision(enabled: true)
                } label: {
                    Label(DemoStrings.switchToVisionModel, systemImage: "eye")
                }
                Button {
                    coordinator.switchMockVision(enabled: false)
                } label: {
                    Label(DemoStrings.switchToTextOnlyModel, systemImage: "eye.slash")
                }
            }

            Section(DemoStrings.workflowsSection) {
                Button {
                    let next: AssistantComposerSendBehavior = coordinator.assistant.composerSendBehavior == .returnToSend
                        ? .commandReturnToSend
                        : .returnToSend
                    coordinator.assistant.composerSendBehavior = next
                    coordinator.showBanner(DemoStrings.sendShortcutSwitched(next.localizedTitle))
                } label: {
                    Label(
                        DemoStrings.toggleSendKey(current: coordinator.assistant.composerSendBehavior.localizedTitle),
                        systemImage: "return"
                    )
                }
                Button {
                    coordinator.triggerApprovalWorkflow()
                } label: {
                    Label(DemoStrings.triggerApprovalCard, systemImage: "checkmark.shield")
                }
                Button {
                    coordinator.triggerMCPWorkflow()
                } label: {
                    Label(DemoStrings.triggerLocalMCPTool, systemImage: "puzzlepiece.extension")
                }
            }

            Section(DemoStrings.themePreviewSection) {
                Button {
                    coordinator.toggleSurfaceStyle()
                } label: {
                    Label(
                        coordinator.surfaceStyle == .frosted
                            ? DemoStrings.switchToStandardSurface
                            : DemoStrings.switchToFrostedSurface,
                        systemImage: "square.on.square"
                    )
                }
                ForEach(DemoCoordinator.DemoAccentPreset.allCases) { preset in
                    Button {
                        coordinator.accentPreset = preset
                    } label: {
                        Label(
                            preset.localizedTitle,
                            systemImage: coordinator.accentPreset == preset ? "checkmark" : "paintpalette"
                        )
                    }
                }
            }

            Divider()

            Button(role: .destructive) {
                coordinator.eraseAllConversations()
            } label: {
                Label(DemoStrings.clearAllDemoConversations, systemImage: "trash")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "flask")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(coordinator.currentTheme.accentColor)
                Text(DemoStrings.demoLabTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(coordinator.currentTheme.accentFill, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}
#elseif os(iOS)
@main
struct AssistantDemoApp: App {
    @State private var coordinator = DemoCoordinator()

    var body: some Scene {
        WindowGroup {
            DemoIOSRootView(coordinator: coordinator)
        }
    }
}
#endif
