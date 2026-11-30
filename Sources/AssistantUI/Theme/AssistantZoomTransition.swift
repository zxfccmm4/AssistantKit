//
//  AssistantZoomTransition.swift
//  AssistantUI
//
//  Cross-platform zoom transition helpers with graceful fallback on older OS releases.
//

import SwiftUI

public extension View {
    @ViewBuilder
    func assistantZoomTransitionSource(id: some Hashable, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            if #available(macOS 15.0, iOS 18.0, *) {
                self.matchedTransitionSource(id: id, in: namespace)
            } else {
                self
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func assistantZoomTransitionDestination(id: some Hashable, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            #if os(iOS)
            if #available(iOS 18.0, *) {
                self.navigationTransition(.zoom(sourceID: id, in: namespace))
            } else {
                self
            }
            #else
            self
            #endif
        } else {
            self
        }
    }
}
