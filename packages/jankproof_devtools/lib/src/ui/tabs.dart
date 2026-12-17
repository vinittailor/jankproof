import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../link.dart';
import '../live_controller.dart';
import '../prove_controller.dart';
import 'findings_view.dart';
import 'live_view.dart';
import 'prove_view.dart';

// No devtools_extensions import here: it needs a browser, and keeping it
// out lets these widgets be tested on the VM.

/// Header plus the Live, Findings and Prove tabs.
class JankProofTabs extends StatelessWidget {
  const JankProofTabs({
    super.key,
    required this.info,
    required this.live,
    required this.prove,
    this.copyText,
  });

  final AppInfo info;
  final LiveController live;
  final ProveController prove;

  /// Copies text and confirms with [what]. Inside DevTools this goes
  /// through DevTools (an extension's iframe may not touch the clipboard).
  final void Function(String text, String what)? copyText;

  void _copy(BuildContext context, String text, String what) {
    final copy = copyText;
    if (copy != null) return copy(text, what);
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(what)));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StatusBar(info: info, live: live),
          ListenableBuilder(
            listenable: live,
            builder: (context, _) => TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                const Tab(text: 'Live'),
                Tab(text: 'Findings (${live.findings.length})'),
                const Tab(text: 'Prove'),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: TabBarView(
              children: [
                LiveView(
                  controller: live,
                  onCopy: (text, what) => _copy(context, text, what),
                ),
                FindingsView(controller: live),
                ProveView(controller: prove),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Build mode, refresh rate, device and mode, as chips.
class StatusBar extends StatelessWidget {
  const StatusBar({super.key, required this.info, required this.live});

  final AppInfo info;
  final LiveController live;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final debug = info.buildMode == BuildMode.debug;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const _Logo(),
          _Chip(
            debug ? 'Debug mode: timings not real' : 'Profile mode',
            color: debug ? colors.error : colors.primary,
          ),
          ListenableBuilder(
            listenable: live,
            builder: (context, _) => BudgetChip(live: live, info: info),
          ),
          if (info.isEmulator ?? false)
            _Chip('Emulator: timings not like a phone', color: colors.tertiary),
          if (!info.deepMode)
            _Chip(
              'Frames only. Add JankProof.wrap for screen names and Prove',
              color: colors.tertiary,
            ),
        ],
      ),
    );
  }
}

/// The JankProof logo in the version made for the current theme.
class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Image.asset(
        dark ? 'assets/logo-dark.png' : 'assets/logo-light.png',
        width: 128,
        height: 27.25,
        filterQuality: FilterQuality.medium,
        semanticLabel: 'JankProof',
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.outline;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        border: Border.all(color: c),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: TextStyle(color: c, fontSize: 12)),
    );
  }
}

/// The frame budget chip. Click it to judge frames at another refresh
/// rate (the app's own rate is the default).
class BudgetChip extends StatelessWidget {
  const BudgetChip({super.key, required this.live, required this.info});

  final LiveController live;
  final AppInfo info;

  static const rates = [60.0, 90.0, 120.0, 144.0];

  @override
  Widget build(BuildContext context) {
    final b = live.budget;
    final measured = live.measuredHz;
    String budgetOf(double hz) => (1000 / hz).toStringAsFixed(2);
    return PopupMenuButton<double>(
      key: const ValueKey('budget-chip'),
      tooltip: 'Change the frame budget',
      initialValue: live.overrideHz ?? 0,
      onSelected: (hz) => live.setBudgetHz(hz == 0 ? null : hz),
      itemBuilder: (context) => [
        PopupMenuItem<double>(
          enabled: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Text(
              'The budget is the time each frame has: 1000 ms divided by the '
              'refresh rate. Your app reports ${info.refreshHz.round()} Hz'
              '${measured == null ? '' : ', and frames arrive at about ${measured.round()} Hz'}'
              '.\n\nFlutter tells an app only the rate it runs at now, not '
              'every rate the screen supports. A 90 or 120 Hz phone may still '
              'run your app at 60 Hz, and some phones only switch when the app '
              'asks (for example with the flutter_displaymode package). To '
              'list the rates on Android, run:\nadb shell dumpsys display | '
              'grep refreshRate',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<double>(
          value: 0,
          child: Text(
            'App\'s rate: ${info.refreshHz.round()} Hz, '
            '${budgetOf(info.refreshHz)} ms',
          ),
        ),
        for (final hz in rates)
          PopupMenuItem<double>(
            value: hz,
            child: Text('${hz.round()} Hz: ${budgetOf(hz)} ms per frame'),
          ),
      ],
      child: _Chip(
        '${b.refreshHz.round()} Hz, ${b.ms.toStringAsFixed(2)} ms per frame'
        '${live.overrideHz == null ? '' : ' (your pick)'}  \u25BE',
        color: live.overrideHz == null
            ? null
            : Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
