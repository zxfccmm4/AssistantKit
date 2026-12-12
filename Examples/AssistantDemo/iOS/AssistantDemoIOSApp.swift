//
//  AssistantDemoIOSApp.swift
//  AssistantDemoIOS
//
//  Turnkey iOS & iPadOS Demo app showcasing `AssistantIOSView`, iOS 26.1+/27
//  Liquid Glass `.assistantBottomAccessory(...)`, `AssistantIOSCopilotSheet`,
//  iOS 18+ Zoom Transitions, configurable haptics, and all mock/real provider flows.
//

#if canImport(AssistantDemoShared)
import AssistantDemoShared
#endif
import SwiftUI

@main
struct AssistantDemoIOSApp: App {
    @State private var coordinator = DemoCoordinator()

    var body: some Scene {
        WindowGroup {
            DemoIOSRootView(coordinator: coordinator)
        }
    }
}
