import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Wraps the app so JankProof can restart it from a clean state before
/// every recording and replay: first screen, scroll positions at the top,
/// fresh widget state. Same isolate, so it's fast and DevTools stays
/// connected. Global variables and caches are not reset.
class JankProofScope extends StatefulWidget {
  const JankProofScope({super.key, required this.child});

  final Widget child;

  /// The mounted scope, if the app is wrapped.
  static JankProofScopeState? current;

  @override
  State<JankProofScope> createState() => JankProofScopeState();
}

class JankProofScopeState extends State<JankProofScope> {
  int _generation = 0;
  bool _blank = false;

  @override
  void initState() {
    super.initState();
    JankProofScope.current = this;
  }

  @override
  void dispose() {
    if (identical(JankProofScope.current, this)) JankProofScope.current = null;
    super.dispose();
  }

  /// Throws the whole app subtree away and builds it again.
  ///
  /// Shows nothing for one frame first: if the new tree were built in the
  /// same frame, widgets with a GlobalKey (a `navigatorKey`, for example)
  /// would be moved over with their old state instead of starting fresh.
  Future<void> restart() async {
    setState(() => _blank = true);
    await SchedulerBinding.instance.endOfFrame;
    setState(() {
      _blank = false;
      _generation++;
    });
    await SchedulerBinding.instance.endOfFrame;
  }

  @override
  Widget build(BuildContext context) => _blank
      ? const SizedBox.shrink()
      : KeyedSubtree(key: ValueKey(_generation), child: widget.child);
}
