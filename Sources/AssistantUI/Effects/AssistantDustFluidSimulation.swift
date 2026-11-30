//
//  AssistantDustFluidSimulation.swift
//  AssistantUI
//
//  Coarse 2D GPU Stable Fluids simulation (Stam 1999) with curl + stream-function
//  projection, matching Telegram's DustFluidSimulation. Particles advect along
//  the stream function's level lines so they swirl smoothly in incompressible
//  eddies instead of moving in rigid straight lines.
//

import Foundation
import Metal

@MainActor
final class AssistantDustFluidSimulation {
    struct Splat {
        var position: SIMD2<Float>
        var force: SIMD2<Float>
        var radius: Float
        var padding: Float = 0.0

        init(position: SIMD2<Float>, force: SIMD2<Float>, radius: Float) {
            self.position = position
            self.force = force
            self.radius = radius
        }
    }

    private struct Params {
        var timeStep: Float
        var velocityDissipation: Float
        var pressureScale: Float
    }

    private static let preferredCellSize: Float = 3.0
    private static let maxGridDimension: Float = 256.0
    private static let maxSplatCount = 128

    private static let velocityDissipation: Float = 0.2
    private static let pressureDecay: Float = 0.8
    private static let pressureIterations = 20
    private static let maxStep: Float = 1.0 / 60.0
    private static let streamFunctionIterations = 30

    static let sweepDuration: Float = 0.8
    static let releaseWindow: Float = 0.8
    private static let areaPerSplat: Float = 700.0
    private static let initialSplatCount: Int = 3

    let size: SIMD2<Float>
    let cellSize: Float
    let gridWidth: Int
    let gridHeight: Int

    private var velocity: [MTLTexture]
    private var pressure: [MTLTexture]
    private let divergence: MTLTexture
    private let curl: MTLTexture
    private var streamFunction: [MTLTexture]
    private var isCleared = false

    var streamFunctionTexture: MTLTexture {
        streamFunction[0]
    }

    init?(device: MTLDevice, size: SIMD2<Float>) {
        guard size.x > 0, size.y > 0 else { return nil }

        let cellSize = max(Self.preferredCellSize, max(size.x, size.y) / Self.maxGridDimension)
        let gridWidth = max(1, Int((size.x / cellSize).rounded(.up)))
        let gridHeight = max(1, Int((size.y / cellSize).rounded(.up)))
        self.size = size
        self.cellSize = cellSize
        self.gridWidth = gridWidth
        self.gridHeight = gridHeight

        func makeTexture(_ format: MTLPixelFormat, _ label: String) -> MTLTexture? {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format,
                width: gridWidth,
                height: gridHeight,
                mipmapped: false
            )
            desc.storageMode = .private
            desc.usage = [.shaderRead, .shaderWrite]
            let tex = device.makeTexture(descriptor: desc)
            tex?.label = label
            return tex
        }

        guard let v0 = makeTexture(.rg16Float, "AssistantDustFluid.velocity0"),
              let v1 = makeTexture(.rg16Float, "AssistantDustFluid.velocity1"),
              let p0 = makeTexture(.r16Float, "AssistantDustFluid.pressure0"),
              let p1 = makeTexture(.r16Float, "AssistantDustFluid.pressure1"),
              let div = makeTexture(.r16Float, "AssistantDustFluid.divergence"),
              let curl = makeTexture(.r16Float, "AssistantDustFluid.curl"),
              let sf0 = makeTexture(.r32Float, "AssistantDustFluid.stream0"),
              let sf1 = makeTexture(.r32Float, "AssistantDustFluid.stream1")
        else {
            return nil
        }

        self.velocity = [v0, v1]
        self.pressure = [p0, p1]
        self.divergence = div
        self.curl = curl
        self.streamFunction = [sf0, sf1]
    }

    func encode(
        encoder: MTLComputeCommandEncoder,
        pipelines: AssistantDustMetalPipelines,
        timeStep: Float,
        splats: [Splat]
    ) {
        let tgSize = MTLSize(width: 8, height: 8, depth: 1)
        let tgCount = MTLSize(
            width: (gridWidth + tgSize.width - 1) / tgSize.width,
            height: (gridHeight + tgSize.height - 1) / tgSize.height,
            depth: 1
        )

        func dispatch(_ pipeline: MTLComputePipelineState, _ textures: [MTLTexture]) {
            encoder.setComputePipelineState(pipeline)
            for (idx, tex) in textures.enumerated() {
                encoder.setTexture(tex, index: idx)
            }
            encoder.dispatchThreadgroups(tgCount, threadsPerThreadgroup: tgSize)
        }

        if !isCleared {
            isCleared = true
            for tex in velocity + pressure + [divergence, curl] {
                dispatch(pipelines.fluidClearHalf, [tex])
            }
            for tex in streamFunction {
                dispatch(pipelines.fluidClearFloat, [tex])
            }
        }

        if !splats.isEmpty {
            var gridSplats = splats.suffix(Self.maxSplatCount).map { splat in
                Splat(
                    position: splat.position / cellSize,
                    force: splat.force / cellSize,
                    radius: splat.radius / cellSize
                )
            }
            var splatCount = UInt32(gridSplats.count)
            encoder.setBytes(&gridSplats, length: MemoryLayout<Splat>.stride * gridSplats.count, index: 0)
            encoder.setBytes(&splatCount, length: MemoryLayout<UInt32>.stride, index: 1)
            dispatch(pipelines.fluidSplat, [velocity[0], velocity[1]])
            velocity.swapAt(0, 1)
        }

        guard timeStep > 0 else { return }

        let stepCount = min(4, max(1, Int((timeStep / Self.maxStep).rounded(.up))))
        var params = Params(
            timeStep: timeStep / Float(stepCount),
            velocityDissipation: Self.velocityDissipation,
            pressureScale: Self.pressureDecay
        )

        for _ in 0 ..< stepCount {
            dispatch(pipelines.fluidDivergence, [velocity[0], divergence])

            for i in 0 ..< Self.pressureIterations {
                params.pressureScale = i == 0 ? Self.pressureDecay : 1.0
                encoder.setBytes(&params, length: MemoryLayout<Params>.stride, index: 0)
                dispatch(pipelines.fluidPressure, [pressure[0], divergence, pressure[1]])
                pressure.swapAt(0, 1)
            }

            dispatch(pipelines.fluidGradientSubtract, [pressure[0], velocity[0], velocity[1]])
            velocity.swapAt(0, 1)

            encoder.setBytes(&params, length: MemoryLayout<Params>.stride, index: 0)
            dispatch(pipelines.fluidAdvect, [velocity[0], velocity[1]])
            velocity.swapAt(0, 1)
        }

        dispatch(pipelines.fluidCurl, [velocity[0], curl])
        for _ in 0 ..< Self.streamFunctionIterations {
            dispatch(pipelines.fluidStreamFunction, [streamFunction[0], curl, streamFunction[1]])
            streamFunction.swapAt(0, 1)
        }
    }

    static func sweepProgress(phase: Float) -> Float {
        max(0, min(1, phase / sweepDuration))
    }

    static func dissolveSplats<Generator: RandomNumberGenerator>(
        itemOrigin: SIMD2<Float>,
        itemSize: SIMD2<Float>,
        previousPhase: Float,
        phase: Float,
        verticalDirection: Float,
        generator: inout Generator
    ) -> [Splat] {
        let prevProgress = sweepProgress(phase: previousPhase)
        let progress = sweepProgress(phase: phase)
        if progress <= prevProgress && previousPhase > 0 {
            return []
        }

        var result: [Splat] = []

        func makeSplat(xFraction: Float, magnitude: ClosedRange<Float>, spread: Float) -> Splat {
            let pos = itemOrigin + SIMD2<Float>(
                xFraction * itemSize.x,
                Float.random(in: 0 ... 1, using: &generator) * itemSize.y
            )
            let angle = Float.pi * 0.5 + Float.random(in: -spread ... spread, using: &generator)
            let force = SIMD2<Float>(cos(angle), sin(angle) * verticalDirection)
                * Float.random(in: magnitude, using: &generator)
            return Splat(position: pos, force: force, radius: Float.random(in: 10 ... 18, using: &generator))
        }

        if previousPhase <= 0 {
            for _ in 0 ..< initialSplatCount {
                result.append(makeSplat(xFraction: Float.random(in: 0 ... 1, using: &generator), magnitude: 9 ... 22, spread: .pi))
            }
        }

        let totalCount = max(4.0, itemSize.x * itemSize.y / areaPerSplat)
        let count = Int(totalCount * progress) - Int(totalCount * prevProgress)
        if count > 0 {
            let windowPos = -releaseWindow + (1.0 + releaseWindow) * progress
            let lower = max(0, windowPos)
            let upper = min(1, windowPos + releaseWindow)
            for _ in 0 ..< count {
                let xFrac = lower < upper ? Float.random(in: lower ... upper, using: &generator) : lower
                result.append(makeSplat(xFraction: xFrac, magnitude: 22 ... 56, spread: .pi * 0.3))
            }
        }

        return result
    }
}
