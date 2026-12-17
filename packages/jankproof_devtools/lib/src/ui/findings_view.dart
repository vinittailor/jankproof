import 'package:flutter/material.dart';
import 'package:jankproof_mcp/engine.dart';

import '../live_controller.dart';
import 'palette.dart';

/// Finding cards, most severe first.
class FindingsView extends StatelessWidget {
  const FindingsView({super.key, required this.controller});

  final LiveController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final findings = controller.findings;
        if (findings.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No problems found in the recent frames. Use your app '
                '(scroll, open screens) and findings appear here.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [for (final f in findings) FindingCard(finding: f)],
        );
      },
    );
  }
}

class FindingCard extends StatelessWidget {
  const FindingCard({super.key, required this.finding});

  final Finding finding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (finding.severity) {
      Severity.critical => theme.colorScheme.error,
      Severity.warning => JankPalette.of(context).warning,
      Severity.info => theme.colorScheme.outline,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: color),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(finding.what, style: theme.textTheme.titleMedium),
                    if (!finding.what.contains(finding.where)) ...[
                      const SizedBox(height: 2),
                      Text(finding.where, style: theme.textTheme.bodySmall),
                    ],
                    const SizedBox(height: 8),
                    _Labelled('Why', finding.why),
                    const SizedBox(height: 6),
                    _Labelled('Try next', finding.tryNext),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Labelled extends StatelessWidget {
  const _Labelled(this.label, this.text);

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$label: ',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        TextSpan(text: text),
      ],
    ),
  );
}
