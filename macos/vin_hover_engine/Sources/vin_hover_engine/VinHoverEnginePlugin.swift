import Cocoa
import FlutterMacOS

/// Sends the pressure of the trackpad (Force Touch) to the hover engine,
/// because Flutter does not. Positions and clicks come from Flutter.
public class VinHoverEnginePlugin: NSObject, FlutterPlugin {
  private let messenger: FlutterBinaryMessenger
  private let channel: FlutterBasicMessageChannel
  private var monitor: Any?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = VinHoverEnginePlugin(messenger: registrar.messenger)
    // The Flutter engine keeps this block, and the block keeps the plugin. The
    // hover engine sends one message when it has a target.
    plugin.channel.setMessageHandler { _, reply in
      plugin.start()
      reply(Data([1]))
    }
  }

  private init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    channel = FlutterBasicMessageChannel(
      name: "vin_hover_engine/pressure",
      binaryMessenger: messenger,
      codec: FlutterBinaryCodec.sharedInstance())
  }

  deinit {
    if let monitor { NSEvent.removeMonitor(monitor) }
  }

  private func start() {
    if monitor != nil { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: .pressure) { [weak self] event in
      self?.send(event)
      return event
    }
  }

  private func send(_ event: NSEvent) {
    guard isOnFlutterView(event) else { return }
    let values = [event.timestamp, Double(event.pressure), Double(event.stage)]
    channel.sendMessage(values.withUnsafeBufferPointer { Data(buffer: $0) })
  }

  /// An app can have other views and windows, and more than one Flutter engine.
  private func isOnFlutterView(_ event: NSEvent) -> Bool {
    guard let content = event.window?.contentView else { return false }
    let point = content.superview?.convert(event.locationInWindow, from: nil)
    var responder: NSResponder? = content.hitTest(point ?? event.locationInWindow)
    while let next = responder {
      if let controller = next as? FlutterViewController {
        return controller.engine.binaryMessenger === messenger
      }
      responder = next.nextResponder
    }
    return false
  }
}
