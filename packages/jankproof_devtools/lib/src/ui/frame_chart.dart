import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jankproof_mcp/engine.dart';

import 'palette.dart';
import 'threads_help.dart';

/// UI and raster time per frame against the budget line, with a ms axis,
/// a time axis and a strip showing which screen was open.
///
/// Follows the newest frames until the user moves back in time (drag,
/// mouse wheel, the arrows or the scrollbar). Clicking a bar selects that
/// frame and shows its numbers, and the code that ran, underneath.
class FrameChart extends StatefulWidget {
  const FrameChart({
    super.key,
    required this.frames,
    required this.budget,
    this.height = 220,
    this.codeFor,
    this.onCopy,
  });

  /// Every kept frame, oldest first.
  final List<FrameSample> frames;
  final FrameBudget budget;
  final double height;

  /// Where a frame's UI time went in the app's code.
  final Future<FrameCode> Function(FrameSample frame)? codeFor;

  /// Copies text for the user (the AI prompt, a file location).
  final void Function(String text, String what)? onCopy;

  static const minSpan = 20, defaultSpan = 120, maxSpan = 1200;

  @override
  State<FrameChart> createState() => FrameChartState();
}

@visibleForTesting
class FrameChartState extends State<FrameChart> {
  int _span = FrameChart.defaultSpan;

  /// Start time of the right-most frame shown, or null to follow live.
  int? _endStart;

  /// Start time of the selected frame.
  int? _selected;

  double _dragCarry = 0;

  List<FrameSample> get _f => widget.frames;

  bool get followingLive => _endStart == null;
  int get span => _span;
  FrameSample? get selected {
    final i = _selectedIndex;
    return i == null ? null : _f[i];
  }

  /// First index whose start is at or after [micros].
  int _lowerBound(int micros) {
    var lo = 0, hi = _f.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_f[mid].startMicros < micros) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  int? get _selectedIndex {
    final s = _selected;
    if (s == null) return null;
    final i = _lowerBound(s);
    return i < _f.length && _f[i].startMicros == s ? i : null;
  }

  /// One past the last frame shown.
  int get _end {
    final e = _endStart;
    if (e == null) return _f.length;
    return math.min(_f.length, math.max(_lowerBound(e) + 1, 1));
  }

  int get _begin => math.max(0, _end - _span);

  void _setEnd(int end) {
    final len = _f.length;
    final clamped = end.clamp(math.min(_span, len), len).toInt();
    _endStart = clamped >= len ? null : _f[clamped - 1].startMicros;
  }

  void pan(int frames) {
    if (_f.isEmpty) return;
    setState(() => _setEnd(_end + frames));
  }

  void zoom(double factor) {
    setState(() {
      final end = _end;
      _span = (_span * factor).round().clamp(
        FrameChart.minSpan,
        FrameChart.maxSpan,
      );
      if (_f.isNotEmpty) _setEnd(end);
    });
  }

  void followLive() => setState(() => _endStart = null);

  void select(int index) {
    setState(() {
      _selected = _f[index].startMicros;
      final end = _end;
      if (index < _begin || index >= end) _setEnd(index + _span ~/ 2 + 1);
    });
  }

  /// Selects the next (or previous) over-budget frame, wrapping around
  /// the ends like find-next in an editor.
  void jumpToJank({required bool forward}) {
    final len = _f.length;
    if (len == 0) return;
    final from = _selectedIndex ?? (forward ? _begin - 1 : _end);
    for (var k = 1; k <= len; k++) {
      final i = ((forward ? from + k : from - k) % len + len) % len;
      if (_f[i].isJanky(widget.budget)) {
        select(i);
        return;
      }
    }
  }

  int? _indexAt(Offset local, double width) {
    final plotW = width - _FramePainter.gutter;
    final dx = local.dx - _FramePainter.gutter;
    if (dx < 0 || plotW <= 0) return null;
    final i = _begin + (dx / (plotW / _span)).floor();
    return i < _end ? i : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final palette = JankPalette.of(context);
    final begin = _begin, end = _end;
    final shown = _f.sublist(begin, end);
    final colors = screenColors(_f, palette);
    final selected = _selectedIndex;
    final len = _f.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toolbar(
          label: len == 0
              ? 'No frames'
              : 'Frames ${begin + 1} to $end of $len'
                    '${followingLive ? ' (live)' : ''}',
          canOlder: begin > 0,
          canNewer: !followingLive,
          canZoomIn: _span > FrameChart.minSpan,
          canZoomOut: _span < FrameChart.maxSpan,
          hasJank: _f.any((f) => f.isJanky(widget.budget)),
          onOlder: () => pan(-_span ~/ 2),
          onNewer: () => pan(_span ~/ 2),
          onZoomIn: () => zoom(0.5),
          onZoomOut: () => zoom(2),
          onPrevJank: () => jumpToJank(forward: false),
          onNextJank: () => jumpToJank(forward: true),
          onLive: followingLive ? null : followLive,
        ),
        SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, box) {
              final slot = (box.maxWidth - _FramePainter.gutter) / _span;
              return Listener(
                onPointerSignal: (event) {
                  if (event is PointerScaleEvent) {
                    // Pinch, or Ctrl + wheel in a browser.
                    if (event.scale > 0) zoom(1 / event.scale);
                    return;
                  }
                  if (event is! PointerScrollEvent) return;
                  GestureBinding.instance.pointerSignalResolver.register(
                    event,
                    (e) {
                      final s = e as PointerScrollEvent;
                      final keys = HardwareKeyboard.instance;
                      if (keys.isControlPressed || keys.isMetaPressed) {
                        zoom(s.scrollDelta.dy > 0 ? 1.25 : 0.8);
                        return;
                      }
                      final d = s.scrollDelta.dx.abs() > s.scrollDelta.dy.abs()
                          ? s.scrollDelta.dx
                          : s.scrollDelta.dy;
                      final frames = (d / math.max(slot, 1)).round();
                      pan(frames == 0 ? d.sign.toInt() : frames);
                    },
                  );
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (d) {
                    _dragCarry -= d.delta.dx / math.max(slot, 0.5);
                    final whole = _dragCarry.truncate();
                    if (whole != 0) {
                      _dragCarry -= whole;
                      pan(whole);
                    }
                  },
                  onHorizontalDragEnd: (_) => _dragCarry = 0,
                  onTapUp: (d) {
                    final i = _indexAt(d.localPosition, box.maxWidth);
                    if (i != null) select(i);
                  },
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Semantics(
                      container: true,
                      label: describeChart(
                        shown,
                        widget.budget,
                        selected: selected == null ? null : _f[selected],
                        selectedNumber: selected == null ? null : selected + 1,
                      ),
                      child: CustomPaint(
                        key: const ValueKey('frame-chart-paint'),
                        size: Size.infinite,
                        painter: _FramePainter(
                          frames: shown,
                          span: _span,
                          budget: widget.budget,
                          ink: ink,
                          palette: palette,
                          screenColors: colors,
                          selected: selected == null ? null : selected - begin,
                          firstStart: len == 0 ? 0 : _f.first.startMicros,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (len > _span)
          Padding(
            padding: const EdgeInsets.fromLTRB(_FramePainter.gutter, 6, 0, 0),
            child: TimeScrollbar(
              begin: begin,
              end: end,
              total: len,
              onMove: (newEnd) => setState(() => _setEnd(newEnd)),
            ),
          ),
        if (shown.any((f) => f.route != null))
          Padding(
            padding: const EdgeInsets.fromLTRB(_FramePainter.gutter, 8, 0, 0),
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Screens:', style: TextStyle(fontSize: 12)),
                for (final e in colors.entries)
                  if (shown.any((f) => f.route == e.key))
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 10, height: 10, color: e.value),
                        const SizedBox(width: 4),
                        Text(
                          e.key ?? 'Before the first screen',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
              ],
            ),
          ),
        if (selected != null)
          FrameDetails(
            frames: _f,
            index: selected,
            budget: widget.budget,
            codeFor: widget.codeFor,
            onCopy: widget.onCopy,
            onClose: () => setState(() => _selected = null),
            onPrev: selected > 0 ? () => select(selected - 1) : null,
            onNext: selected < len - 1 ? () => select(selected + 1) : null,
          ),
      ],
    );
  }
}

/// One colour per screen, in the order screens first appear in [frames],
/// so a screen keeps its colour while you move through time.
@visibleForTesting
Map<String?, Color> screenColors(
  List<FrameSample> frames,
  JankPalette palette,
) {
  final colors = <String?, Color>{};
  for (final f in frames) {
    colors.putIfAbsent(
      f.route,
      () => palette.screens[colors.length % palette.screens.length],
    );
  }
  return colors;
}

/// Labels for the time axis: one decimal, or more when two neighbours
/// would otherwise read the same.
@visibleForTesting
List<String> axisLabels(List<double> seconds) {
  var labels = <String>[];
  for (var digits = 1; digits <= 3; digits++) {
    labels = [for (final t in seconds) '${t.toStringAsFixed(digits)} s'];
    var distinct = true;
    for (var i = 1; i < labels.length; i++) {
      if (labels[i] == labels[i - 1]) distinct = false;
    }
    if (distinct) break;
  }
  return labels;
}

/// What the chart shows, in words, for screen readers.
@visibleForTesting
String describeChart(
  List<FrameSample> shown,
  FrameBudget budget, {
  FrameSample? selected,
  int? selectedNumber,
}) {
  if (shown.isEmpty) return 'Frame chart: no frames yet.';
  final janky = shown.where((f) => f.isJanky(budget)).length;
  final worst = shown.fold<double>(
    0,
    (m, f) => math.max(m, math.max(f.uiMs, f.rasterMs)),
  );
  final text = StringBuffer(
    'Frame chart: ${shown.length} frames shown, $janky over the '
    '${budget.ms.toStringAsFixed(2)} ms budget, slowest '
    '${worst.toStringAsFixed(1)} ms.',
  );
  if (selected != null) {
    text.write(
      ' Selected frame $selectedNumber: UI ${selected.uiMs.toStringAsFixed(2)} '
      'ms, raster ${selected.rasterMs.toStringAsFixed(2)} ms.',
    );
  }
  return text.toString();
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.label,
    required this.canOlder,
    required this.canNewer,
    required this.canZoomIn,
    required this.canZoomOut,
    required this.hasJank,
    required this.onOlder,
    required this.onNewer,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onPrevJank,
    required this.onNextJank,
    required this.onLive,
  });

  final String label;
  final bool canOlder, canNewer, canZoomIn, canZoomOut, hasJank;
  final VoidCallback onOlder, onNewer, onZoomIn, onZoomOut;
  final VoidCallback onPrevJank, onNextJank;
  final VoidCallback? onLive;

  @override
  Widget build(BuildContext context) {
    IconButton button(IconData icon, String tip, VoidCallback? onTap) =>
        IconButton(
          icon: Icon(icon, size: 20),
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
        );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 2,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
        button(Icons.chevron_left, 'Older frames', canOlder ? onOlder : null),
        button(Icons.chevron_right, 'Newer frames', canNewer ? onNewer : null),
        button(
          Icons.zoom_in,
          'Zoom in (fewer frames)',
          canZoomIn ? onZoomIn : null,
        ),
        button(
          Icons.zoom_out,
          'Zoom out (more frames)',
          canZoomOut ? onZoomOut : null,
        ),
        button(
          Icons.skip_previous,
          'Previous over-budget frame',
          hasJank ? onPrevJank : null,
        ),
        button(
          Icons.skip_next,
          'Next over-budget frame',
          hasJank ? onNextJank : null,
        ),
        TextButton.icon(
          onPressed: onLive,
          icon: const Icon(Icons.fiber_manual_record, size: 12),
          label: const Text('Follow live'),
        ),
      ],
    );
  }
}

/// A scrollbar for time: the track is every kept frame, the thumb is the
/// part on screen. Drag the thumb or click the track.
class TimeScrollbar extends StatefulWidget {
  const TimeScrollbar({
    super.key = const ValueKey('frame-chart-scrollbar'),
    required this.begin,
    required this.end,
    required this.total,
    required this.onMove,
  });

  final int begin, end, total;

  /// Called with the new end index (one past the last frame shown).
  final ValueChanged<int> onMove;

  @override
  State<TimeScrollbar> createState() => _TimeScrollbarState();
}

class _TimeScrollbarState extends State<TimeScrollbar> {
  double? _grab;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final shown = widget.end - widget.begin;
        final hidden = math.max(1, widget.total - shown);
        final thumbW = math.max(32.0, w * shown / widget.total);
        final room = math.max(1.0, w - thumbW);
        final left = room * widget.begin / hidden;
        void moveThumbTo(double thumbLeft) => widget.onMove(
          (thumbLeft.clamp(0, room) / room * hidden).round() + shown,
        );
        return MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => moveThumbTo(d.localPosition.dx - thumbW / 2),
            onHorizontalDragStart: (d) {
              final x = d.localPosition.dx;
              _grab = x >= left && x <= left + thumbW ? x - left : thumbW / 2;
            },
            onHorizontalDragUpdate: (d) =>
                moveThumbTo(d.localPosition.dx - (_grab ?? thumbW / 2)),
            onHorizontalDragEnd: (_) => _grab = null,
            child: SizedBox(
              height: 14,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                  Positioned(
                    left: left,
                    width: thumbW,
                    top: 2,
                    bottom: 2,
                    child: Container(
                      decoration: BoxDecoration(
                        color: ink.withValues(
                          alpha: _hover || _grab != null ? 0.45 : 0.3,
                        ),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The numbers for one frame, the code that ran during it, and what its
/// slow thread usually means.
class FrameDetails extends StatefulWidget {
  const FrameDetails({
    super.key,
    required this.frames,
    required this.index,
    required this.budget,
    required this.onClose,
    this.codeFor,
    this.onCopy,
    this.onPrev,
    this.onNext,
  });

  final List<FrameSample> frames;
  final int index;
  final FrameBudget budget;
  final VoidCallback onClose;
  final Future<FrameCode> Function(FrameSample frame)? codeFor;
  final void Function(String text, String what)? onCopy;
  final VoidCallback? onPrev, onNext;

  @override
  State<FrameDetails> createState() => _FrameDetailsState();
}

class _FrameDetailsState extends State<FrameDetails> {
  int? _loadedFor;
  Future<FrameCode>? _code;

  FrameSample get _frame => widget.frames[widget.index];

  void _load() {
    final f = _frame;
    if (_loadedFor == f.startMicros) return;
    _loadedFor = f.startMicros;
    _code = widget.codeFor?.call(f);
  }

  Future<void> _copyForAi() async {
    FrameCode? code;
    try {
      code = await _code;
    } catch (_) {
      code = null;
    }
    widget.onCopy?.call(
      framePrompt(frame: _frame, budget: widget.budget, code: code),
      'Copied a prompt for your AI assistant',
    );
  }

  @override
  Widget build(BuildContext context) {
    _load();
    final frames = widget.frames, index = widget.index, budget = widget.budget;
    final f = _frame;
    final limit = budget.ms;
    final seconds = (f.startMicros - frames.first.startMicros) / 1e6;
    final uiOver = f.uiMs > limit, rasterOver = f.rasterMs > limit;
    final over = uiOver || rasterOver;
    final worst = math.max(f.uiMs, f.rasterMs);

    // How many over-budget frames in a row this one belongs to.
    var run = 0;
    var stutterMs = 0.0;
    if (over) {
      var a = index, b = index;
      while (a > 0 && frames[a - 1].isJanky(budget)) {
        a--;
      }
      while (b < frames.length - 1 && frames[b + 1].isJanky(budget)) {
        b++;
      }
      run = b - a + 1;
      for (var i = a; i <= b; i++) {
        stutterMs += frames[i].slowestMs;
      }
    }

    String ms(double v) => '${v.toStringAsFixed(2)} ms';
    final palette = JankPalette.of(context);
    final jankColor = palette.jank;
    final headline = !over
        ? 'Within budget, ${ms(limit - worst)} to spare.'
        : 'Over budget by ${ms(worst - limit)} on the '
              '${uiOver && rasterOver
                  ? 'UI and raster threads'
                  : uiOver
                  ? 'UI thread'
                  : 'raster thread'}.';
    final advice = [
      if (uiOver)
        'UI thread: your Dart code for the frame: build() methods, layout, '
            'and any other work on the main isolate (parsing, loops, '
            'sorting). The functions below were running while it was built.',
      if (rasterOver)
        'Raster thread: the cost of drawing the layers, which happens in '
            "Flutter's engine, not in your Dart code, so no line of yours "
            'shows up for it. Blur, opacity, clips, shadows and large images '
            'on this screen are the usual causes, and so is the first use of '
            'a shader.',
    ];

    Widget value(String name, double v, Color color, bool bad) => Padding(
      padding: const EdgeInsets.only(right: 20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 10, height: 10, color: bad ? jankColor : color),
          const SizedBox(width: 6),
          Text('$name ', style: const TextStyle(fontSize: 12)),
          Text(
            ms(v),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: bad ? jankColor : null,
            ),
          ),
        ],
      ),
    );

    return Card(
      key: const ValueKey('frame-details'),
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Frame ${index + 1} of ${frames.length}, at '
                    '${seconds.toStringAsFixed(2)} s'
                    '${f.route == null ? '' : ', screen ${f.route}'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (widget.onCopy != null)
                  Tooltip(
                    message:
                        'Copy the numbers and the code location as a request '
                        'for Claude, Copilot, Cursor or any AI assistant',
                    child: TextButton.icon(
                      onPressed: _copyForAi,
                      icon: const Icon(Icons.content_copy, size: 16),
                      label: const Text('Copy for AI'),
                    ),
                  ),
                IconButton(
                  icon: const Icon(Icons.navigate_before, size: 20),
                  tooltip: 'Previous frame',
                  onPressed: widget.onPrev,
                ),
                IconButton(
                  icon: const Icon(Icons.navigate_next, size: 20),
                  tooltip: 'Next frame',
                  onPressed: widget.onNext,
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  tooltip: 'Close',
                  onPressed: widget.onClose,
                ),
              ],
            ),
            Wrap(
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                value('UI', f.uiMs, palette.ui, uiOver),
                value('Raster', f.rasterMs, palette.raster, rasterOver),
                const Padding(
                  padding: EdgeInsets.only(right: 20),
                  child: ThreadsHelpButton(),
                ),
                Text(
                  'Budget ${ms(limit)} (${budget.refreshHz.round()} Hz)',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              headline,
              style: over
                  ? TextStyle(color: jankColor, fontWeight: FontWeight.w600)
                  : null,
            ),
            if (run > 1)
              Text(
                'Part of $run over-budget frames in a row: users see this '
                'as a stutter of about ${stutterMs.round()} ms.',
              ),
            for (final a in advice)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(a, style: const TextStyle(fontSize: 13)),
              ),
            if (_code != null)
              _CodeSection(code: _code!, frame: f, onCopy: widget.onCopy),
          ],
        ),
      ),
    );
  }
}

/// "Where in your code": the app's own functions that were running while
/// the frame was built, from the VM's CPU samples.
class _CodeSection extends StatelessWidget {
  const _CodeSection({required this.code, required this.frame, this.onCopy});

  final Future<FrameCode> code;
  final FrameSample frame;
  final void Function(String text, String what)? onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = TextStyle(
      fontSize: 12,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
    );
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 13);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FutureBuilder<FrameCode>(
        future: code,
        builder: (context, snap) {
          final children = <Widget>[
            Text(
              'Where in your code (UI thread)',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
          ];
          if (snap.connectionState != ConnectionState.done) {
            children.add(
              const Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('Reading the CPU samples for this frame...'),
                ],
              ),
            );
          } else if (snap.hasError) {
            children.add(Text('Could not read CPU samples: ${snap.error}'));
          } else {
            final c = snap.data!;
            if (c.samples == 0) {
              children.add(
                Text(
                  frame.uiMs < 2
                      ? 'This frame\'s UI work took ${frame.uiMs.toStringAsFixed(1)} '
                            'ms, shorter than the VM samples (about one per ms), '
                            'so there is nothing to show.'
                      : 'No CPU samples are left for this frame: the VM keeps '
                            'only the most recent ones. Pick a newer frame.',
                ),
              );
            } else if (c.yourCode.isEmpty) {
              children
                ..add(
                  Text(
                    '${c.samples == 1 ? 'The one CPU sample taken during this frame was not' : 'None of the ${c.samples} CPU samples taken during this frame were'} '
                    'in your own code. The time went to Flutter itself, '
                    'usually because of what your widgets ask for (a large '
                    'layout, many widgets rebuilt). '
                    '${c.samples == 1 ? 'It was' : 'Most samples were'} in:',
                  ),
                )
                ..addAll([
                  for (final s in c.hottest)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, left: 8),
                      child: Text(
                        '${s.frame.name}  ${s.frame.shortLocation}  '
                        '(${s.samples} of ${s.total})',
                        style: mono,
                      ),
                    ),
                ]);
            } else {
              children.add(
                Text(
                  '${c.samples} CPU samples were taken while this frame was '
                  'built (about one per ms). Your functions that were running, '
                  'including what they called. The line is where each function '
                  'starts: the samples say which function ran, not which line '
                  'inside it.',
                  style: muted,
                ),
              );
              for (final s in c.yourCode) {
                children.add(
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 56,
                          child: Text(
                            '${s.sharePct.round()}%',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 80,
                          child: LinearProgressIndicator(
                            value: s.sharePct / 100,
                            color: JankPalette.of(context).ui,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Tooltip(
                            message: s.frame.fullLocation,
                            child: SelectableText(
                              '${s.frame.name}   ${s.frame.shortLocation}',
                              style: mono,
                            ),
                          ),
                        ),
                        if (onCopy != null)
                          IconButton(
                            icon: const Icon(Icons.content_copy, size: 14),
                            tooltip: 'Copy ${s.frame.fullLocation}',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => onCopy!(
                              s.frame.fullLocation,
                              'Copied ${s.frame.shortLocation}',
                            ),
                          ),
                        Text(
                          '  ${s.samples} of ${s.total} samples',
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                );
              }
            }
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          );
        },
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter({
    required this.frames,
    required this.span,
    required this.budget,
    required this.ink,
    required this.palette,
    required this.screenColors,
    required this.selected,
    required this.firstStart,
  });

  /// Width of the ms axis on the left.
  static const gutter = 44.0;
  static const _strip = 8.0, _timeAxis = 16.0;

  final List<FrameSample> frames;
  final int span;
  final FrameBudget budget;
  final Color ink;
  final JankPalette palette;
  final Map<String?, Color> screenColors;
  final int? selected;
  final int firstStart;

  static double _niceStep(double top) {
    for (final s in const [1.0, 2, 4, 5, 8, 10, 20, 25, 50, 100, 200, 500]) {
      if (top / s <= 5) return s.toDouble();
    }
    return 1000;
  }

  void _text(Canvas canvas, String s, Offset at, {bool right = false}) {
    final p = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: ink.withValues(alpha: 0.75), fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, right ? at - Offset(p.width, 0) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final chartH = size.height - _strip - 4 - _timeAxis;
    final plotW = size.width - gutter;
    final slot = plotW / span;
    final worst = frames.fold<double>(
      0,
      (m, f) => math.max(m, math.max(f.uiMs, f.rasterMs)),
    );
    // Scale to the slowest frame on screen, rounded up to a grid line, so
    // every bar fits (the owner saw a 72.9 ms frame cut off at a cap).
    final raw = math.max(budget.ms * 1.5, worst * 1.05);
    final rawStep = _niceStep(raw);
    final top = (raw / rawStep).ceil() * rawStep;
    double y(double ms) => chartH - math.min(ms, top) / top * chartH;

    // Ms axis with grid lines.
    final grid = Paint()
      ..color = ink.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    final step = _niceStep(top);
    for (var v = 0.0; v <= top + 0.001; v += step) {
      final gy = y(v);
      canvas.drawLine(Offset(gutter, gy), Offset(size.width, gy), grid);
      _text(canvas, '${v.round()} ms', Offset(gutter - 4, gy - 6), right: true);
    }

    for (var i = 0; i < frames.length; i++) {
      final f = frames[i];
      final x = gutter + i * slot;
      if (i == selected) {
        canvas.drawRect(
          Rect.fromLTWH(x - 1, 0, slot + 2, chartH),
          Paint()..color = ink.withValues(alpha: 0.14),
        );
      }
      canvas.drawRect(
        Rect.fromLTRB(x, y(f.uiMs), x + slot * 0.45, chartH),
        Paint()..color = f.uiMs > budget.ms ? palette.jank : palette.ui,
      );
      canvas.drawRect(
        Rect.fromLTRB(x + slot * 0.5, y(f.rasterMs), x + slot * 0.95, chartH),
        Paint()..color = f.rasterMs > budget.ms ? palette.jank : palette.raster,
      );
      if (math.max(f.uiMs, f.rasterMs) > top) {
        // Off the chart: a marker at the top.
        canvas.drawRect(
          Rect.fromLTWH(x, 0, math.max(slot * 0.95, 1), 3),
          Paint()..color = palette.jank,
        );
      }
      final color = screenColors[f.route] ?? palette.screens.first;
      canvas.drawRect(
        Rect.fromLTWH(x, chartH + 4, math.max(slot, 1), _strip),
        Paint()..color = color,
      );
    }

    // Time axis: seconds since the first kept frame.
    if (frames.isNotEmpty) {
      final labels = math.max(2, (plotW / 110).floor());
      final at = [
        for (var k = 0; k < labels; k++)
          (k * (frames.length - 1) / math.max(labels - 1, 1)).round(),
      ];
      final text = axisLabels([
        for (final i in at) (frames[i].startMicros - firstStart) / 1e6,
      ]);
      for (var k = 0; k < labels; k++) {
        final i = at[k];
        final x = gutter + i * slot;
        _text(
          canvas,
          text[k],
          Offset(k == labels - 1 && i > 0 ? x + slot : x, chartH + _strip + 6),
          right: k == labels - 1 && i > 0,
        );
      }
    }

    // Budget line, dashed, labelled at the right.
    final by = y(budget.ms);
    final dash = Paint()
      ..color = ink.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (var x = gutter; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, by), Offset(x + 4, by), dash);
    }
    _text(
      canvas,
      '${budget.ms.toStringAsFixed(2)} ms budget',
      Offset(size.width - 2, math.max(0, by - 14)),
      right: true,
    );
    canvas.drawLine(
      Offset(gutter, chartH),
      Offset(size.width, chartH),
      Paint()..color = ink.withValues(alpha: 0.3),
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => true;
}
