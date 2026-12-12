//
//  DemoIOSRootView.swift
//  AssistantDemoShared
//
//  Shared iOS & iPadOS root view powering both the Xcode `AssistantDemoIOS`
//  app target and the cross-platform `AssistantDemo` SwiftPM target on iOS.
//

#if os(iOS)
import AssistantKit
import AssistantUI
import SwiftUI

public struct DemoIOSRootView: View {
    @Bindable var coordinator: DemoCoordinator
    @State private var selectedTab = 0
    @State private var showCopilotSheet = false
    @State private var showProvidersSheet = false
    @State private var samplePDFURL: URL?

    public init(coordinator: DemoCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        TabView(selection: $selectedTab) {
            AssistantIOSView(
                assistant: coordinator.assistant,
                codeActions: coordinator.codeActions,
                leadingComposerSettings: {
                    composerDemoMenu
                },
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
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
            )
            .tabItem {
                Label(DemoStrings.chatTabTitle, systemImage: "sparkles")
            }
            .tag(0)

            demoLabTab
                .tabItem {
                    Label(DemoStrings.demoLabTitle, systemImage: "flask")
                }
                .tag(1)
        }
        .assistantBottomAccessory(assistant: coordinator.assistant) {
            selectedTab = 0
        }
        .assistantTheme(coordinator.currentTheme)
        .assistantHapticStrength(coordinator.assistant.hapticStrength)
        .tint(coordinator.currentTheme.accentColor)
        .overlay(alignment: .top) {
            if let banner = coordinator.bannerMessage {
                Text(banner)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(coordinator.currentTheme.accentSolid, in: Capsule())
                    .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
                    .padding(.horizontal, 16)
                    .padding(.top, 54)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: coordinator.bannerMessage)
        .sheet(isPresented: $showCopilotSheet) {
            AssistantIOSCopilotSheet(
                assistant: coordinator.assistant,
                contextBadgeTitle: DemoStrings.demoLabTitle,
                contextBadgeIcon: "flask",
                emptySubtitle: DemoStrings.copilotSheetSubtitle,
                codeActions: coordinator.codeActions
            ) {
                DemoFixtures.makeSampleHighResEXIFImageAttachment()
            }
        }
        .sheet(isPresented: $showProvidersSheet) {
            NavigationStack {
                AssistantIOSProvidersView(assistant: coordinator.assistant, showsDoneButton: true)
            }
        }
        .onAppear {
            if samplePDFURL == nil {
                samplePDFURL = DemoFixtures.makeSamplePDFFileURL()
            }
        }
    }

    // MARK: - Composer Inline Demo Menu

    private var composerDemoMenu: some View {
        Menu {
            Section(DemoStrings.workflowsSection) {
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
                Button {
                    showCopilotSheet = true
                } label: {
                    Label(DemoStrings.openCopilotSheet, systemImage: "rectangle.bottomhalf.inset.filled")
                }
            }

            Section(DemoStrings.attachmentsAndVisionSection) {
                Button {
                    coordinator.attachSampleEXIFImage()
                } label: {
                    Label(DemoStrings.generateAndAttachEXIFPhoto, systemImage: "photo")
                }
                Button {
                    coordinator.attachSamplePDFAsText()
                } label: {
                    Label(DemoStrings.attachSamplePDFText, systemImage: "doc.richtext")
                }
                Button {
                    coordinator.copyLargeSampleLogToClipboard()
                } label: {
                    Label(DemoStrings.copySampleLogMobile, systemImage: "doc.on.clipboard")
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
        } label: {
            Image(systemName: "flask")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(coordinator.currentTheme.accentColor)
                .frame(width: 28, height: 28)
                .background(coordinator.currentTheme.accentFill, in: Circle())
        }
        .accessibilityLabel(DemoStrings.demoLabTitle)
    }

    // MARK: - Tab 2: Dedicated Demo Lab

    private var demoLabTab: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        coordinator.attachSampleEXIFImage()
                        selectedTab = 0
                    } label: {
                        Label(DemoStrings.generateAndAttachEXIFPhoto, systemImage: "photo")
                    }

                    Button {
                        coordinator.attachSamplePDFAsText()
                        selectedTab = 0
                    } label: {
                        Label(DemoStrings.attachSamplePDFText, systemImage: "doc.text")
                    }

                    Button {
                        coordinator.attachSamplePDFAsImages()
                        selectedTab = 0
                    } label: {
                        Label(DemoStrings.attachSamplePDFImages, systemImage: "rectangle.stack")
                    }

                    if let samplePDFURL {
                        ShareLink(item: samplePDFURL) {
                            Label(DemoStrings.shareSamplePDF, systemImage: "square.and.arrow.up")
                        }
                    }

                    Button {
                        coordinator.copyLargeSampleLogToClipboard()
                    } label: {
                        Label(DemoStrings.copySampleLogMobile, systemImage: "doc.on.clipboard")
                    }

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
                } header: {
                    Text(DemoStrings.attachmentsAndVisionSection)
                }

                Section {
                    Button {
                        coordinator.triggerApprovalWorkflow()
                        selectedTab = 0
                    } label: {
                        Label(DemoStrings.triggerApprovalCard, systemImage: "checkmark.shield")
                    }

                    Button {
                        coordinator.triggerMCPWorkflow()
                        selectedTab = 0
                    } label: {
                        Label(DemoStrings.triggerLocalMCPTool, systemImage: "puzzlepiece.extension")
                    }

                    Button {
                        showCopilotSheet = true
                    } label: {
                        Label(DemoStrings.openCopilotSheet, systemImage: "rectangle.bottomhalf.inset.filled")
                    }

                    Button {
                        showProvidersSheet = true
                    } label: {
                        Label(DemoStrings.openProvidersAndSettings, systemImage: "slider.horizontal.3")
                    }
                } header: {
                    Text(DemoStrings.mobileWorkflowsSection)
                }

                Section {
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

                    Picker(DemoStrings.accentColorLabel, selection: $coordinator.accentPreset) {
                        ForEach(DemoCoordinator.DemoAccentPreset.allCases) { preset in
                            Text(preset.localizedTitle).tag(preset)
                        }
                    }
                    .onChange(of: coordinator.accentPreset) { _, _ in
                        AssistantHaptics.play(.selection, strength: coordinator.assistant.hapticStrength)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(DemoStrings.hapticQuickTestLabel)
                            .font(.subheadline)
                        Picker(
                            DemoStrings.hapticQuickTestLabel,
                            selection: Binding(
                                get: { coordinator.assistant.hapticStrength },
                                set: { next in
                                    coordinator.assistant.hapticStrength = next
                                    AssistantHaptics.play(.preview, strength: next)
                                }
                            )
                        ) {
                            ForEach(AssistantHapticStrength.allCases) { level in
                                Text(level.localizedTitle).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text(DemoStrings.themePreviewSection)
                }

                Section {
                    Button(DemoStrings.clearAllDemoConversations, role: .destructive) {
                        coordinator.eraseAllConversations()
                    }
                } footer: {
                    Text(DemoStrings.serverStatusFootnote(port: coordinator.serverPort))
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(DemoStrings.demoLabTitle)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
#endif
