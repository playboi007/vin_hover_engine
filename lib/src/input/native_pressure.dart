import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Listens to the macOS plugin. It sends what the trackpad measures
/// (Force Touch), because Flutter for macOS does not.
///
/// One message has three doubles: the AppKit timestamp in seconds, the
/// pressure, and the stage.
void listenToNativePressure(
  void Function(double time, double pressure, int stage) onPressure,
) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
  const channel = BasicMessageChannel<ByteData>(
    'vin_hover_engine/pressure',
    BinaryCodec(),
  );
  channel.setMessageHandler((message) async {
    if (message != null && message.lengthInBytes == 24) {
      onPressure(
        message.getFloat64(0, Endian.host),
        message.getFloat64(8, Endian.host),
        message.getFloat64(16, Endian.host).toInt(),
      );
    }
    return ByteData(0);
  });
  // The plugin starts with the first message.
  channel.send(ByteData(1));
}
