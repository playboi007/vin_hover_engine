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
    <li><a href="#example-app">Example app</a></li>
    <li><a href="#development">Development</a></li>
    <li><a href="#license">License</a></li>
  </ol>
</details>

## About

Flutter gives each widget its own `MouseRegion`, its own timers and its own rules. That is fine for one button. It is hard when a card and the button inside it both want the pointer, when a widget must follow the pointer outside its box, or when a rest of the pointer must start an action.

This package moves that work into one place. A widget registers as a target and adds recognizers. The engine tells each recognizer when the pointer enters, moves, rests, presses and leaves.

It is for Flutter developers who build desktop and web apps with rich hover effects.

<p align="right"><a href="#readme-top">back to top</a></p>

## Status

This is an early prototype (version 0.0.1). The API will change. Do not use it in production.

| Feature | Today |
| --- | --- |
| Enter, exit, move and button callbacks for each target | Works |
| Nested targets: the inner one covers the outer one | Works |
| Pointer capture: a target gets the pointer everywhere | Works |
| One clock for all recognizers, with a filtered pointer speed | Works |
| Correct result under dialogs, clips and scrolled lists | Not yet. See [Limits](#limits) |
| Press outside the bounds of the parent | Not yet |
| Built-in recognizers | Not yet. Write your own, or copy the morph recognizer of the example |
| Force Touch on macOS | Not yet |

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
pointer events --> HoverBinding --> HoverEngine --> recognizers --> your widget
                                        ^
                       HoverTarget registers its place
```

- **`HoverBinding`** gives each pointer event to the engine first, then to Flutter. Normal Flutter gestures do not change.
- **`HoverTarget`** registers its child as a target.
- **`HoverEngine`** finds the targets under the pointer and calculates the speed and the rest time.
- **`HoverRecognizer`** is your code. It gets callbacks and changes what the widget shows.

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

   If your app has its own binding, skip this step. The engine then gets the events through a global route of Flutter.

<p align="right"><a href="#readme-top">back to top</a></p>

## Usage

Write a recognizer. This one opens a preview when the pointer rests for 350 ms:

```dart
class PreviewOnRest extends HoverRecognizer {
  PreviewOnRest(this.open);

  final VoidCallback open;
  bool _inside = false;
  bool _done = false;

  // Ask for a callback in each frame, only while the pointer is here.
  @override
  bool get wantsTicks => _inside && !_done;

  @override
  void onEnter(HoverContext c) => _inside = true;

  @override
  void onExit(HoverContext c) => _inside = _done = false;

  @override
  void onTick(HoverContext c) {
    if (c.covered || c.stillFor < 0.35) return;
    _done = true;
    open();
  }
}
```

Keep the recognizer in a `State`, and give it to a target:

```dart
late final _preview = PreviewOnRest(_openPreview);

@override
Widget build(BuildContext context) => HoverTarget(
  recognizers: [_preview],
  child: Card(
    // A target with no recognizers covers the card. A rest on the button
    // does not open the preview.
    child: Center(
      child: HoverTarget(
        child: FilledButton(onPressed: _save, child: const Text('Save')),
      ),
    ),
  ),
);
```

To follow the pointer outside the target, call `HoverEngine.instance.capture(entry!)`. Call `release(entry!)` when you are done.

<p align="right"><a href="#readme-top">back to top</a></p>

## Limits

The prototype has known defects. Each one has a test in [test/known_defects_test.dart](test/known_defects_test.dart).

- A target under an open dialog still gets hover. The same is true for list items that are scrolled out of view.
- The smallest target wins, also when a larger one is on top of it.
- A rotated target uses its outer box, not its real shape.
- When the content scrolls under a still pointer, or a target is disabled there, the result does not change until the pointer moves.
- When a target is removed, its recognizers get no exit.
- An exception in a recognizer stops the event.
- The cost grows with the number of targets. Use fewer than 100 targets for now.

<p align="right"><a href="#readme-top">back to top</a></p>

## Example app

The example is a card with a chain of effects: rest on the card, it changes into its back side, a ring fills, then the card follows the pointer until you click.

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
flutter test --run-skipped --tags known_defect       # the open defects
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
