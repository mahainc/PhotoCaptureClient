#if os(iOS)
    import Foundation
    import Metal

    /// The preview's look as a compute kernel off the main thread: a device, a command queue and the
    /// `applyPreviewFilter` pipeline, which taken photos and recorded movies are both baked through.
    struct LookKernel: Sendable {
        let device: MTLDevice
        let commandQueue: MTLCommandQueue
        let pipeline: MTLComputePipelineState

        /// `nil` when the device has no Metal or the kernel cannot be built.
        init?() {
            guard let device = MTLCreateSystemDefaultDevice(),
                let commandQueue = device.makeCommandQueue(),
                let library = try? device.makeDefaultLibrary(bundle: Bundle.module),
                let function = library.makeFunction(name: "applyPreviewFilter"),
                let pipeline = try? device.makeComputePipelineState(function: function)
            else {
                return nil
            }
            self.device = device
            self.commandQueue = commandQueue
            self.pipeline = pipeline
        }
    }
#endif
