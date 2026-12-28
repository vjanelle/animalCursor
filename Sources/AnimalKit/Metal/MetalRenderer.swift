import Foundation
import Metal
import QuartzCore

/// Resources are allocated once per overlay. Only the joint palette and
/// per-frame constants change. The GPU owns the images until presentation.
package final class MetalRenderer {
    private typealias Vec = SIMD4<Float>
    private struct Vertex {
        let rest, joints: Vec
    }

    private struct Frame {
        let style: SIMD4<UInt32>
        let face, motion, layout: Vec
    }

    private struct Geometry {
        let vertices, indices: MTLBuffer
        let count: Int

        init(_ mesh: CatMesh, device: MTLDevice) throws {
            // Each closed surface has its own vertices. Store its material
            // directly on the vertices so one indexed draw covers the pet.
            var vertices = mesh.vertices.map { vertex in
                let p = vertex.rest, w = vertex.weights
                return Vertex(rest: Vec(Float(p.x), Float(p.y), Float(p.z), 0),
                              joints: Vec(Float(w.first), Float(w.second), Float(w.blend), 0))
            }
            var indices = [UInt32]()
            indices.reserveCapacity(mesh.faces.count * 3)
            for face in mesh.faces {
                let material = Float(face.surface.rawValue)
                for i in [face.a, face.b, face.c] {
                    let v = vertices[i]
                    vertices[i] = Vertex(rest: Vec(v.rest.x, v.rest.y, v.rest.z, material), joints: v.joints)
                    indices.append(UInt32(i))
                }
            }
            func upload<T>(_ items: [T]) throws -> MTLBuffer {
                try items.withUnsafeBytes { bytes in
                    guard let ptr = bytes.baseAddress,
                          let buffer = device.makeBuffer(bytes: ptr, length: bytes.count, options: .storageModeShared)
                    else { throw Failure.buffer }
                    return buffer
                }
            }
            self.vertices = try upload(vertices)
            self.indices = try upload(indices)
            count = indices.count
        }
    }

    enum Failure: Error { case device, buffer, texture, pipeline, encoder }
    package let device: MTLDevice
    private let queue: MTLCommandQueue
    private let geometries: [Breed: Geometry]
    private let meshPipeline, inkPipeline, compositePipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let field, ink: MTLTexture
    private let fieldPass = MTLRenderPassDescriptor()
    private let inkPass = MTLRenderPassDescriptor()
    private let displayPass = MTLRenderPassDescriptor()
    private var transforms = [Vec]()
    private var links = [Vec]()

    package init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue()
        else { throw Failure.device }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: CatShaders.source, options: nil)
        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat,
                      depth: Bool = false) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = format
            if depth { descriptor.depthAttachmentPixelFormat = .depth32Float }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        meshPipeline = try pipeline("skin", "coat", .rgba16Float, depth: true)
        inkPipeline = try pipeline("screen", "ink", .rgba8Unorm)
        compositePipeline = try pipeline("screen", "composite", .bgra8Unorm)
        let z = MTLDepthStencilDescriptor()
        z.depthCompareFunction = .less
        z.isDepthWriteEnabled = true
        guard let state = device.makeDepthStencilState(descriptor: z) else { throw Failure.pipeline }
        depthState = state
        func texture(_ format: MTLPixelFormat) throws -> MTLTexture {
            let side = MeshRenderer.extent * 3
            let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: side,
                                                              height: side, mipmapped: false)
            t.usage = format == .depth32Float ? [.renderTarget] : [.renderTarget, .shaderRead]
            t.storageMode = .private
            guard let result = device.makeTexture(descriptor: t) else { throw Failure.texture }
            return result
        }
        field = try texture(.rgba16Float)
        ink = try texture(.rgba8Unorm)
        fieldPass.colorAttachments[0].texture = field
        fieldPass.colorAttachments[0].loadAction = .clear
        fieldPass.colorAttachments[0].storeAction = .store
        fieldPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        fieldPass.depthAttachment.texture = try texture(.depth32Float)
        fieldPass.depthAttachment.loadAction = .clear
        fieldPass.depthAttachment.storeAction = .dontCare
        fieldPass.depthAttachment.clearDepth = 1
        inkPass.colorAttachments[0].texture = ink
        for pass in [inkPass, displayPass] {
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
        }
        geometries = try Dictionary(uniqueKeysWithValues: Breed.allCases.map {
            ($0, try Geometry(.mesh(for: $0), device: device))
        })
    }

    private func updateBuffers(_ rig: Skeleton, bones: Bool) {
        transforms.removeAll(keepingCapacity: true)
        for bone in rig.palette {
            func column(_ v: V3, _ w: Float = 0) -> Vec { Vec(Float(v.x), Float(v.y), Float(v.z), w) }
            transforms.append(column(bone.x))
            transforms.append(column(bone.y))
            transforms.append(column(bone.z))
            transforms.append(column(bone.translation, 1))
        }
        links.removeAll(keepingCapacity: true)
        guard bones else { return }
        let chains = [[rig.hip, rig.chest, rig.head], [rig.ears[0], rig.head, rig.ears[1]],
                      [rig.hip] + rig.tail] + rig.legs.map {
            [$0.front ? rig.chest : rig.hip, $0.root, $0.elbow, $0.paw]
        }
        for (i, chain) in chains.enumerated() {
            let tint = [0xFFEA58, 0xFFAF78, 0xBF92FF, 0xFF719C, 0x5FE2FF][min(i, 4)]
            for (a, b) in zip(chain, chain.dropFirst()) {
                for p in [a, b] { links.append(Vec(Float(p.x), Float(p.screen.y), Float(p.depth), Float(tint))) }
            }
        }
    }

    /// The test target supplies an offscreen texture here. The app always
    /// supplies the drawable itself, with no readback or synchronous wait.
    func encode(_ pose: Pose, breed: Breed, coat: Coat, pixelsPerPoint: Double,
                bones: Bool, to target: MTLTexture) throws -> MTLCommandBuffer {
        let rig = Skeleton(pose, breed: breed)
        guard let geometry = geometries[breed] else { throw Failure.buffer }
        updateBuffers(rig, bones: bones)
        let flags: UInt32 = (breed == .fold ? 1 : 0) | (coat == .tuxedo ? 2 : 0) | (breed == .fiona ? 4 : 0)
        let openness = Markings(coat, breed, pose).open
        let origin = rig.effectOrigin(pose)
        let angle = pose.roll + pose.dizzy * sin(pose.time * 8) * 0.16
        var frame = Frame(
            style: SIMD4(UInt32(coat.fur), UInt32(coat.stripe), flags, UInt32(links.count / 2)),
            face: Vec(Float(openness), Float(origin.x), Float(origin.y),
                      Float(pose.time.truncatingRemainder(dividingBy: 2 * .pi))),
            motion: Vec(Float(pose.pounce), Float(pose.sleep), Float(pose.dizzy), Float(pose.roll)),
            layout: Vec(Float(1 / pixelsPerPoint), Float(target.width), Float(target.height), Float(angle)))
        guard let command = queue.makeCommandBuffer() else { throw Failure.encoder }
        func pass(_ descriptor: MTLRenderPassDescriptor,
                  _ pipeline: MTLRenderPipelineState) throws -> MTLRenderCommandEncoder {
            guard let encoder = command.makeRenderCommandEncoder(descriptor: descriptor)
            else { throw Failure.encoder }
            encoder.setRenderPipelineState(pipeline)
            return encoder
        }

        let mesh = try pass(fieldPass, meshPipeline)
        mesh.setDepthStencilState(depthState)
        mesh.setVertexBuffer(geometry.vertices, offset: 0, index: 0)
        transforms.withUnsafeBytes { mesh.setVertexBytes($0.baseAddress!, length: $0.count, index: 1) }
        mesh.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
        mesh.drawIndexedPrimitives(type: .triangle, indexCount: geometry.count, indexType: .uint32,
                                   indexBuffer: geometry.indices, indexBufferOffset: 0)
        mesh.endEncoding()

        let outline = try pass(inkPass, inkPipeline)
        outline.setFragmentTexture(field, index: 0)
        outline.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        outline.endEncoding()

        displayPass.colorAttachments[0].texture = target
        defer { displayPass.colorAttachments[0].texture = nil }
        let output = try pass(displayPass, compositePipeline)
        output.setFragmentTexture(ink, index: 0)
        output.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
        if links.isEmpty { links.append(contentsOf: [.zero, .zero]) }
        links.withUnsafeBytes { output.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
        output.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        output.endEncoding()
        return command
    }

    package func present(_ pose: Pose, breed: Breed, coat: Coat, pixelsPerPoint: Double,
                         bones: Bool, on drawable: CAMetalDrawable) throws {
        let command = try encode(pose, breed: breed, coat: coat, pixelsPerPoint: pixelsPerPoint,
                                 bones: bones, to: drawable.texture)
        command.present(drawable)
        command.commit()
    }
}
