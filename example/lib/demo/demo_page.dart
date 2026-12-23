import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:vin_hover_engine/vin_hover_engine.dart';

import '../morph/morph_controller.dart';
import '../morph/morph_surface.dart';
import 'demo_cards.dart';
import 'flick_cards.dart';
import 'glow_buttons.dart';
import 'self_test.dart';

class DemoKeys {
  static final linkButton = GlobalKey(debugLabel: 'link button');
  static final unlinkButton = GlobalKey(debugLabel: 'unlink icon');
}

class DemoApp extends StatelessWidget {
  const DemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: tealColor,
        scaffoldBackgroundColor: pageColor,
      ),
      home: const DemoPage(),
    );
  }
}

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage>
    with SingleTickerProviderStateMixin {
  late final _morph = MorphController(vsync: this);
  final List<SelfTestResult> _results = [];
  bool _testing = false;

  @override
  void dispose() {
    _morph.dispose();
    super.dispose();
  }

  Future<void> _runSelfTest() async {
    setState(() {
      _testing = true;
      _results.clear();
    });
    final test = MorphSelfTest(
      morph: _morph,
      linkButtonKey: DemoKeys.linkButton,
      unlinkButtonKey: DemoKeys.unlinkButton,
    );
    await test.run((r) {
      if (mounted) setState(() => _results.add(r));
    });
    if (mounted) setState(() => _testing = false);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Hover engine', style: text.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Stop the pointer on the card, or click Link. Stay still '
                  'until the ring is full, then move: the card follows you. '
                  'Click to drop it. The unlink icon on the back widget '
                  'stops the link.',
                  style: TextStyle(color: inkColor, height: 1.4),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: 380,
                  height: 230,
                  child: MorphSurface(
                    controller: _morph,
                    front: FrontCard(
                      onLink: _morph.start,
                      linkButtonKey: DemoKeys.linkButton,
                    ),
                    back: BackCard(
                      onUnlink: _morph.stop,
                      unlinkButtonKey: DemoKeys.unlinkButton,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const GlowButtons(),
                const SizedBox(height: 20),
                const FlickCards(),
                const SizedBox(height: 20),
                _StatusPanel(morph: _morph),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _testing ? null : _runSelfTest,
                      child: Text(_testing ? 'Running test' : 'Run self-test'),
                    ),
                    OutlinedButton(
                      onPressed: _morph.clearDrops,
                      child: const Text('Clear dropped cards'),
                    ),
                  ],
                ),
                if (_testing || _results.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Do not move the mouse while the test runs.',
                    style: TextStyle(color: Color(0xFF5B6773)),
                  ),
                  const SizedBox(height: 8),
                  for (final r in _results) _ResultRow(r),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({required this.morph});
  final MorphController morph;

  @override
  Widget build(BuildContext context) {
    final engine = HoverEngine.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([engine.stats, morph, morph.hover.state]),
      builder: (context, _) {
        final s = engine.stats.value;
        final rows = <(String, String)>[
          ('Phase', morph.phase.name),
          ('Owner of the card', '${morph.hover.state.value.owner ?? '-'}'),
          ('Speed', '${s.speed.toStringAsFixed(0)} px/s'),
          ('Events in last second', '${s.rate}'),
          ('Last stop', s.abruptStop ? 'Abrupt' : 'Smooth'),
          ('Pointer kind', s.kind),
          (
            'Pressure (Force Touch)',
            '${s.pressure.toStringAsFixed(2)}, stage ${s.stage}',
          ),
          (
            'Targets under pointer',
            s.targets.isEmpty ? '-' : s.targets.join(', '),
          ),
          ('Captured by', s.captured ?? '-'),
          ('Last scroll or pan', s.signal),
          ('Dropped cards', '${morph.drops.length}'),
        ];
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFCBD2D9)),
          ),
          child: Column(
            children: [
              for (final (label, value) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: const TextStyle(color: Color(0xFF5B6773)),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          value,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            color: inkColor,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow(this.result);
  final SelfTestResult result;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            result.passed ? Icons.check_circle : Icons.cancel,
            size: 20,
            color: result.passed ? tealColor : rustColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.name,
                  style: const TextStyle(
                    color: inkColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  result.detail,
                  style: const TextStyle(color: Color(0xFF5B6773)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
