import Cocoa
import FlutterMacOS

/// The macOS side of the hover engine.
///
/// It is empty for now. Its only job will be to send trackpad pressure
/// (Force Touch) to the engine, because Flutter does not send it.
public class VinHoverEnginePlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {}
}
