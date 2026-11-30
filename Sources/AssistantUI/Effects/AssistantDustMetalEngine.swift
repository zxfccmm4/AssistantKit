//
//  AssistantDustMetalEngine.swift
//  AssistantUI
//
//  Cross-platform CAMetalLayer + 120Hz CADisplayLink renderer hosting active
//  Telegram-style fluid + instanced particle disintegrations on iOS & macOS.
//

import CoreGraphics
import Metal
import QuartzCore
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Pending Emission Request

struct AssistantDustEmission: Identifiable {
    let id = UUID()
    let frame: CGRect
    let image: CGImage
    let delay: TimeInterval
}

// MARK: - Metal Renderer

@MainActor
final class AssistantDustMetalRenderer {
    private final class DustItem {
        let frame: CGRect
        let texture: MTLTexture
        let particleColumns: Int
        let particleRows: Int
        let particleBuffer: MTLBuffer
        let startDelay: TimeInterval

        var elapsedDelay: TimeInterval = 0
        var phase: Float = 0
        var duration: Double = 0
        var isInitialized = false

        var particleCount: Int {
            particleColumns * particleRows
        }

        init?(device: MTLDevice, frame: CGRect, cgImage: CGImage, delay: TimeInterval) {
            guard frame.width >= 2, frame.height >= 2,
                  let texture = Self.makePremultipliedTexture(device: device, cgImage: cgImage)
            else {
                return nil
            }

            // 1 particle per point for normal cards & bubbles (exact Telegram density),
            // gracefully capping giant full-screen canvases around ~65k particles.
            let area = Double(frame.width * frame.height)
            let maxParticles = 65_000.0
            let step = area > maxParticles ? sqrt(area / maxParticles) : 1.0
            let cols = max(8, Int((Double(frame.width) / step).rounded()))
            let rows = max(8, Int((Double(frame.height) / step).rounded()))
            let count = cols * rows

            // Matches `Particle` in AssistantDustMetalShaders.swift: 8 Float32s = 32 bytes.
            guard let buffer = device.makeBuffer(length: count * 32, options: .storageModePrivate) else {
                return nil
            }
            buffer.label = "AssistantDust.particles"

            self.frame = frame
            self.texture = texture
            self.particleColumns = cols
            self.particleRows = rows
            self.particleBuffer = buffer
            self.startDelay = delay
        }

        private static func makePremultipliedTexture(device: MTLDevice, cgImage: CGImage) -> MTLTexture? {
            let maxDim = 2048
            var width = cgImage.width
            var height = cgImage.height
            guard width > 0, height > 0 else { return nil }
            if width > maxDim || height > maxDim {
                let scale = Double(maxDim) / Double(max(width, height))
                width = max(1, Int(Double(width) * scale))
                height = max(1, Int(Double(height) * scale))
            }

            let bytesPerRow = width * 4
            var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

            guard let ctx = CGContext(
                data: &bytes,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return nil
            }

            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: width,
                height: height,
                mipmapped: false
            )
            desc.usage = .shaderRead
            guard let texture = device.makeTexture(descriptor: desc) else { return nil }
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0,
                withBytes: bytes,
                bytesPerRow: bytesPerRow
            )
            return texture
        }
    }

    // Matches `ParticleFluidParams` in AssistantDustMetalShaders.swift.
    private struct ParticleFluidParams {
        var itemOrigin: SIMD2<Float>
        var itemSize: SIMD2<Float>
        var cellSize: Float
        var isEnabled: Float
    }

    private weak var metalLayer: CAMetalLayer?
    private let pipelines: AssistantDustMetalPipelines
    private var items: [DustItem] = []
    private var fluid: AssistantDustFluidSimulation?
    private var pendingSplats: [AssistantDustFluidSimulation.Splat] = []
    private var rng = SystemRandomNumberGenerator()
    private var lastTimestamp: CFTimeInterval?

    var animationSpeed: Float = 1.05
    var animateDown = false
    var onActiveChanged: ((Bool) -> Void)?

    var hasActiveItems: Bool { !items.isEmpty }

    init?(metalLayer: CAMetalLayer) {
        guard let pipelines = AssistantDustMetalPipelines.shared else { return nil }
        self.metalLayer = metalLayer
        self.pipelines = pipelines

        metalLayer.device = pipelines.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = false
        metalLayer.backgroundColor = nil
        metalLayer.presentsWithTransaction = false
    }

    func enqueue(_ emission: AssistantDustEmission) {
        guard let item = DustItem(
            device: pipelines.device,
            frame: emission.frame,
            cgImage: emission.image,
            delay: emission.delay
        ) else {
            return
        }
        let wasEmpty = items.isEmpty
        items.append(item)
        if wasEmpty {
            lastTimestamp = nil
            onActiveChanged?(true)
        }
        // Render frame 0 immediately so the card is seamlessly covered with zero 1-frame flicker.
        renderFrame(timestamp: CACurrentMediaTime(), forceZeroDelta: wasEmpty)
    }

    func step(timestamp: CFTimeInterval) {
        renderFrame(timestamp: timestamp, forceZeroDelta: false)
    }

    func updateDrawableSize(bounds: CGRect, scale: CGFloat) {
        guard let metalLayer else { return }
        let clampedScale = max(1, min(scale, 3))
        let w = max(1, (bounds.width * clampedScale).rounded())
        let h = max(1, (bounds.height * clampedScale).rounded())
        if metalLayer.contentsScale != clampedScale {
            metalLayer.contentsScale = clampedScale
        }
        let target = CGSize(width: w, height: h)
        if metalLayer.drawableSize != target {
            metalLayer.drawableSize = target
        }
    }

    private func renderFrame(timestamp: CFTimeInterval, forceZeroDelta: Bool) {
        guard let metalLayer else { return }
        let bounds = metalLayer.bounds
        guard bounds.width > 1, bounds.height > 1 else { return }

        let deltaTime: Double
        if forceZeroDelta {
            deltaTime = 0
            lastTimestamp = timestamp
        } else if let prev = lastTimestamp {
            let raw = timestamp - prev
            lastTimestamp = timestamp
            deltaTime = (raw <= 0.0005 || raw >= 0.1) ? (1.0 / 60.0) : raw
        } else {
            lastTimestamp = timestamp
            deltaTime = 0
        }

        let containerHeight = Float(bounds.height)
        var verticalDirection: Float = animateDown ? -1.0 : 1.0

        // Advance phases & generate fluid splats along each item's wandering sweep front.
        var removedAny = false
        for i in stride(from: items.count - 1, through: 0, by: -1) {
            let item = items[i]
            if item.elapsedDelay < item.startDelay {
                item.elapsedDelay += deltaTime
                continue
            }
            let prevPhase = item.phase
            item.phase += Float(deltaTime) * animationSpeed
            item.duration += deltaTime

            // Sweep finishes at phase 0.8; grains then live up to ~2.1s (4.1 sim time at 2x speed).
            if item.phase >= 4.0 && item.duration >= (0.8 / Double(animationSpeed) + 2.1) {
                items.remove(at: i)
                removedAny = true
            } else if deltaTime > 0 {
                let itemOrigin = SIMD2<Float>(Float(item.frame.minX), containerHeight - Float(item.frame.maxY))
                let itemSize = SIMD2<Float>(Float(item.frame.width), Float(item.frame.height))
                let splats = AssistantDustFluidSimulation.dissolveSplats(
                    itemOrigin: itemOrigin,
                    itemSize: itemSize,
                    previousPhase: prevPhase,
                    phase: item.phase,
                    verticalDirection: verticalDirection,
                    generator: &rng
                )
                pendingSplats.append(contentsOf: splats)
            }
        }

        if removedAny && items.isEmpty {
            fluid = nil
            pendingSplats.removeAll()
            clearDrawable(metalLayer: metalLayer)
            onActiveChanged?(false)
            return
        }

        guard !items.isEmpty else { return }

        let fluidSize = SIMD2<Float>(Float(bounds.width), Float(bounds.height))
        if fluid?.size != fluidSize {
            fluid = AssistantDustFluidSimulation(device: pipelines.device, size: fluidSize)
        }

        guard let drawable = metalLayer.nextDrawable(),
              let commandBuffer = pipelines.commandQueue.makeCommandBuffer()
        else {
            return
        }

        // Pass 1: Compute (Fluid solver + Particle init & advection)
        if let computeEncoder = commandBuffer.makeComputeCommandEncoder() {
            var simTimeStep = Float(deltaTime) * 2.0

            if let fluid, deltaTime > 0 {
                fluid.encode(
                    encoder: computeEncoder,
                    pipelines: pipelines,
                    timeStep: simTimeStep,
                    splats: pendingSplats
                )
                pendingSplats.removeAll()
            }

            for item in items {
                var particleCount = SIMD2<UInt32>(UInt32(item.particleColumns), UInt32(item.particleRows))
                let tgSize = MTLSize(width: 64, height: 1, depth: 1)
                let tgCount = MTLSize(width: (item.particleCount + tgSize.width - 1) / tgSize.width, height: 1, depth: 1)

                computeEncoder.setBuffer(item.particleBuffer, offset: 0, index: 0)

                if !item.isInitialized {
                    item.isInitialized = true
                    computeEncoder.setComputePipelineState(pipelines.initializeParticle)
                    computeEncoder.setBytes(&verticalDirection, length: 4, index: 1)
                    computeEncoder.setBytes(&particleCount, length: 8, index: 2)
                    computeEncoder.dispatchThreadgroups(tgCount, threadsPerThreadgroup: tgSize)
                }

                if deltaTime > 0, item.elapsedDelay >= item.startDelay {
                    computeEncoder.setComputePipelineState(pipelines.updateParticle)
                    computeEncoder.setBytes(&particleCount, length: 8, index: 1)
                    var phase = item.phase
                    computeEncoder.setBytes(&phase, length: 4, index: 2)
                    computeEncoder.setBytes(&simTimeStep, length: 4, index: 3)
                    computeEncoder.setBytes(&verticalDirection, length: 4, index: 4)

                    var fluidParams = ParticleFluidParams(
                        itemOrigin: SIMD2<Float>(Float(item.frame.minX), containerHeight - Float(item.frame.maxY)),
                        itemSize: SIMD2<Float>(Float(item.frame.width), Float(item.frame.height)),
                        cellSize: fluid?.cellSize ?? 1.0,
                        isEnabled: fluid != nil ? 1.0 : 0.0
                    )
                    computeEncoder.setBytes(&fluidParams, length: MemoryLayout<ParticleFluidParams>.stride, index: 5)
                    computeEncoder.setTexture(fluid?.streamFunctionTexture ?? item.texture, index: 0)
                    computeEncoder.dispatchThreadgroups(tgCount, threadsPerThreadgroup: tgSize)
                }
            }
            computeEncoder.endEncoding()
        }

        // Pass 2: Render all instanced grains directly into the transparent CAMetalLayer
        let passDesc = MTLRenderPassDescriptor()
        passDesc.colorAttachments[0].texture = drawable.texture
        passDesc.colorAttachments[0].loadAction = .clear
        passDesc.colorAttachments[0].storeAction = .store
        passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        if let renderEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) {
            renderEncoder.setRenderPipelineState(pipelines.renderPipeline)

            let containerW = Float(bounds.width)
            let containerH = Float(bounds.height)

            for item in items {
                let itemOriginY = containerH - Float(item.frame.maxY)
                var normalizedRect = SIMD4<Float>(
                    Float(item.frame.minX) / containerW,
                    itemOriginY / containerH,
                    Float(item.frame.width) / containerW,
                    Float(item.frame.height) / containerH
                )
                var size = SIMD2<Float>(Float(item.frame.width), Float(item.frame.height))
                var resolution = SIMD2<UInt32>(UInt32(item.particleColumns), UInt32(item.particleRows))

                renderEncoder.setVertexBytes(&normalizedRect, length: 16, index: 0)
                renderEncoder.setVertexBytes(&size, length: 8, index: 1)
                renderEncoder.setVertexBytes(&resolution, length: 8, index: 2)
                renderEncoder.setVertexBuffer(item.particleBuffer, offset: 0, index: 3)
                renderEncoder.setFragmentTexture(item.texture, index: 0)

                renderEncoder.drawPrimitives(
                    type: .triangle,
                    vertexStart: 0,
                    vertexCount: 6,
                    instanceCount: item.particleCount
                )
            }

            renderEncoder.endEncoding()
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func clearDrawable(metalLayer: CAMetalLayer) {
        guard let drawable = metalLayer.nextDrawable(),
              let commandBuffer = pipelines.commandQueue.makeCommandBuffer()
        else { return }
        let passDesc = MTLRenderPassDescriptor()
        passDesc.colorAttachments[0].texture = drawable.texture
        passDesc.colorAttachments[0].loadAction = .clear
        passDesc.colorAttachments[0].storeAction = .store
        passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) {
            encoder.endEncoding()
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

// MARK: - Platform Metal Host Views

private final class DisplayLinkBox: @unchecked Sendable {
    var link: CADisplayLink?

    func invalidate() {
        link?.invalidate()
        link = nil
    }

    deinit {
        link?.invalidate()
    }
}

#if os(iOS)
final class AssistantDustMetalHostView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private var metalLayer: CAMetalLayer {
        // Guaranteed by `layerClass`.
        layer as! CAMetalLayer
    }

    private var renderer: AssistantDustMetalRenderer?
    private let displayLinkBox = DisplayLinkBox()
    private var lastProcessedSequence: UInt64 = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isOpaque = false
        setupRenderer()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupRenderer() {
        let r = AssistantDustMetalRenderer(metalLayer: metalLayer)
        r?.onActiveChanged = { [weak self] active in
            self?.setDisplayLinkActive(active)
        }
        renderer = r
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        renderer?.updateDrawableSize(bounds: bounds, scale: max(1, scale))
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            setDisplayLinkActive(false)
        } else {
            let scale = window?.screen.scale ?? traitCollection.displayScale
            renderer?.updateDrawableSize(bounds: bounds, scale: max(1, scale))
            if renderer?.hasActiveItems == true {
                setDisplayLinkActive(true)
            }
        }
    }

    func drainPendingEmissions(from controller: AssistantDisintegrationController) {
        guard controller.emissionSequence != lastProcessedSequence else { return }
        lastProcessedSequence = controller.emissionSequence
        let pending = controller.takePendingEmissions()
        guard !pending.isEmpty else { return }
        let scale = window?.screen.scale ?? traitCollection.displayScale
        renderer?.updateDrawableSize(bounds: bounds, scale: max(1, scale))
        for item in pending {
            renderer?.enqueue(item)
        }
    }

    private func setDisplayLinkActive(_ active: Bool) {
        if active {
            guard displayLinkBox.link == nil, window != nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(handleDisplayLink(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLinkBox.link = link
        } else {
            displayLinkBox.invalidate()
        }
    }

    @objc private func handleDisplayLink(_ link: CADisplayLink) {
        renderer?.step(timestamp: link.timestamp)
    }
}

struct AssistantDustMetalOverlayRepresentable: UIViewRepresentable {
    @Bindable var controller: AssistantDisintegrationController

    func makeUIView(context _: Context) -> AssistantDustMetalHostView {
        let view = AssistantDustMetalHostView()
        controller.metalOverlayView = view
        return view
    }

    func updateUIView(_ uiView: AssistantDustMetalHostView, context _: Context) {
        if controller.metalOverlayView !== uiView {
            controller.metalOverlayView = uiView
        }
        uiView.drainPendingEmissions(from: controller)
    }
}

#elseif os(macOS)
final class AssistantDustMetalHostView: NSView {
    private var metalLayer: CAMetalLayer?
    private var renderer: AssistantDustMetalRenderer?
    private let displayLinkBox = DisplayLinkBox()
    private var lastProcessedSequence: UInt64 = 0

    override var isFlipped: Bool { true }

    override func hitTest(_: NSPoint) -> NSView? { nil }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        let layer = CAMetalLayer()
        layer.isOpaque = false
        self.layer = layer
        self.metalLayer = layer
        setupRenderer()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupRenderer() {
        guard let metalLayer else { return }
        let r = AssistantDustMetalRenderer(metalLayer: metalLayer)
        r?.onActiveChanged = { [weak self] active in
            self?.setDisplayLinkActive(active)
        }
        renderer = r
    }

    override func layout() {
        super.layout()
        metalLayer?.frame = bounds
        let scale = window?.backingScaleFactor ?? 2.0
        renderer?.updateDrawableSize(bounds: bounds, scale: scale)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            setDisplayLinkActive(false)
        } else {
            metalLayer?.frame = bounds
            let scale = window?.backingScaleFactor ?? 2.0
            renderer?.updateDrawableSize(bounds: bounds, scale: scale)
            if renderer?.hasActiveItems == true {
                setDisplayLinkActive(true)
            }
        }
    }

    func drainPendingEmissions(from controller: AssistantDisintegrationController) {
        guard controller.emissionSequence != lastProcessedSequence else { return }
        lastProcessedSequence = controller.emissionSequence
        let pending = controller.takePendingEmissions()
        guard !pending.isEmpty else { return }
        metalLayer?.frame = bounds
        let scale = window?.backingScaleFactor ?? 2.0
        renderer?.updateDrawableSize(bounds: bounds, scale: scale)
        for item in pending {
            renderer?.enqueue(item)
        }
    }

    private func setDisplayLinkActive(_ active: Bool) {
        if active {
            guard displayLinkBox.link == nil, window != nil else { return }
            let link = self.displayLink(target: self, selector: #selector(handleDisplayLink(_:)))
            link.add(to: .main, forMode: .common)
            displayLinkBox.link = link
        } else {
            displayLinkBox.invalidate()
        }
    }

    @objc private func handleDisplayLink(_ link: CADisplayLink) {
        renderer?.step(timestamp: link.timestamp)
    }
}

struct AssistantDustMetalOverlayRepresentable: NSViewRepresentable {
    @Bindable var controller: AssistantDisintegrationController

    func makeNSView(context _: Context) -> AssistantDustMetalHostView {
        let view = AssistantDustMetalHostView()
        controller.metalOverlayView = view
        return view
    }

    func updateNSView(_ nsView: AssistantDustMetalHostView, context _: Context) {
        if controller.metalOverlayView !== nsView {
            controller.metalOverlayView = nsView
        }
        nsView.drainPendingEmissions(from: controller)
    }
}
#endif
