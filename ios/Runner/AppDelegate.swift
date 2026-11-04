import BackgroundTasks
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let background = BackgroundBridge()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "com.frameflow/background",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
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

  @available(iOS 26.0, *)
  private var continued: BGContinuedProcessingTask?
}
