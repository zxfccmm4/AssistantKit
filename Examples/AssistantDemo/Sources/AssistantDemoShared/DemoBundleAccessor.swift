//
//  DemoBundleAccessor.swift
//  AssistantDemoShared
//
//  Provides `Bundle.module` when `AssistantDemoShared` is compiled as a native
//  Xcode target (where `Localizable.xcstrings` is bundled into `Bundle.main`),
//  while deferring to SwiftPM's synthesized `Bundle.module` under `swift build`.
//

#if !SWIFT_PACKAGE
import Foundation

extension Bundle {
    static let module: Bundle = .main
}
#endif
