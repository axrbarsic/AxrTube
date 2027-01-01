#if os(iOS)
import AVFoundation
import os

/// Камера для комнаты из знаков. Держит только самый свежий кадр: ничего не записывает и не отправляет.
final class RoomCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    /// Настройка и запуск камеры занимают до секунды, поэтому идут здесь, а не на главной очереди.
    private let queue = DispatchQueue(label: "axrtube.room.camera", qos: .userInitiated)
    private let newest = OSAllocatedUnfairLock<RoomFrame?>(uncheckedState: nil)
    // Дальше всё меняется только на `queue`.
    private var isFront: Bool?
    private var count = 0

    var frame: RoomFrame? { newest.withLockUnchecked { $0 } }

    static func isAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
    }

    /// `failed` приходит на главную очередь.
    func run(isFront: Bool, failed: @escaping @MainActor @Sendable () -> Void) {
        queue.async { [self] in
            if self.isFront != isFront, !arrange(isFront) {
                Task { @MainActor in failed() }
                return
            }
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() {
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
            newest.withLockUnchecked { $0 = nil }
        }
    }

    private func arrange(_ isFront: Bool) -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        // Звук ролика камера трогать не должна.
        session.automaticallyConfiguresApplicationAudioSession = false
        session.sessionPreset = .hd1280x720
        session.inputs.forEach(session.removeInput)
        self.isFront = nil
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: isFront ? .front : .back),
              let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return false }
        session.addInput(input)
        if session.outputs.isEmpty {
            guard session.canAddOutput(output) else { return false }
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            session.addOutput(output)
        }
        if let road = output.connection(with: .video) {
            if road.isVideoRotationAngleSupported(90) { road.videoRotationAngle = 90 }
            road.automaticallyAdjustsVideoMirroring = false
            // Себя человек привык видеть как в зеркале.
            if road.isVideoMirroringSupported { road.isVideoMirrored = isFront }
        }
        self.isFront = isFront
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let picture = CMSampleBufferGetImageBuffer(sample) else { return }
        count += 1
        let fresh = RoomFrame(picture: picture, number: count)
        newest.withLockUnchecked { $0 = fresh }
    }
}
#endif
