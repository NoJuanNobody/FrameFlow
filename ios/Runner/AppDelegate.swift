import AVFoundation
import BackgroundTasks
import CoreImage
import Flutter
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let background = BackgroundBridge()
  private let camera = CameraCaptureBridge()
  private let segmenter = SubjectSegmenterBridge()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let registrar = engineBridge.applicationRegistrar
    let messenger = registrar.messenger()

    // Background processing channel
    let backgroundChannel = FlutterMethodChannel(
      name: "com.frameflow/background",
      binaryMessenger: messenger
    )
    backgroundChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "begin":
        self.background.begin()
        result(nil)
      case "progress":
        let args = call.arguments as? [String: Any]
        let fraction = args?["fraction"] as? Double ?? 0
        let label = args?["label"] as? String ?? "Creating versions"
        self.background.update(fraction: fraction, label: label)
        result(nil)
      case "end":
        self.background.end(success: true)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // High-fps camera capture channel + live viewfinder PlatformView
    let cameraChannel = FlutterMethodChannel(
      name: "com.frameflow/camera",
      binaryMessenger: messenger
    )
    cameraChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      self.camera.handle(call: call, result: result)
    }
    registrar.register(
      CameraPreviewFactory(session: camera.session),
      withId: "com.frameflow/camera_preview"
    )

    // Apple Vision subject segmentation channel for background blur
    let segmentationChannel = FlutterMethodChannel(
      name: "com.frameflow/segmentation",
      binaryMessenger: messenger
    )
    segmentationChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      self.segmenter.handle(call: call, result: result)
    }
  }
}

/// Live AVFoundation camera preview view for Flutter's UiKitView.
final class CameraPreviewFactory: NSObject, FlutterPlatformViewFactory {
  private let session: AVCaptureSession

  init(session: AVCaptureSession) {
    self.session = session
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    CameraPreviewPlatformView(frame: frame, session: session)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

final class CameraPreviewPlatformView: NSObject, FlutterPlatformView {
  private let containerView: PreviewContainerView

  init(frame: CGRect, session: AVCaptureSession) {
    self.containerView = PreviewContainerView(frame: frame, session: session)
    super.init()
  }

  func view() -> UIView {
    containerView
  }
}

final class PreviewContainerView: UIView {
  private let previewLayer: AVCaptureVideoPreviewLayer

  init(frame: CGRect, session: AVCaptureSession) {
    self.previewLayer = AVCaptureVideoPreviewLayer(session: session)
    super.init(frame: frame)
    backgroundColor = .black
    previewLayer.videoGravity = .resizeAspectFill
    previewLayer.frame = bounds
    layer.addSublayer(previewLayer)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    previewLayer.frame = bounds
  }
}

/// AVFoundation high-frame-rate capture supporting 720p@240, 1080p@120/240, and 4K@60.
final class CameraCaptureBridge: NSObject, AVCaptureFileOutputRecordingDelegate {
  let session = AVCaptureSession()
  private let sessionQueue = DispatchQueue(label: "com.frameflow.camera.session")
  private var videoDevice: AVCaptureDevice?
  private var videoInput: AVCaptureDeviceInput?
  private var audioInput: AVCaptureDeviceInput?
  private let movieOutput = AVCaptureMovieFileOutput()
  private var configuredWidth = 1920
  private var configuredHeight = 1080
  private var configuredFps = 240
  private var activeFormatReady = false
  private var finishResult: FlutterResult?

  func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "configure":
      let args = call.arguments as? [String: Any]
      let width = args?["width"] as? Int ?? 1920
      let height = args?["height"] as? Int ?? 1080
      let fps = args?["fps"] as? Int ?? 240
      configure(width: width, height: height, fps: fps, result: result)
    case "supportedFormats":
      supportedFormats(result: result)
    case "start":
      let args = call.arguments as? [String: Any]
      let width = args?["width"] as? Int ?? configuredWidth
      let height = args?["height"] as? Int ?? configuredHeight
      let fps = args?["fps"] as? Int ?? configuredFps
      startRecording(width: width, height: height, fps: fps, result: result)
    case "finish":
      stopRecording(result: result)
    case "dispose":
      sessionQueue.async { [weak self] in
        self?.session.stopRunning()
        DispatchQueue.main.async { result(nil) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func ensurePermissions(completion: @escaping (Bool, Bool) -> Void) {
    let checkAudio: (Bool) -> Void = { videoGranted in
      guard videoGranted else {
        completion(false, false)
        return
      }
      switch AVCaptureDevice.authorizationStatus(for: .audio) {
      case .authorized:
        completion(true, true)
      case .notDetermined:
        AVCaptureDevice.requestAccess(for: .audio) { audioGranted in
          completion(true, audioGranted)
        }
      default:
        completion(true, false)
      }
    }

    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      checkAudio(true)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { granted in
        checkAudio(granted)
      }
    default:
      completion(false, false)
    }
  }

  private func supportedFormats(result: @escaping FlutterResult) {
    sessionQueue.async {
      guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
        DispatchQueue.main.async { result([String]()) }
        return
      }
      let targets: [(String, Int32, Int32, Double)] = [
        ("720p240", 1280, 720, 240),
        ("1080p120", 1920, 1080, 120),
        ("1080p240", 1920, 1080, 240),
        ("4k60", 3840, 2160, 60),
      ]
      var supported: [String] = []
      for (id, w, h, fps) in targets {
        if self.findFormat(device: device, width: w, height: h, fps: fps) != nil {
          supported.append(id)
        }
      }
      DispatchQueue.main.async { result(supported) }
    }
  }

  private func findFormat(
    device: AVCaptureDevice,
    width: Int32,
    height: Int32,
    fps: Double
  ) -> (AVCaptureDevice.Format, AVFrameRateRange)? {
    var bestMatch: (AVCaptureDevice.Format, AVFrameRateRange)?
    for format in device.formats {
      let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
      guard dims.width == width && dims.height == height else { continue }
      for range in format.videoSupportedFrameRateRanges {
        if range.maxFrameRate >= fps - 0.5 && range.minFrameRate <= fps + 0.5 {
          bestMatch = (format, range)
          return bestMatch
        }
      }
    }
    return bestMatch
  }

  private func configureSessionSync(width: Int, height: Int, fps: Int, allowAudio: Bool) throws {
    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
      throw NSError(
        domain: "com.frameflow.camera",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "No back camera is available on this device."]
      )
    }

    session.beginConfiguration()
    defer { session.commitConfiguration() }

    if videoDevice?.uniqueID != device.uniqueID || videoInput == nil {
      if let existing = videoInput {
        session.removeInput(existing)
      }
      let input = try AVCaptureDeviceInput(device: device)
      if session.canAddInput(input) {
        session.addInput(input)
        videoInput = input
        videoDevice = device
      }
    }

    if allowAudio && audioInput == nil,
       let mic = AVCaptureDevice.default(for: .audio),
       let micInput = try? AVCaptureDeviceInput(device: mic),
       session.canAddInput(micInput) {
      session.addInput(micInput)
      audioInput = micInput
    }

    if !session.outputs.contains(movieOutput) && session.canAddOutput(movieOutput) {
      session.addOutput(movieOutput)
    }

    let match = findFormat(device: device, width: Int32(width), height: Int32(height), fps: Double(fps))
    guard let (chosenFormat, chosenRange) = match else {
      throw NSError(
        domain: "com.frameflow.camera",
        code: 2,
        userInfo: [NSLocalizedDescriptionKey: "This device does not support \(width)x\(height) at \(fps) fps."]
      )
    }

    try device.lockForConfiguration()
    defer { device.unlockForConfiguration() }
    device.activeFormat = chosenFormat
    let clampedFps = min(max(Double(fps), chosenRange.minFrameRate), chosenRange.maxFrameRate)
    let duration = CMTime(value: 1, timescale: CMTimeScale(clampedFps.rounded()))
    device.activeVideoMinFrameDuration = duration
    device.activeVideoMaxFrameDuration = duration

    configuredWidth = width
    configuredHeight = height
    configuredFps = Int(clampedFps.rounded())
    activeFormatReady = true
  }

  private func configure(width: Int, height: Int, fps: Int, result: @escaping FlutterResult) {
    ensurePermissions { [weak self] videoGranted, audioGranted in
      guard let self = self else { return }
      guard videoGranted else {
        DispatchQueue.main.async {
          result(FlutterError(code: "CAMERA_DENIED", message: "Camera permission was denied.", details: nil))
        }
        return
      }
      self.sessionQueue.async {
        do {
          try self.configureSessionSync(width: width, height: height, fps: fps, allowAudio: audioGranted)
          if !self.session.isRunning {
            self.session.startRunning()
          }
          DispatchQueue.main.async { result(nil) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "CAMERA_CONFIG_ERROR", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  private func startRecording(width: Int, height: Int, fps: Int, result: @escaping FlutterResult) {
    ensurePermissions { [weak self] videoGranted, audioGranted in
      guard let self = self else { return }
      guard videoGranted else {
        DispatchQueue.main.async {
          result(FlutterError(code: "CAMERA_DENIED", message: "Camera permission was denied.", details: nil))
        }
        return
      }
      self.sessionQueue.async {
        do {
          if !self.activeFormatReady ||
              self.configuredWidth != width ||
              self.configuredHeight != height ||
              self.configuredFps != fps {
            try self.configureSessionSync(width: width, height: height, fps: fps, allowAudio: audioGranted)
          }
          if !self.session.isRunning {
            self.session.startRunning()
          }
          let dir = FileManager.default.temporaryDirectory.appendingPathComponent("frameflow-capture", isDirectory: true)
          try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
          let stamp = Int(Date().timeIntervalSince1970 * 1000)
          let url = dir.appendingPathComponent("master_\(stamp).mov")
          if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
          }
          self.movieOutput.startRecording(to: url, recordingDelegate: self)
          DispatchQueue.main.async { result(nil) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "CAMERA_START_ERROR", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  private func stopRecording(result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      guard self.movieOutput.isRecording else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      self.finishResult = result
      self.movieOutput.stopRecording()
    }
  }

  func fileOutput(
    _ output: AVCaptureFileOutput,
    didFinishRecordingTo outputFileURL: URL,
    from connections: [AVCaptureConnection],
    error: Error?
  ) {
    let pending = finishResult
    finishResult = nil
    guard let callback = pending else { return }

    if let error = error {
      DispatchQueue.main.async {
        callback(FlutterError(code: "CAMERA_STOP_ERROR", message: error.localizedDescription, details: nil))
      }
      return
    }

    let asset = AVURLAsset(url: outputFileURL)
    let durationMs = Int((CMTimeGetSeconds(asset.duration) * 1000.0).rounded())
    var measuredFps = configuredFps
    var measuredWidth = configuredWidth
    var measuredHeight = configuredHeight
    if let track = asset.tracks(withMediaType: .video).first {
      if track.nominalFrameRate > 0 {
        measuredFps = Int(track.nominalFrameRate.rounded())
      }
      let size = track.naturalSize.applying(track.preferredTransform)
      measuredWidth = Int(abs(size.width).rounded())
      measuredHeight = Int(abs(size.height).rounded())
    }

    let payload: [String: Any] = [
      "path": outputFileURL.path,
      "sourceFps": measuredFps,
      "width": measuredWidth,
      "height": measuredHeight,
      "durationMs": max(durationMs, 0),
    ]
    DispatchQueue.main.async {
      callback(payload)
    }
  }
}

/// Subject-segmented background blur using Apple Vision + CoreImage.
/// Never falls back to a center-weighted mask.
final class SubjectSegmenterBridge {
  private let queue = DispatchQueue(label: "com.frameflow.segmentation")
  private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

  func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "applyBackgroundBlur" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
          let inputPath = args["inputPath"] as? String,
          let outputPath = args["outputPath"] as? String else {
      result(FlutterError(code: "INVALID_ARGS", message: "inputPath and outputPath are required.", details: nil))
      return
    }
    let blurRadius = args["blurRadius"] as? Double ?? 18.0

    guard #available(iOS 15.0, *) else {
      result(FlutterError(
        code: "SEGMENTATION_UNAVAILABLE",
        message: "Apple Vision subject segmentation requires iOS 15 or newer.",
        details: nil
      ))
      return
    }

    queue.async { [weak self] in
      guard let self = self else { return }
      do {
        try self.processVideo(inputPath: inputPath, outputPath: outputPath, blurRadius: blurRadius)
        DispatchQueue.main.async { result(outputPath) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(
            code: "SEGMENTATION_FAILED",
            message: error.localizedDescription,
            details: nil
          ))
        }
      }
    }
  }

  @available(iOS 15.0, *)
  private func processVideo(inputPath: String, outputPath: String, blurRadius: Double) throws {
    let inputURL = URL(fileURLWithPath: inputPath)
    let outputURL = URL(fileURLWithPath: outputPath)
    if FileManager.default.fileExists(atPath: outputPath) {
      try FileManager.default.removeItem(at: outputURL)
    }

    let asset = AVURLAsset(url: inputURL)
    guard let videoTrack = asset.tracks(withMediaType: .video).first else {
      throw NSError(domain: "com.frameflow.segmentation", code: 1, userInfo: [NSLocalizedDescriptionKey: "No video track in input."])
    }

    let reader = try AVAssetReader(asset: asset)
    let readerSettings: [String: Any] = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]
    let readerOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: readerSettings)
    readerOutput.alwaysCopiesSampleData = false
    guard reader.canAdd(readerOutput) else {
      throw NSError(domain: "com.frameflow.segmentation", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not read video frames."])
    }
    reader.add(readerOutput)

    let naturalSize = videoTrack.naturalSize
    let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
    let writerSettings: [String: Any] = [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: Int(naturalSize.width),
      AVVideoHeightKey: Int(naturalSize.height),
    ]
    let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: writerSettings)
    writerInput.transform = videoTrack.preferredTransform
    writerInput.expectsMediaDataInRealTime = false

    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: writerInput,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(naturalSize.width),
        kCVPixelBufferHeightKey as String: Int(naturalSize.height),
      ]
    )
    guard writer.canAdd(writerInput) else {
      throw NSError(domain: "com.frameflow.segmentation", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not configure video writer."])
    }
    writer.add(writerInput)

    let personRequest = VNGeneratePersonSegmentationRequest()
    personRequest.qualityLevel = .balanced
    personRequest.outputPixelFormat = kCVPixelFormatType_OneComponent8

    reader.startReading()
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)

    let handler = VNSequenceRequestHandler()
    while reader.status == .reading {
      guard let sampleBuffer = readerOutput.copyNextSampleBuffer() else { break }
      guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { continue }
      let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

      let originalImage = CIImage(cvPixelBuffer: pixelBuffer)
      let maskImage = try makeSubjectMask(for: pixelBuffer, handler: handler, personRequest: personRequest)
      let scaledMask = maskImage.transformed(by: CGAffineTransform(
        scaleX: originalImage.extent.width / max(maskImage.extent.width, 1),
        y: originalImage.extent.height / max(maskImage.extent.height, 1)
      ))

      let blurred = originalImage
        .clampedToExtent()
        .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blurRadius])
        .cropped(to: originalImage.extent)

      let composited = originalImage.applyingFilter("CIBlendWithMask", parameters: [
        kCIInputBackgroundImageKey: blurred,
        kCIInputMaskImageKey: scaledMask,
      ])

      while !writerInput.isReadyForMoreMediaData {
        Thread.sleep(forTimeInterval: 0.005)
      }

      guard let pool = adaptor.pixelBufferPool else { continue }
      var outBuffer: CVPixelBuffer?
      CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outBuffer)
      if let outBuffer = outBuffer {
        ciContext.render(composited, to: outBuffer)
        adaptor.append(outBuffer, withPresentationTime: pts)
      }
    }

    writerInput.markAsFinished()
    let sem = DispatchSemaphore(value: 0)
    writer.finishWriting { sem.signal() }
    sem.wait()

    if writer.status == .failed {
      throw writer.error ?? NSError(domain: "com.frameflow.segmentation", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to write segmented video."])
    }
  }

  @available(iOS 15.0, *)
  private func makeSubjectMask(
    for pixelBuffer: CVPixelBuffer,
    handler: VNSequenceRequestHandler,
    personRequest: VNGeneratePersonSegmentationRequest
  ) throws -> CIImage {
    if #available(iOS 17.0, *) {
      let fgRequest = VNGenerateForegroundInstanceMaskRequest()
      let imgHandler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
      try imgHandler.perform([fgRequest])
      if let obs = fgRequest.results?.first, !obs.allInstances.isEmpty {
        let maskBuffer = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: imgHandler)
        return CIImage(cvPixelBuffer: maskBuffer)
      }
    }
    try handler.perform([personRequest], on: pixelBuffer)
    guard let maskPixelBuffer = personRequest.results?.first?.pixelBuffer else {
      throw NSError(
        domain: "com.frameflow.segmentation",
        code: 5,
        userInfo: [NSLocalizedDescriptionKey: "Apple Vision did not detect a subject mask for this frame."]
      )
    }
    return CIImage(cvPixelBuffer: maskPixelBuffer)
  }
}

/// Extra time when the app backgrounds, plus a continued-processing task on iOS 26.
final class BackgroundBridge {
  private var taskId: UIBackgroundTaskIdentifier = .invalid
  private var continuedRegistered = false

  func begin() {
    if taskId == .invalid {
      taskId = UIApplication.shared.beginBackgroundTask(withName: "FrameFlow") { [weak self] in
        self?.end(success: false)
      }
    }
    if #available(iOS 26.0, *) {
      submitContinued()
    }
  }

  func update(fraction: Double, label: String) {
    if #available(iOS 26.0, *) {
      guard let task = continued else { return }
      let clamped = min(max(fraction, 0), 1)
      task.progress.completedUnitCount = Int64((clamped * 1000).rounded())
      task.updateTitle("FrameFlow", subtitle: label)
    }
  }

  func end(success: Bool) {
    if taskId != .invalid {
      UIApplication.shared.endBackgroundTask(taskId)
      taskId = .invalid
    }
    if #available(iOS 26.0, *) {
      continued?.setTaskCompleted(success: success)
      continued = nil
    }
  }

  @available(iOS 26.0, *)
  private func submitContinued() {
    let identifier = "com.frameflow.frameflow.derive"
    if !continuedRegistered {
      continuedRegistered = true
      BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { [weak self] task in
        guard let continued = task as? BGContinuedProcessingTask else {
          task.setTaskCompleted(success: false)
          return
        }
        self?.continued = continued
        continued.progress.totalUnitCount = 1000
        continued.progress.completedUnitCount = 0
        continued.expirationHandler = { [weak self] in
          self?.end(success: false)
        }
      }
    }
    let request = BGContinuedProcessingTaskRequest(
      identifier: identifier,
      title: "Creating versions",
      subtitle: "FrameFlow"
    )
    request.strategy = .fail
    try? BGTaskScheduler.shared.submit(request)
  }

  private var continuedStorage: AnyObject?

  @available(iOS 26.0, *)
  private var continued: BGContinuedProcessingTask? {
    get { continuedStorage as? BGContinuedProcessingTask }
    set { continuedStorage = newValue }
  }
}
