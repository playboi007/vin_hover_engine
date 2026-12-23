<a id="readme-top"></a>

<div align="center">

# Hover Engine

**One engine owns the pointer stream, the targets, the hit test and the clock. Widgets only use its output.**

[Report a bug](https://github.com/playboi007/vin_hover_engine/issues) · [Request a feature](https://github.com/playboi007/vin_hover_engine/issues)

[![CI][ci-shield]][ci-url]
[![Flutter][flutter-shield]][flutter-url]
[![Status][status-shield]][status]
[![License: MIT][license-shield]][license-url]

</div>

<details>
  <summary>Table of contents</summary>
  <ol>
    <li><a href="#about">About</a></li>
    <li><a href="#status">Status</a></li>
    <li><a href="#platform-support">Platform support</a></li>
    <li><a href="#how-it-works">How it works</a></li>
    <li><a href="#getting-started">Getting started</a></li>
    <li><a href="#usage">Usage</a></li>
    <li><a href="#limits">Limits</a></li>
    <li><a href="#speed">Speed</a></li>
    <li><a href="#example-app">Example app</a></li>
    <li><a href="#development">Development</a></li>
    <li><a href="#license">License</a></li>
  </ol>
</details>

## About

Flutter gives each widget its own `MouseRegion`, its own timers and its own rules. That is fine for one button. It is hard when a card and the button inside it both want the pointer, when a widget must follow the pointer outside its box, or when a rest of the pointer must start an action.

This package moves that work into one place. A widget registers as a target and says what it wants to know: how near is the pointer, does it rest here, does the user hold it. The engine decides who gets the pointer. The widget gets a state to paint and events to act on.

It is for Flutter developers who build desktop and web apps with rich hover effects.

<p align="right"><a href="#readme-top">back to top</a></p>

## Status

This is an early prototype (version 0.0.1). The API will change. Do not use it in production.

| Feature | Today |
| --- | --- |
| `Approach`: how near is the pointer, also from outside the target | Works |
| `Dwell`: the pointer rests on the target | Works |
| `FlickTo` and `FlickAcross`: the pointer flies to the target and stops, or flies through it | Works |
| `Link`: a long rest ties the target to the pointer | Works |
| Recognizers compete for a target, and a button protects its card | Works |
| A state and a progress that repaint without a rebuild | Works |
| Your own recognizers | Works |
| Pointer capture: a target gets the pointer everywhere | Works |
| Press outside the bounds of the parent, or near a small target | Works |
| Correct result with dialogs, clips, scrolled lists and rotated targets | Works |
| Thousands of targets | Works. See [Speed](#speed) |
| Pressure: Force Touch on macOS, and touch screens or pens that measure it | Built and tested with false events. Not yet with a real trackpad |

<p align="right"><a href="#readme-top">back to top</a></p>

## Platform support

| Platform | Status |
| --- | --- |
| Web (Chrome) | Automatic tests and a release build for each change. |
| macOS | A build for each change. |
| Windows, Linux | The example app has the folders. Not tested. |
| Android, iOS | Not tested. A touch screen has no hover. |

The oldest supported version is Flutter 3.38.0. CI tests 3.38.0 and the newest stable version.

<p align="right"><a href="#readme-top">back to top</a></p>

## How it works

```text
pointer events --> HoverBinding --> HoverEngine --> recognizers compete
                                        ^                  |
                       HoverTarget registers its place     v
                       and paints  <--  state, events, progress
```

- **`HoverBinding`** gives each pointer event to the engine first, then to Flutter. Normal Flutter gestures do not change.
- **`HoverTarget`** registers its child as a target.
- **`HoverEngine`** finds the targets at the pointer and calculates the speed and the rest time.
  - It calculates a position again only when something moved.
  - An index gives the possible targets. Then an exact check of the shape, the clips and the paint order decides.
- **Recognizers** say when they want the target. The rules are simple:
  - Only the top target can start something.
  - The recognizer with the earliest time gets the target and keeps it until it ends.
  - A recognizer with `after` follows another one, for example a link after a dwell.
  - A click closes the target until the pointer moves. So no preview opens after a click.
- **`HoverController`** is the output. While the pointer rests, the engine asks for no frames.

<p align="right"><a href="#readme-top">back to top</a></p>

## Getting started

### Prerequisites

- Flutter 3.38.0 or newer.

### Installation

The package is not on pub.dev. Install it from git.

1. Add the package to `dependencies`.

   ```yaml
   dependencies:
     vin_hover_engine:
       git: https://github.com/playboi007/vin_hover_engine
   ```

2. Start the binding before `runApp`.

   ```dart
   import 'package:vin_hover_engine/vin_hover_engine.dart';

   void main() {
     HoverBinding.ensureInitialized();
     runApp(const MyApp());
   }
   ```

   If your app has its own binding, add `HoverBindingMixin` to it as the last mixin:

   ```dart
   class MyBinding extends SomeOtherBinding with HoverBindingMixin {}
   ```

   Without the binding, hover works, but a press outside the bounds does not. That is also the case in a normal widget test. An integration test can have its own binding only with `flutter drive`, see [example/integration_test](example/integration_test/app_test.dart).

<p align="right"><a href="#readme-top">back to top</a></p>

## Usage

### Rest and preview

```dart
HoverTarget(
  recognizers: const [Dwell()], // 350 ms
  onEvent: (event) => setState(() {
    if (event is DwellStarted) _open = true;
    if (event is DwellEnded) _open = false;
  }),
  child: Card(
    // A target with no recognizers covers the card. A rest on the button does
    // not open the preview.
    child: Center(
      child: HoverTarget(
        child: FilledButton(onPressed: _save, child: const Text('Save')),
      ),
    ),
  ),
)
```

### A glow that grows when the pointer comes nearer

`Approach(120)` senses the pointer up to 120 pixels from the target. `Approach.inRegion()` senses it everywhere in the nearest `HoverRegion`:

```dart
HoverRegion(
  child: Card(
    child: HoverTarget(
      recognizers: const [Approach.inRegion()],
      builder: (context, hover, child) => CustomPaint(
        painter: GlowPainter(hover.state),
        child: child,
      ),
      child: TextButton(onPressed: _open, child: const Text('Open')),
    ),
  ),
)

class GlowPainter extends CustomPainter {
  // The state repaints this painter. No widget is built again.
  GlowPainter(this.state) : super(repaint: state);
  final ValueListenable<HoverState> state;

  @override
  void paint(Canvas canvas, Size size) {
    final glow = state.value.proximity; // 0 = far away, 1 = on the button
    // state.value.local is the position of the pointer.
  }
  // ...
}
```

### Follow the pointer

```dart
HoverTarget(
  recognizers: const [Dwell(), Link(after: Dwell)],
  onEvent: (event) {
    if (event is LinkStarted) _lift();
    if (event is LinkEnded) event.isDrop ? _drop(event.global) : _goBack();
  },
  builder: (context, hover, child) => Stack(
    children: [
      child!,
      // Fills while the pointer rests. It makes frames only during this time.
      ValueListenableBuilder(
        valueListenable: hover.progress<Link>(),
        builder: (_, value, _) => CircularProgressIndicator(value: value),
      ),
    ],
  ),
  child: const Card(),
)
```

A click drops the target. The Escape key, or `hover.stop()`, ends the link with no drop.

### Flicks

There are two of them. `FlickTo` is a fast movement that stops suddenly on the target. `FlickAcross` is a fast movement through the target and out on another side:

```dart
HoverTarget(
  recognizers: const [FlickTo(), FlickAcross()],
  onEvent: (event) {
    if (event is FlickedTo) _open();
    if (event is FlickedAcross) _turnOver(event.direction);
  },
  child: const MyCard(),
)
```

`FlickTo` competes for the target. When it wins, a `Dwell` of the same target does not start, but `Link(after: FlickTo)` can follow. `FlickAcross` only watches, so each target on the way gets it. Both have a `speed`, in logical pixels for each second. The default is 1000. No flick starts while a mouse button is down.

### Your own recognizer

A recognizer is a `const` configuration and a state for each pointer. `vote` says when it wants the target. This one opens a menu when the pointer rests in the corner:

```dart
class RestInCorner extends HoverRecognizer {
  const RestInCorner();
  @override
  int get rank => 2; // wins against a Dwell at the same time
  @override
  HoverRecognizerState createState() => _RestInCornerState();
}

class _RestInCornerState extends HoverRecognizerState<RestInCorner> {
  @override
  HoverVote vote(HoverContext c) => c.local.dx < 24 && c.local.dy < 24
      ? HoverVote(c.restSince + 0.2)
      : HoverVote.none;

  @override
  void onStart(HoverContext c) => emit(CornerOpened(c));
}

class CornerOpened extends HoverEvent {
  CornerOpened(super.c);
}
```

### Press outside the bounds

Flutter does not find a child that is painted outside its parent. With `HoverBinding`, a `HoverTarget` gets the pointer there, and normal gestures in it work.

`pressReach` makes a small target easy to click:

```dart
HoverTarget(
  pressReach: 12, // also reacts 12 px outside its box
  child: IconButton(icon: const Icon(Icons.close), onPressed: _close),
)
```

A widget that is really under the pointer always wins. A dialog on top blocks the target, and a clip cuts off the extended area.

### Capture

Any target can keep the pointer, wherever it goes. For example, start it when a drag starts:

```dart
hover.capture(cursor: SystemMouseCursors.grabbing);
```

Until `hover.release()`, no other target and no Flutter widget gets this pointer. The engine also ends the capture when the user presses Escape or goes to another app, and when the target is removed or disabled. You get a `CaptureEnded` with the reason.

### Pressure

`pressure` goes from 0 to 1, and `stage` is 1 for a click and 2 for a deep click. This card gets smaller while the user presses harder:

```dart
HoverTarget(
  builder: (context, hover, child) => ListenableBuilder(
    listenable: hover.state,
    builder: (context, child) => Transform.scale(
      scale: 1 - 0.1 * hover.state.value.pressure,
      child: child,
    ),
    child: child,
  ),
  child: const MyCard(),
)
```

Flutter for macOS does not send the pressure of the trackpad, so this package has a small macOS plugin for it. A device that does not measure pressure gives 0, also during a click. Then use `isPressed`.

### Tests

A widget test needs no special setup. The engine uses the clock of the test:

```dart
final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
await mouse.moveTo(tester.getCenter(find.byType(HoverTarget)));
await tester.pump(const Duration(milliseconds: 350)); // DwellStarted
```

A test can also press harder. While no button is down, this lasts for 100 ms:

```dart
HoverEngine.instance.addPressure(0.5, stage: 1);
await tester.pump(const Duration(milliseconds: 1));
```

<p align="right"><a href="#readme-top">back to top</a></p>

## Limits

- A mouse sends no events when it is outside the window. This is a rule of the operating system.
- The ink splash of a button starts at the real pointer position. After a press in the `pressReach`, this is outside the button.
- `IgnorePointer` on top of a target is see-through for the pointer, as in Flutter. To cover the target, put an empty `HoverTarget` on top.
- A custom render object that paints its children in another order than its child list can give a wrong order of the targets. `Flow` works.
- Each target in a `HoverRegion` is calculated for each movement in the region. Use `Approach(distance)` when there are hundreds of them.
- The distance uses the box of the target, not its real shape.

<p align="right"><a href="#readme-top">back to top</a></p>

## Speed

The time with 10,000 targets, in a release build on an Apple M1 on battery power. Each value is the median of 60 samples and includes Flutter's own mouse check.

| Case | macOS | Chrome, JavaScript | Chrome, WebAssembly |
| --- | --- | --- | --- |
| One pointer event | 0.20 ms | 0.34 ms | 0.19 ms |
| One pointer event, 50 targets near the pointer have a glow and a dwell | 0.30 ms | 0.50 ms | 0.25 ms |
| After a frame: a list with 1,000 rows of 10 targets scrolled | 0.44 ms | 0.91 ms | 0.58 ms |
| After a frame: all targets moved in one layer | 2.5 ms | 4.5 ms | 1.9 ms |

One frame at 60 Hz has 16.7 ms. To measure it on your computer, run [example/lib/benchmark_main.dart](example/lib/benchmark_main.dart).

<p align="right"><a href="#readme-top">back to top</a></p>

## Example app

The example has a card with a chain of effects: rest on the card, it changes into its back side, a ring fills, then the card follows the pointer until you click. Below it, three buttons glow when the pointer comes nearer, and three cards react to flicks.

```bash
cd example
flutter run -d macos      # or: -d chrome
```

Press **Run self-test** in the app to run the full chain with artificial events.

<p align="right"><a href="#readme-top">back to top</a></p>

## Development

```bash
flutter analyze
flutter test test/engine/hover_engine_test.dart      # one file
```

The full tests, the browser tests and the builds run on GitHub Actions for each pull request.

## License

MIT. See [LICENSE](LICENSE).

<p align="right"><a href="#readme-top">back to top</a></p>

[status]: #status
[ci-shield]: https://github.com/playboi007/vin_hover_engine/actions/workflows/flutter.yml/badge.svg
[ci-url]: https://github.com/playboi007/vin_hover_engine/actions/workflows/flutter.yml
[flutter-shield]: https://img.shields.io/badge/Flutter-%E2%89%A53.38-02569B?logo=flutter&logoColor=white
[flutter-url]: https://flutter.dev
[status-shield]: https://img.shields.io/badge/status-prototype-orange
[license-shield]: https://img.shields.io/badge/license-MIT-green
[license-url]: LICENSE
