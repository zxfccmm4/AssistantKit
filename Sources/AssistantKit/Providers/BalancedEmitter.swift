//
//  BalancedEmitter.swift
//  AssistantKit
//
//  Streaming text pacer that smooths bursty SSE chunks into a steady cadence
//  so Markdown layout feels fluid rather than jumpy.
//

import Foundation

public actor BalancedEmitter {
    private var buffer = ""
    private var isRunning = false
    private var generation: UInt64 = 0
    private var loopTask: Task<Void, Never>?
    private var continuation: CheckedContinuation<Void, Never>?
    private var emittedCharCount = 0

    private let onEmit: @Sendable (String) async -> Void
    private let duration: Double
    private let baseFrequency: Int
    private let adaptiveToLength: Bool
    private var batchSize = 1

    public init(
        duration: Double = 0.35,
        frequency: Int = 30,
        adaptiveToLength: Bool = false,
        onEmit: @escaping @Sendable (String) async -> Void
    ) {
        self.duration = max(0.08, duration)
        self.baseFrequency = max(1, frequency)
        self.adaptiveToLength = adaptiveToLength
        self.onEmit = onEmit
    }

    private var effectiveFrequency: Int {
        guard adaptiveToLength else { return baseFrequency }
        switch emittedCharCount {
        case ..<1_000: return min(baseFrequency, 20)
        case 1_000 ..< 2_000: return min(baseFrequency, 14)
        case 2_000 ..< 5_000: return min(baseFrequency, 8)
        case 5_000 ..< 12_000: return min(baseFrequency, 4)
        default: return min(baseFrequency, 3)
        }
    }

    public func add(_ chunk: String) {
        guard !chunk.isEmpty else { return }
        buffer += chunk
        let freq = effectiveFrequency
        batchSize = max(1, Int(ceil(Double(buffer.count) / Double(max(1, Int(Double(freq) * duration))))))
        dispatchLoopIfRequired()
    }

    public func flushAndWait() async {
        if buffer.isEmpty, !isRunning { return }
        await withCheckedContinuation { cont in
            clean()
            dispatchLoopIfRequired()
            if buffer.isEmpty, !isRunning {
                cont.resume()
            } else {
                continuation = cont
            }
        }
    }

    public func cancel() {
        generation &+= 1
        buffer = ""
        isRunning = false
        loopTask?.cancel()
        loopTask = nil
        clean()
    }

    private func dispatchLoopIfRequired() {
        guard !isRunning else { return }
        isRunning = true
        let activeGeneration = generation
        loopTask = Task {
            while !Task.isCancelled, activeGeneration == generation, !buffer.isEmpty {
                let freq = effectiveFrequency
                let stepDelayMs = max(25, Int(1000.0 / Double(max(1, freq))))
                let targetSteps = max(1, Int(ceil(duration * Double(freq))))
                let dynamicBatch = max(batchSize, Int(ceil(Double(buffer.count) / Double(targetSteps))))
                let len = min(dynamicBatch, buffer.count)
                let emitText = String(buffer.prefix(len))
                buffer.removeFirst(emitText.count)
                emittedCharCount += emitText.count
                await onEmit(emitText)
                if Task.isCancelled || activeGeneration != generation || buffer.isEmpty { break }
                try? await Task.sleep(for: .milliseconds(stepDelayMs))
            }
            if activeGeneration == generation {
                isRunning = false
                loopTask = nil
                clean()
            }
        }
    }

    private func clean() {
        continuation?.resume()
        continuation = nil
    }
}
