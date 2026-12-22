import 'dart:math' as math;

import '../arena/target_contact.dart';
import '../output/hover_controller.dart';
import '../recognizers/hover_recognizer.dart';
import '../spatial/space_map.dart';

/// One registered target. The render object keeps it up to date.
class HoverTargetEntry extends SpatialTarget {
  HoverTargetEntry(super.box);

  String debugName = 'target';
  bool enabled = true;
  HoverController? controller;

  /// The nearest region around the target.
  HoverRegionMembers? region;

  /// One of the recognizers senses the pointer in the full [region].
  bool sensesRegion = false;

  List<HoverRecognizer> get recognizers => _recognizers;
  List<HoverRecognizer> _recognizers = const [];
  set recognizers(List<HoverRecognizer> value) {
    _recognizers = value;
    senseReach = 0;
    sensesRegion = false;
    for (final recognizer in value) {
      if (!recognizer.passive) continue;
      senseReach = math.max(senseReach, recognizer.reach);
      sensesRegion |= recognizer.inRegion;
    }
  }

  /// The pointers on or near this target, the last used one at the end.
  final List<TargetContact> contacts = [];

  /// The controller got a `HoverEntered` and no `HoverExited` yet.
  bool isEntered = false;

  /// The last used pointer that is on the target, or else near it.
  TargetContact? get mainContact {
    for (final contact in contacts.reversed) {
      if (contact.isOn) return contact;
    }
    return contacts.lastOrNull;
  }
}

/// The targets that belong to one `HoverRegion`.
class HoverRegionMembers {
  final Set<HoverTargetEntry> targets = Set.identity();
}

/// The area of a `HoverRegion`.
class HoverRegionEntry extends SpatialTarget {
  HoverRegionEntry(super.box, this.members);
  HoverRegionMembers members;
}
