import 'package:flutter/material.dart';
import 'package:jankproof_mcp/engine.dart';

import '../prove_controller.dart';
import 'palette.dart';

/// Record once, then prove: replays before and after, alternating, and
/// shows the verdict per screen.
class ProveView extends StatelessWidget {
  const ProveView({super.key, required this.controller});

  final ProveController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final blocked = c.blockedReason;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (blocked != null)
              _Banner(blocked, error: true)
            else ...[
              const _Step(
                number: 1,
                title: 'Put both versions in one build',
                child: _SetupHelp(),
              ),
              _Step(
                number: 2,
                title: 'Record what to measure',
                child: _RecordStep(controller: c),
              ),
              _Step(
                number: 3,
                title: 'Prove',
                child: _ProveStep(controller: c),
              ),
              if (c.error != null) _Banner(c.error!, error: true),
              for (final w in c.warnings) _Banner(w),
              if (c.results != null) _Results(results: c.results!),
            ],
          ],
        );
      },
    );
  }
}

class _SetupHelp extends StatelessWidget {
  const _SetupHelp();

  @override
  Widget build(BuildContext context) {
    final mono = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontFamily: 'monospace');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'JankProof replays your recording with the old code ("before") and '
          'the new code ("after"), alternating, so a busy machine affects '
          'both sides equally. Keep both versions for now and pick with '
          'JankProof.isAfter, then run the app with "flutter run --profile":',
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: SelectableText(
            'child: JankProof.isAfter ? const NewFeed() : const OldFeed(),',
            style: mono,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'In release builds isAfter is always false. Remove the old version '
          'once the fix is proven.',
        ),
      ],
    );
  }
}

class _RecordStep extends StatelessWidget {
  const _RecordStep({required this.controller});

  final ProveController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final recording = c.phase == ProvePhase.recording;
    final rec = c.recording;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          recording
              ? 'Recording. Use your app now: scroll, tap, open the screens '
                    'you changed. Keep it short (5 to 20 seconds).'
              : 'Your app restarts on its first screen, then records your '
                    'touches, drags and scrolls.',
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (recording)
              FilledButton.icon(
                onPressed: c.stopRecording,
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              )
            else
              FilledButton.tonalIcon(
                onPressed: c.running ? null : c.startRecording,
                icon: const Icon(Icons.fiber_manual_record),
                label: Text(rec == null ? 'Record' : 'Record again'),
              ),
            const SizedBox(width: 12),
            if (rec != null && !recording)
              Flexible(
                child: Text(
                  'Recorded ${(rec.duration.inMilliseconds / 1000).toStringAsFixed(1)} s, '
                  '${rec.inputCount} input events'
                  '${rec.screensOpened.isEmpty ? '' : ', opens ${rec.screensOpened.join(', ')}'}.',
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ProveStep extends StatelessWidget {
  const _ProveStep({required this.controller});

  final ProveController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final canProve =
        c.recording != null && !c.running && c.phase != ProvePhase.recording;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            FilledButton.icon(
              onPressed: canProve ? c.prove : null,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Prove'),
            ),
            const SizedBox(width: 12),
            const Text('Pairs:'),
            const SizedBox(width: 6),
            DropdownButton<int>(
              value: c.pairs,
              onChanged: c.running ? null : (v) => c.setPairs(v!),
              items: const [
                DropdownMenuItem(value: 6, child: Text('6 (quick)')),
                DropdownMenuItem(value: 10, child: Text('10')),
                DropdownMenuItem(value: 20, child: Text('20 (small changes)')),
              ],
            ),
            if (c.running) ...[
              const SizedBox(width: 12),
              TextButton(onPressed: c.cancel, child: const Text('Cancel')),
            ],
          ],
        ),
        if (c.running) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: c.phase == ProvePhase.warmingUp ? null : c.progress,
          ),
          const SizedBox(height: 4),
          Text(c.progressText),
        ] else if (c.recording != null && c.results == null)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'While it runs, keep the app on screen and uncovered: on a '
              'computer, put the app window beside this browser, not behind '
              'it. Keep the machine idle. Each pair replays your recording '
              'twice.',
            ),
          ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.results});

  final Map<String, ProveResult> results;

  @override
  Widget build(BuildContext context) {
    final whole = results[''];
    final screens = results.entries.where((e) => e.key.isNotEmpty).toList()
      ..sort((a, b) => _rank(a.value.status).compareTo(_rank(b.value.status)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text('Results', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final MapEntry(key: screen, value: r) in screens)
          VerdictCard(title: 'Screen $screen', result: r),
        if (whole != null) VerdictCard(title: 'Whole recording', result: whole),
      ],
    );
  }

  /// Clear changes first, then no change, then can't compare.
  static int _rank(ProveStatus s) => switch (s) {
    ProveStatus.regressed => 0,
    ProveStatus.improved => 1,
    ProveStatus.noClearChange => 2,
    ProveStatus.cannotCompare => 3,
  };
}

class VerdictCard extends StatelessWidget {
  const VerdictCard({super.key, required this.title, required this.result});

  final String title;
  final ProveResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = JankPalette.of(context);
    final (label, color) = switch (result.status) {
      ProveStatus.improved => ('Faster', palette.good),
      ProveStatus.regressed => ('Slower', theme.colorScheme.error),
      ProveStatus.noClearChange => (
        'No clear change',
        theme.colorScheme.outline,
      ),
      ProveStatus.cannotCompare => ("Can't compare", palette.warning),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(label, style: TextStyle(color: color)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
              ],
            ),
            const SizedBox(height: 8),
            Text(result.verdict),
            if (result.evidence.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(result.evidence, style: theme.textTheme.bodySmall),
            ],
            for (final n in result.notes)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $n', style: theme.textTheme.bodySmall),
              ),
            if (result.comparisons.isNotEmpty) ...[
              const SizedBox(height: 8),
              _MetricTable(result: result),
            ],
          ],
        ),
      ),
    );
  }
}

class _MetricTable extends StatelessWidget {
  const _MetricTable({required this.result});

  final ProveResult result;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    String ms(double v) => '${v.toStringAsFixed(2)} ms';
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth()},
      defaultColumnWidth: const IntrinsicColumnWidth(),
      children: [
        TableRow(
          children: [
            for (final h in ['', 'Before', 'After', 'Change', 'Pairs faster'])
              Padding(
                padding: const EdgeInsets.only(right: 16, bottom: 2),
                child: Text(
                  h,
                  style: style?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        for (final MapEntry(key: m, value: c) in result.comparisons.entries)
          TableRow(
            children: [
              for (final cell in [
                m.label,
                ms(c.beforeMedian),
                ms(c.afterMedian),
                '${c.medianChangePct >= 0 ? '+' : ''}${c.medianChangePct.toStringAsFixed(1)}%',
                '${c.faster} of ${c.pairs}',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Text(
                    cell,
                    style: m == result.headline
                        ? style?.copyWith(fontWeight: FontWeight.w600)
                        : style,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title, required this.child});

  final int number;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(radius: 12, child: Text('$number')),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 6),
                child,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner(this.text, {this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final color = error
        ? Theme.of(context).colorScheme.error
        : JankPalette.of(context).warning;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text),
    );
  }
}
