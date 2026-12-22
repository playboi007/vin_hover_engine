import 'package:flutter/material.dart';

import 'demo/demo_page.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

void main() {
  // The binding must exist before runApp, so the engine sees every event.
  HoverBinding.ensureInitialized();
  runApp(const DemoApp());
}
