import 'package:flutter/material.dart';

import '../live_controller.dart';
import 'frame_chart.dart';
import 'palette.dart';
import 'threads_help.dart';

/// Frame chart plus the per-screen table.
class LiveView extends StatelessWidget {
  const LiveView({super.key, required this.controller, this.onCopy});

  final LiveController controller;
  final void Function(String text, String what)? onCopy;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final frames = controller.frames;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    frames.isEmpty
                        ? 'No frames yet. Flutter only draws when something '
                              'changes: scroll or tap in your app.'
                        : 'Bars above the dashed line missed the '
                              '${controller.budget.ms.toStringAsFixed(2)} ms '
                              'budget. Drag or use the mouse wheel to move '
                              'through time (Ctrl + wheel zooms). Click a bar '
                              'to see that frame.',
                  ),
                ),
                TextButton(
                  onPressed: frames.isEmpty ? null : controller.clear,
                  child: const Text('Clear'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FrameChart(
              frames: frames,
              budget: controller.budget,
              codeFor: controller.codeFor,
              onCopy: onCopy,
            ),
            const SizedBox(height: 6),
            const _Legend(),
            const SizedBox(height: 16),
            if (controller.screens.isNotEmpty)
              ScreenTable(screens: controller.screens),
          ],
        );
      },
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    Widget item(Color c, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, color: c),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 12)),
      ],
    );
    final palette = JankPalette.of(context);
    return Wrap(
      spacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        item(palette.ui, 'UI thread (your Dart code)'),
        item(palette.raster, 'Raster thread (drawing)'),
        const ThreadsHelpButton(),
        item(palette.jank, 'Over budget'),
        const Text(
          'Strip under the bars: which screen was open',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

/// Janky share, worst frame and main cause per screen.
class ScreenTable extends StatelessWidget {
  const ScreenTable({super.key, required this.screens});

  final List<ScreenSummary> screens;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 36,
        dataRowMinHeight: 32,
        dataRowMaxHeight: 36,
        columns: const [
          DataColumn(label: Text('Screen')),
          DataColumn(label: Text('Frames'), numeric: true),
          DataColumn(label: Text('Over budget'), numeric: true),
          DataColumn(label: Text('Slowest'), numeric: true),
          DataColumn(label: Text('Main cause')),
        ],
        rows: [
          for (final s in screens)
            DataRow(
              cells: [
                DataCell(Text(s.screen)),
                DataCell(Text('${s.frames}')),
                DataCell(
                  Text(
                    '${s.janky} (${s.jankPct.toStringAsFixed(0)}%)',
                    style: s.jankPct >= 10
                        ? TextStyle(color: JankPalette.of(context).jank)
                        : null,
                  ),
                ),
                DataCell(Text('${s.worstMs.toStringAsFixed(1)} ms')),
                DataCell(
                  Text(switch (s.cause) {
                    'UI' => 'UI thread',
                    'Raster' => 'Raster thread',
                    'Both' => 'Both threads',
                    _ => '-',
                  }),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
