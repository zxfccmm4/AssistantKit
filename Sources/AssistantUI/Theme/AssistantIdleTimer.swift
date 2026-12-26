//
//  AssistantIdleTimer.swift
//  AssistantUI
//
//  Reference-counted iOS idle-timer guard that keeps the screen awake while
//  replies are streaming, restoring normal sleep immediately when idle,
//  when views disappear, or when the app enters the background.
//

import SwiftUI

#if os(iOS) && canImport(UIKit)
import UIKit

@MainActor
private final class AssistantIdleTimerCoordinator {
    static let shared = AssistantIdleTimerCoordinator()
    private var activeCount = 0
    private var backgroundObserver: NSObjectProtocol?

    private init() {
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                Self.shared.forceRestore()
            }
        }
    }

    func acquire() {
        activeCount += 1
        applyState()
    }

    func release() {
        guard activeCount > 0 else { return }
        activeCount -= 1
        applyState()
    }

    private func forceRestore() {
        guard Bundle.main.bundleURL.pathExtension != "appex" else { return }
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func applyState() {
        guard Bundle.main.bundleURL.pathExtension != "appex" else { return }
        UIApplication.shared.isIdleTimerDisabled = activeCount > 0
    }
}

private struct AssistantKeepAwakeModifier: ViewModifier {
    let active: Bool
    @State private var isHolding = false

    func body(content: Content) -> some View {
        content
            .onAppear { sync(active) }
            .onChange(of: active) { _, next in sync(next) }
            .onDisappear { sync(false) }
    }

    private func sync(_ shouldHold: Bool) {
        if shouldHold, !isHolding {
            isHolding = true
            AssistantIdleTimerCoordinator.shared.acquire()
        } else if !shouldHold, isHolding {
            isHolding = false
            AssistantIdleTimerCoordinator.shared.release()
        }
    }
}
#endif

public extension View {
    /// Keeps the device screen awake on iOS while `active` is `true` (reference-counted).
    @ViewBuilder
    func assistantKeepAwake(while active: Bool) -> some View {
        #if os(iOS) && canImport(UIKit)
        modifier(AssistantKeepAwakeModifier(active: active))
        #else
        self
        #endif
    }
}
