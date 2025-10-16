import Flutter
import UIKit
import AVFoundation
import Vision

protocol CameraManagerProtocol: AnyObject {
    var delegate: CameraManagerDelegate? { get set }
    var isRunning: Bool { get }

    func startCapture(sensitivity: Double) throws
    func stopCapture()
}

protocol CameraManagerDelegate: AnyObject {
    func cameraManager(_ manager: CameraManagerProtocol, didDetectFacePresent isPresent: Bool)
    func cameraManager(_ manager: CameraManagerProtocol, didFailWithError error: Error)
}

class CameraManager: NSObject, CameraManagerProtocol {

    weak var delegate: CameraManagerDelegate?
    private(set) var isRunning: Bool = false

    private var captureSession: AVCaptureSession?
    private var videoOutput: AVCaptureVideoDataOutput?
    private var captureQueue: DispatchQueue?

    private var faceDetectionRequest: VNDetectFaceRectanglesRequest?
    private var lastFaceDetectedTime: TimeInterval = 0
    private var consecutiveNoFaceCount = 0
    private let requiredConsecutiveFrames = 3
    private var lastProcessedTime: TimeInterval = 0
    private let processingInterval: TimeInterval = 0.1

    private var sensitivity: Double = 0.7

    override init() {
        super.init()
    }

    func startCapture(sensitivity: Double) throws {
        guard !isRunning else {
            return
        }

        self.sensitivity = sensitivity
        self.isRunning = true

        resetDetectionState()

        try setupCaptureSession()
        setupFaceDetection()

        captureQueue?.async { [weak self] in
            self?.captureSession?.startRunning()
        }
    }

    func stopCapture() {
        guard isRunning else { return }

        isRunning = false
        captureSession?.stopRunning()
        cleanup()
    }

    private func setupCaptureSession() throws {
        captureSession = AVCaptureSession()
        captureSession?.sessionPreset = .vga640x480

        guard let frontCamera = getFrontCamera() else {
            throw CameraError.frontCameraUnavailable
        }

        try configureCameraDevice(frontCamera)

        let cameraInput = try createCameraInput(device: frontCamera)
        try addInputToSession(cameraInput)

        let videoOutput = createVideoOutput()
        try addOutputToSession(videoOutput)
    }

    private func getFrontCamera() -> AVCaptureDevice? {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera],
            mediaType: .video,
            position: .front
        )

        return discoverySession.devices.first
    }

    private func configureCameraDevice(_ device: AVCaptureDevice) throws {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }

        if device.isFocusModeSupported(.continuousAutoFocus) {
            device.focusMode = .continuousAutoFocus
        }

        if let format = device.formats.first(where: { format in
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            return dimensions.width <= 640 && dimensions.height <= 480
        }) {
            device.activeFormat = format

            let duration = CMTimeMake(value: 1, timescale: 15)
            device.activeVideoMinFrameDuration = duration
            device.activeVideoMaxFrameDuration = duration
        }
    }

    private func createCameraInput(device: AVCaptureDevice) throws -> AVCaptureDeviceInput {
        do {
            return try AVCaptureDeviceInput(device: device)
        } catch {
            throw CameraError.cameraInputFailed(error)
        }
    }

    private func addInputToSession(_ input: AVCaptureDeviceInput) throws {
        guard let session = captureSession, session.canAddInput(input) else {
            throw CameraError.cannotAddInput
        }
        session.addInput(input)
    }

    private func createVideoOutput() -> AVCaptureVideoDataOutput {
        let output = AVCaptureVideoDataOutput()

        output.alwaysDiscardsLateVideoFrames = true

        let queue = DispatchQueue(label: "com.screenaward.capture.queue",
                                qos: .userInitiated,
                                attributes: [],
                                autoreleaseFrequency: .workItem)
        self.captureQueue = queue
        output.setSampleBufferDelegate(self, queue: queue)

        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ]

        return output
    }

    private func addOutputToSession(_ output: AVCaptureVideoDataOutput) throws {
        guard let session = captureSession, session.canAddOutput(output) else {
            throw CameraError.cannotAddOutput
        }
        session.addOutput(output)
        self.videoOutput = output
    }

    private func setupFaceDetection() {
        let request = VNDetectFaceRectanglesRequest(completionHandler: { [weak self] request, error in
            self?.handleFaceDetectionResults(request: request, error: error)
        })

        if #available(iOS 15.0, *) {
            request.revision = VNDetectFaceRectanglesRequestRevision3
        } else {
        }
        self.faceDetectionRequest = request
    }

    private func handleFaceDetectionResults(request: VNRequest, error: Error?) {
        guard isRunning else { return }

        if let error = error {
            delegate?.cameraManager(self, didFailWithError: error)
            return
        }

        let observations = request.results as? [VNFaceObservation] ?? []
        let isFaceDetected = !observations.isEmpty
        let currentTime = Date().timeIntervalSince1970

        processDetectionResult(isFaceDetected: isFaceDetected, currentTime: currentTime)
    }

    private func processDetectionResult(isFaceDetected: Bool, currentTime: TimeInterval) {
        if isFaceDetected {
            consecutiveNoFaceCount = 0
            lastFaceDetectedTime = currentTime
            notifyFacePresent(true)
        } else {
            consecutiveNoFaceCount += 1

            if consecutiveNoFaceCount >= requiredConsecutiveFrames {
                let threshold = calculateAbsenceThreshold()
                if currentTime - lastFaceDetectedTime > threshold {
                    notifyFacePresent(false)
                }
            }
        }
    }

    private func notifyFacePresent(_ isPresent: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.delegate?.cameraManager(self, didDetectFacePresent: isPresent)
        }
    }

    private func calculateAbsenceThreshold() -> TimeInterval {
        return 1.0 + (2.0 * sensitivity)
    }

    private func resetDetectionState() {
        lastFaceDetectedTime = 0
        consecutiveNoFaceCount = 0
        lastProcessedTime = 0
    }

    private func cleanup() {
        captureSession?.stopRunning()
        captureSession = nil
        videoOutput = nil
        captureQueue = nil
        faceDetectionRequest = nil

        resetDetectionState()
    }

    deinit {
        stopCapture()
    }
}

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                      didOutput sampleBuffer: CMSampleBuffer,
                      from connection: AVCaptureConnection) {

        let currentTime = Date().timeIntervalSince1970
        guard currentTime - lastProcessedTime >= processingInterval else { return }
        lastProcessedTime = currentTime

        connection.videoOrientation = .portrait
        connection.isVideoMirrored = true

        processFrameForFaceDetection(sampleBuffer: sampleBuffer)
    }

    func captureOutput(_ output: AVCaptureOutput,
                      didDrop sampleBuffer: CMSampleBuffer,
                      from connection: AVCaptureConnection) {
    }

    private func processFrameForFaceDetection(sampleBuffer: CMSampleBuffer) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let faceDetectionRequest = faceDetectionRequest else {
            return
        }

        let handler = VNImageRequestHandler(
            cvPixelBuffer: pixelBuffer,
            orientation: .up,
            options: [:]
        )

        do {
            try handler.perform([faceDetectionRequest])
        } catch {
        }
    }
}

enum CameraError: Error, LocalizedError {
    case frontCameraUnavailable
    case cameraInputFailed(Error)
    case cannotAddInput
    case cannotAddOutput
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .frontCameraUnavailable:
            return "Front camera is not available on this device"
        case .cameraInputFailed(let underlyingError):
            return "Failed to access camera: \(underlyingError.localizedDescription)"
        case .cannotAddInput:
            return "Cannot add camera input to session"
        case .cannotAddOutput:
            return "Cannot add video output to session"
        case .permissionDenied:
            return "Camera permission is required"
        }
    }
}

public class ScreenAwarePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {

    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?
    private var eventSink: FlutterEventSink?
    private var cameraManager: CameraManagerProtocol?

    public override init() {
        super.init()
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = ScreenAwarePlugin()
        instance.setupChannels(with: registrar)
    }

    private func setupChannels(with registrar: FlutterPluginRegistrar) {
        methodChannel = FlutterMethodChannel(
            name: "screen_aware",
            binaryMessenger: registrar.messenger()
        )
        methodChannel?.setMethodCallHandler(handleMethodCall)

        eventChannel = FlutterEventChannel(
            name: "screen_aware_events",
            binaryMessenger: registrar.messenger()
        )
        eventChannel?.setStreamHandler(self)
    }

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        eventSink = nil
        return nil
    }
}

extension ScreenAwarePlugin {
    public func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getPlatformVersion":
            handleGetPlatformVersion(result)
        case "initialize":
            handleInitialize(call, result)
        case "dispose":
            handleDispose(result)
        case "hasPermission":
            handleHasPermission(result)
        case "requestPermission":
            handleRequestPermission(result)
        case "isRunning":
            handleIsRunning(result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func handleGetPlatformVersion(_ result: FlutterResult) {
        result("iOS " + UIDevice.current.systemVersion)
    }

    private func handleInitialize(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        guard let args = call.arguments as? [String: Any],
              let sensitivity = args["sensitivity"] as? Double else {
            result(FlutterError(code: "INVALID_ARGUMENTS",
                              message: "Sensitivity parameter is required and must be a number",
                              details: nil))
            return
        }

        guard sensitivity >= 0.0 && sensitivity <= 1.0 else {
            result(FlutterError(code: "INVALID_SENSITIVITY",
                              message: "Sensitivity must be between 0.0 and 1.0",
                              details: nil))
            return
        }

        let status = AVCaptureDevice.authorizationStatus(for: .video)
        guard status == .authorized else {
            result(FlutterError(code: "PERMISSION_DENIED",
                              message: "Camera permission is required. Current status: \(status.description)",
                              details: nil))
            return
        }

        initializeCamera(sensitivity: sensitivity, result: result)
    }

    private func initializeCamera(sensitivity: Double, result: @escaping FlutterResult) {
        do {
            let manager = CameraManager()
            manager.delegate = self
            self.cameraManager = manager

            try manager.startCapture(sensitivity: sensitivity)

            result(nil)

        } catch {
            let flutterError = FlutterError(code: "INITIALIZATION_FAILED",
                                          message: error.localizedDescription,
                                          details: nil)
            result(flutterError)
        }
    }

    private func handleDispose(_ result: @escaping FlutterResult) {
        cameraManager?.stopCapture()
        cameraManager = nil
        eventSink = nil

        result(nil)
    }

    private func handleHasPermission(_ result: FlutterResult) {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        let hasPermission = status == .authorized
        result(hasPermission)
    }

    private func handleRequestPermission(_ result: @escaping FlutterResult) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async {
                result(granted)
            }
        }
    }

    private func handleIsRunning(_ result: FlutterResult) {
        let isRunning = cameraManager?.isRunning ?? false
        result(isRunning)
    }
}

extension ScreenAwarePlugin: CameraManagerDelegate {
    func cameraManager(_ manager: CameraManagerProtocol, didDetectFacePresent isPresent: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.eventSink?(isPresent)
        }
    }

    func cameraManager(_ manager: CameraManagerProtocol, didFailWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            let flutterError = FlutterError(code: "CAMERA_ERROR",
                                          message: error.localizedDescription,
                                          details: nil)
            self?.eventSink?(flutterError)
        }
    }
}

extension AVAuthorizationStatus {
    var description: String {
        switch self {
        case .notDetermined: return "Not Determined"
        case .restricted: return "Restricted"
        case .denied: return "Denied"
        case .authorized: return "Authorized"
        @unknown default: return "Unknown"
        }
    }
}