import 'dart:async';
import 'dart:math' as math;

import 'package:jankproof_mcp/vm.dart';

import 'launcher.dart';
import 'session.dart';

/// What a tool answers: text for the assistant, plus the same facts as
/// data, and whether it failed.
class ToolResult {
  /// An answer; [data] is sent as MCP `structuredContent`.
  const ToolResult(this.text, {this.data, this.isError = false});

  /// A failed call explained by [text].
  const ToolResult.error(this.text) : data = null, isError = true;

  /// The answer in plain English for the assistant.
  final String text;

  /// The same facts as JSON-friendly data, or null.
  final Map<String, Object?>? data;

  /// True when the call failed.
  final bool isError;
}

/// A running tool call: report progress, see if the client cancelled.
class ToolContext {
  /// A context that sends progress to [onProgress], if given.
  ToolContext({this.onProgress});

  /// Receives progress text and a fraction from 0 to 1.
  final void Function(String text, double fraction)? onProgress;
  final _cancel = <void Function()>[];
  final _cancelled = Completer<void>();

  /// True once [cancel] was called.
  bool get cancelled => _cancelled.isCompleted;

  /// Completes when [cancel] is called.
  Future<void> get whenCancelled => _cancelled.future;

  /// Reports progress (nothing after a cancel).
  void progress(String text, double fraction) {
    if (!cancelled) onProgress?.call(text, fraction);
  }

  /// Runs [f] when the call is cancelled (at once if it already was).
  void onCancel(void Function() f) {
    if (cancelled) {
      f();
    } else {
      _cancel.add(f);
    }
  }

  /// Cancels the call. Calling it again does nothing.
  void cancel() {
    if (cancelled) return;
    _cancelled.complete();
    for (final f in _cancel) {
      f();
    }
  }
}

/// One tool: its MCP name, description, argument schema and what it does.
class ToolDef {
  /// A tool.
  const ToolDef({
    required this.name,
    required this.description,
    required this.properties,
    required this.run,
  });

  /// The MCP tool name, such as `slow_frames`.
  final String name;

  /// What the tool does, for the assistant.
  final String description;

  /// JSON Schema properties of the arguments (all optional).
  final Map<String, Object?> properties;

  /// Runs the tool. Should answer with a [ToolResult], not throw.
  final Future<ToolResult> Function(Map<String, Object?> args, ToolContext ctx)
  run;

  /// The tool as `tools/list` describes it.
  Map<String, Object?> get schema => {
    'name': name,
    'description': description,
    'inputSchema': {'type': 'object', 'properties': properties},
  };
}

/// Fails a tool with a message for the assistant.
class _Stop implements Exception {
  _Stop(this.message);
  final String message;
}

/// How an assistant should use these tools. Sent as the MCP server's
/// instructions and printed by `jankproof_mcp help`.
const workflow = '''
JankProof measures Flutter frame times in profile mode, shows which of the
app's functions ran during slow frames, and proves a fix by replaying one
recorded interaction alternately "before" and "after" in the same build.

The app must use package:jankproof: `JankProof.wrap(MyApp())` in main(),
`JankProof.observer()` in navigatorObservers. Timings are only real in
profile mode.

Workflow:
1. start_app (runs `flutter run --profile` in the project and connects), or
   connect with the VM service address the user's `flutter run` printed.
2. If status says there is no recording: call record_start, ask the user to
   do the slow interaction on the device (scroll, open the screen), wait for
   them to say they're done, then call record_stop. It is saved in
   .jankproof/recording.json and reused later.
3. slow_frames: replays the recording once and lists the slowest frames
   with the app's functions that were running (file:line is where each
   function starts). Raster-thread slowness has no Dart line: it comes from
   costly layers (blur, opacity, clips, shadows, large images).
4. Make the fix behind the switch, keeping the old code:
     if (JankProof.isAfter) { new code } else { old code }
   (import 'package:jankproof/jankproof.dart').
5. restart_app: profile builds can't hot reload.
6. prove: replays before/after in pairs (takes a few minutes) and gives a
   verdict per screen. Report the verdict to the user as measured.
7. If the fix is proven, remove the isAfter switch and keep the new code.
   If not, say so; don't claim an improvement the numbers don't show.
''';

String? _string(Map<String, Object?> args, String key) {
  final v = args[key];
  if (v == null || v is String) return v as String?;
  throw _Stop('"$key" must be a string, not $v.');
}

num? _number(Map<String, Object?> args, String key) {
  final v = args[key];
  if (v == null || v is num) return v as num?;
  throw _Stop('"$key" must be a number, not "$v".');
}

/// The tools an assistant can call.
///
/// Tools that change the session (start_app, restart_app, stop_app,
/// connect, record_start, record_stop, slow_frames, prove) run one at a
/// time, in the order they were called, so two start_app calls can't both
/// start an app. status always answers at once.
List<ToolDef> jankProofTools(AgentSession s) {
  var queue = Future<void>.value();
  Future<ToolResult> Function(Map<String, Object?>, ToolContext) oneAtATime(
    Future<ToolResult> Function(Map<String, Object?>, ToolContext) run,
  ) => (args, ctx) {
    final result = queue.then<ToolResult>(
      (_) => ctx.cancelled
          ? Future.value(const ToolResult('Cancelled before it started.'))
          : run(args, ctx),
    );
    queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  };

  Future<ToolResult> guarded(Future<ToolResult> Function() body) async {
    try {
      return await body();
    } on _Stop catch (e) {
      return ToolResult.error(e.message);
    } on LinkFailure catch (e) {
      return ToolResult.error(e.message);
    } on LaunchFailure catch (e) {
      return ToolResult.error(e.message);
    } catch (e) {
      return ToolResult.error('Something went wrong talking to the app: $e');
    }
  }

  (AppLink, AppInfo) need({bool deep = false, bool profile = false}) {
    final link = s.link, info = s.info;
    if (link == null || info == null) {
      throw _Stop(
        'Not connected to an app. Call start_app (runs flutter run '
        '--profile), or connect with the VM service address that '
        '`flutter run` prints ("A Dart VM Service ... is available at ...").',
      );
    }
    if (deep && !info.deepMode) throw _Stop(_needsApi);
    if (profile && info.buildMode == BuildMode.debug) {
      throw _Stop(
        'The app runs in debug mode, where timings are not real. Restart it '
        'with `flutter run --profile` (start_app does this).',
      );
    }
    return (link, info);
  }

  String statusText() {
    final info = s.info;
    if (info == null) {
      return 'Not connected. Call start_app, or connect with a VM service '
          'address.';
    }
    final rec = s.loadRecording();
    final b = StringBuffer()
      ..writeln(
        'Connected to ${s.vmUri}${s.app != null ? ' (started by JankProof)' : ''}.',
      )
      ..writeln(
        'Build: ${info.buildMode.name}. Display: ${info.refreshHz.round()} Hz, '
        'so each frame has ${info.budget.ms.toStringAsFixed(2)} ms.',
      );
    if (info.isEmulator ?? false) {
      b.writeln('This is an emulator: timings are not like a real phone.');
    }
    if (!info.deepMode) {
      b.writeln(_needsApi);
    } else if (info.buildMode == BuildMode.debug) {
      b.writeln('Debug mode: restart in profile mode for real timings.');
    }
    b.writeln(
      rec == null
          ? 'No recording yet: call record_start, have the user do the '
                'interaction, then record_stop.'
          : 'Recording: ${rec.inputCount} inputs, '
                '${(rec.duration.inMilliseconds / 1000).toStringAsFixed(1)} s'
                '${rec.screensOpened.isEmpty ? '' : ', opens ${rec.screensOpened.join(', ')}'} '
                '(${s.recordingFile.path}). Next: slow_frames or prove.',
    );
    return b.toString().trimRight();
  }

  Map<String, Object?> infoData() {
    final info = s.info;
    return {
      'connected': info != null,
      if (info != null) ...{
        'vmUri': s.vmUri,
        'buildMode': info.buildMode.name,
        'refreshHz': info.refreshHz,
        'budgetMs': info.budget.ms,
        'deepMode': info.deepMode,
        'isEmulator': info.isEmulator,
      },
      'hasRecording': s.recordingFile.existsSync(),
    };
  }

  return [
    ToolDef(
      name: 'start_app',
      description:
          'Build and run the Flutter app in profile mode (flutter run '
          '--profile) and connect to it. Takes a minute or more on a phone. '
          'Stops an app this server started before.',
      properties: {
        'device': {
          'type': 'string',
          'description':
              'Device id for -d (see `flutter devices`). '
              'Optional when one device is connected.',
        },
        'project_dir': {
          'type': 'string',
          'description': 'The Flutter app folder. Default: the current one.',
        },
      },
      run: oneAtATime(
        (args, ctx) => guarded(() async {
          final device = _string(args, 'device');
          final dir = _string(args, 'project_dir');
          // Check before stopping anything.
          if (device != null) checkDeviceId(device);
          if (dir != null) resolveProjectDir(dir);
          ctx.progress('Building and starting the app in profile mode', 0);
          if (s.app != null) await s.stopApp();
          await s.startApp(
            device: device,
            projectDir: dir,
            cancelled: ctx.whenCancelled,
          );
          return ToolResult(statusText(), data: infoData());
        }),
      ),
    ),
    ToolDef(
      name: 'restart_app',
      description:
          'Stop the app and build and run it again in profile mode, to pick '
          'up code changes (profile builds cannot hot reload).',
      properties: const {},
      run: oneAtATime(
        (args, ctx) => guarded(() async {
          ctx.progress('Rebuilding and restarting the app', 0);
          await s.stopApp();
          await s.startApp(cancelled: ctx.whenCancelled);
          return ToolResult(statusText(), data: infoData());
        }),
      ),
    ),
    ToolDef(
      name: 'stop_app',
      description: 'Stop the app this server started and disconnect.',
      properties: const {},
      run: oneAtATime(
        (args, ctx) => guarded(() async {
          final had = s.app != null;
          await s.stopApp();
          return ToolResult(had ? 'Stopped the app.' : 'Disconnected.');
        }),
      ),
    ),
    ToolDef(
      name: 'connect',
      description:
          'Connect to an app that is already running in profile mode, using '
          'the VM service address `flutter run` printed (http://, ws:// or a '
          'DevTools link all work).',
      properties: {
        'vm_uri': {
          'type': 'string',
          'description': 'For example http://127.0.0.1:52201/AbCd=/',
        },
      },
      run: oneAtATime(
        (args, ctx) => guarded(() async {
          final uri = _string(args, 'vm_uri');
          if (uri == null || uri.trim().isEmpty) throw _Stop('Give vm_uri.');
          final String ws;
          try {
            ws = normalizeVmUri(uri);
          } on FormatException catch (e) {
            throw _Stop(
              '"$uri" is not a VM service address (${e.message}). Use the '
              'address `flutter run` prints, for example '
              'http://127.0.0.1:52201/AbCd=/',
            );
          }
          await s.connect(ws);
          final host = Uri.parse(ws).host;
          final remote = !isLoopbackHost(host);
          final warning = remote
              ? 'Warning: $host is not this computer. A VM service address '
                    'gives full control of the app, so only connect over a '
                    'network you trust.'
              : null;
          return ToolResult(
            [statusText(), ?warning].join('\n'),
            data: {...infoData(), 'warning': ?warning},
          );
        }),
      ),
    ),
    ToolDef(
      name: 'status',
      description:
          'Connection, build mode, refresh rate and frame budget, whether a '
          'recording exists, and what to do next.',
      properties: const {},
      run: (args, ctx) async => ToolResult(statusText(), data: infoData()),
    ),
    ToolDef(
      name: 'record_start',
      description:
          'Start recording the user\'s touches. Then ask the user to do the '
          'slow interaction on the device and to tell you when done; then '
          'call record_stop.',
      properties: const {},
      run: oneAtATime(
        (args, ctx) => guarded(() async {
          final (link, _) = need(deep: true);
          await link.recordStart();
          return const ToolResult(
            'Recording. The app restarted on its first screen. Ask the user to '
            'do the interaction now (for example: scroll the list, open the '
            'slow screen, go back), and to tell you when they are done. Then '
            'call record_stop.',
          );
        }),
      ),
    ),
    ToolDef(
      name: 'record_stop',
      description: 'Stop recording and save it for slow_frames and prove.',
      properties: const {},
      run: oneAtATime(
        (args, ctx) => guarded(() async {
          final (link, _) = need(deep: true);
          final rec = await link.recordStop();
          if (rec.inputCount == 0) {
            throw _Stop(
              'The recording has no touches. Call record_start again and ask '
              'the user to interact with the app on the device.',
            );
          }
          s.saveRecording(rec);
          return ToolResult(
            'Saved ${rec.inputCount} inputs over '
            '${(rec.duration.inMilliseconds / 1000).toStringAsFixed(1)} s'
            '${rec.screensOpened.isEmpty ? '' : ', opening ${rec.screensOpened.join(', ')}'}, '
            'to ${s.recordingFile.path}. Next: slow_frames.',
          );
        }),
      ),
    ),
    ToolDef(
      name: 'slow_frames',
      description:
          'Find the slowest frames and which of the app\'s functions ran '
          'during them (file and line). Replays the saved recording once; '
          'without one, watches live frames for a few seconds while the user '
          'uses the app.',
      properties: {
        'side': {
          'type': 'string',
          'enum': ['before', 'after'],
          'description':
              'Which code to replay: "before" (JankProof.isAfter false, the '
              'default) or "after".',
        },
        'seconds': {
          'type': 'number',
          'description':
              'Without a recording: how long to watch live frames (default 8).',
        },
        'top': {
          'type': 'integer',
          'description': 'How many slow frames to explain (default 5).',
        },
      },
      run: oneAtATime(
        (args, ctx) => guarded(() async {
          final (link, info) = need(profile: true);
          final side = _string(args, 'side') ?? 'before';
          if (side != 'before' && side != 'after') {
            throw _Stop('"side" must be "before" or "after".');
          }
          final seconds = (_number(args, 'seconds') ?? 8).toDouble();
          if (!(seconds > 0 && seconds <= 600)) {
            throw _Stop('"seconds" must be more than 0 and at most 600.');
          }
          final top = (_number(args, 'top') ?? 5).toInt().clamp(1, 50);
          final rec = info.deepMode ? s.loadRecording() : null;
          final List<FrameSample> frames;
          final String source;
          if (rec != null) {
            ctx.progress('Replaying the recording ("$side")', 0);
            frames = (await link.replay(rec, side: side)).frames;
            source = 'one replay of the saved recording ("$side" side)';
          } else {
            ctx.progress('Watching live frames for ${seconds.round()} s', 0);
            final got = <FrameSample>[];
            final sub = link.frames.listen(got.addAll);
            await Future.any([
              Future<void>.delayed(
                Duration(milliseconds: (seconds * 1000).round()),
              ),
              ctx.whenCancelled,
            ]);
            await sub.cancel();
            frames = got;
            source =
                '${seconds.round()} s of live frames (no recording; the user had '
                'to interact meanwhile)';
          }
          if (ctx.cancelled) {
            return const ToolResult('slow_frames was cancelled.');
          }
          return _slowFramesReport(link, info, frames, source, top: top);
        }),
      ),
    ),
    ToolDef(
      name: 'prove',
      description:
          'Prove whether the code behind JankProof.isAfter is faster: '
          'replays the saved recording alternately "before" and "after" in '
          'pairs and compares per screen. Takes a few minutes; keep the app '
          'on screen.',
      properties: {
        'pairs': {
          'type': 'integer',
          'description':
              'Before/after pairs (default 10, at least 6, at most 100).',
        },
      },
      run: oneAtATime(
        (args, ctx) => guarded(() async {
          final pairs = (_number(args, 'pairs') ?? 10).toInt().clamp(6, 100);
          final (link, info) = need(deep: true, profile: true);
          final rec = s.loadRecording();
          if (rec == null) {
            throw _Stop(
              'No recording yet. Call record_start, have the user do the '
              'interaction, then record_stop.',
            );
          }
          final session = ProveSession(
            link,
            pairs: pairs,
            budget: () => info.budget,
          );
          ctx.onCancel(session.cancel);
          final outcome = await session.run(
            rec,
            onProgress: (text, fraction, _) => ctx.progress(text, fraction),
          );
          if (outcome == null) return const ToolResult('Prove was cancelled.');
          return proveReport(outcome, info);
        }),
      ),
    ),
  ];
}

const _needsApi =
    'The app does not use the JankProof API yet, so it can only show frame '
    'times. For screen names, recording and prove: add package:jankproof, '
    'call `JankProof.wrap(MyApp())` in main() before runApp, add '
    '`JankProof.observer()` to navigatorObservers, then restart the app.';

String _ms(double v) => '${v.toStringAsFixed(1)} ms';

Future<ToolResult> _slowFramesReport(
  AppLink link,
  AppInfo info,
  List<FrameSample> frames,
  String source, {
  required int top,
}) async {
  final budget = info.budget;
  if (frames.isEmpty) {
    return ToolResult(
      'No frames were drawn during $source. Flutter only draws when '
      'something changes: the user has to scroll or tap, and the app has to '
      'be on screen.',
      data: const {'frames': 0},
    );
  }
  final b = StringBuffer()
    ..writeln(
      'Measured ${frames.length} frames from $source. Budget '
      '${budget.ms.toStringAsFixed(2)} ms per frame '
      '(${budget.refreshHz.round()} Hz), ${info.buildMode.name} build.',
    )
    ..writeln()
    ..writeln('Screens:');

  final named = frames.any((f) => f.route != null);
  final byScreen = <String, List<FrameSample>>{};
  for (final f in frames) {
    if (named && f.route == null) continue;
    (byScreen[f.route ?? 'all frames'] ??= []).add(f);
  }
  final screens = <Map<String, Object?>>[];
  for (final e in byScreen.entries) {
    final m = RunMetrics.fromFrames(e.value, budget);
    final worst = e.value
        .map((f) => math.max(f.uiMs, f.rasterMs))
        .reduce(math.max);
    b.writeln(
      '- ${e.key}: ${m.frameCount} frames, ${m.jankyFrames} over budget '
      '(${m.jankPct.round()}%), p90 UI ${_ms(m.p90Ui)}, p90 raster '
      '${_ms(m.p90Raster)}, slowest ${_ms(worst)}.',
    );
    screens.add({
      'screen': e.key,
      'frames': m.frameCount,
      'overBudget': m.jankyFrames,
      'p90UiMs': m.p90Ui,
      'p90RasterMs': m.p90Raster,
      'slowestMs': worst,
    });
  }

  final findings = analyzeFrames(frames, budget: budget, mode: info.buildMode);
  if (findings.isNotEmpty) {
    b
      ..writeln()
      ..writeln('Findings:');
    for (final f in findings) {
      b.writeln('- ${f.where}: ${f.what}. ${f.why} Try: ${f.tryNext}');
    }
  }

  final slow = [...frames.where((f) => !named || f.route != null)]
    ..sort(
      (a, c) =>
          math.max(c.uiMs, c.rasterMs).compareTo(math.max(a.uiMs, a.rasterMs)),
    );
  final picked = slow.take(top).toList();
  final first = frames.first.startMicros;
  final explained = <Map<String, Object?>>[];
  b
    ..writeln()
    ..writeln('Slowest frames:');
  for (var i = 0; i < picked.length; i++) {
    final f = picked[i];
    final uiOver = f.uiMs > budget.ms, rasterOver = f.rasterMs > budget.ms;
    final at = ((f.startMicros - first) / 1e6).toStringAsFixed(2);
    b.writeln(
      '${i + 1}. At $at s on ${f.route ?? 'the app'}: UI ${_ms(f.uiMs)}, '
      'raster ${_ms(f.rasterMs)}'
      '${uiOver || rasterOver ? ', over budget on the ${uiOver && rasterOver
                ? 'UI and raster threads'
                : uiOver
                ? 'UI thread'
                : 'raster thread'}' : ', within budget'}.',
    );
    FrameCode? code;
    if (f.uiMs >= 2 && (uiOver || !rasterOver)) {
      code = await link.frameCode(f);
      if (code.yourCode.isNotEmpty) {
        b.writeln(
          '   Your functions running during it (${code.samples} CPU samples, '
          'about one per ms; the line is where the function starts):',
        );
        for (final spot in code.yourCode.take(3)) {
          b.writeln(
            '   - ${spot.frame.name} at ${spot.frame.fullLocation}: '
            '${spot.samples} of ${spot.total} samples '
            '(${spot.sharePct.round()}%)',
          );
        }
      } else if (code.samples > 0) {
        b.writeln(
          '   None of its ${code.samples} CPU samples were in the app\'s own '
          'code; most were in ${code.hottest.map((h) => '${h.frame.name} '
              '(${h.frame.shortLocation})').join(', ')}.',
        );
      } else {
        b.writeln('   No CPU samples are available for this frame.');
      }
    }
    if (rasterOver) {
      b.writeln(
        '   Raster time is the engine drawing layers, not Dart code: look on '
        'this screen for blur (ImageFilter, BackdropFilter), Opacity, clips, '
        'shadows, saveLayer and large images.',
      );
    }
    explained.add({
      'atSeconds': (f.startMicros - first) / 1e6,
      'screen': f.route,
      'uiMs': f.uiMs,
      'rasterMs': f.rasterMs,
      'overBudget': uiOver || rasterOver,
      'yourCode': [
        for (final spot in code?.yourCode ?? const <CodeSpot>[])
          {
            'function': spot.frame.name,
            'location': spot.frame.fullLocation,
            'samples': spot.samples,
            'ofSamples': spot.total,
          },
      ],
    });
  }
  b
    ..writeln()
    ..writeln(
      'Next: change the slow code behind `if (JankProof.isAfter) { new } '
      'else { old }`, call restart_app, then prove.',
    );
  return ToolResult(
    b.toString().trimRight(),
    data: {
      'frames': frames.length,
      'budgetMs': budget.ms,
      'screens': screens,
      'findings': [
        for (final f in findings) {'rule': f.rule, 'what': f.what},
      ],
      'slowFrames': explained,
    },
  );
}

/// The prove tool's answer for [outcome]. Public for tests only.
ToolResult proveReport(ProveOutcome outcome, AppInfo info) {
  final results = outcome.results;
  final b = StringBuffer()
    ..writeln(
      'Prove ran ${outcome.pairsRun} before/after pairs '
      '(budget ${info.budget.ms.toStringAsFixed(2)} ms per frame).',
    )
    ..writeln();
  final data = <String, Object?>{};
  final keys = [
    ...results.keys.where((k) => k.isNotEmpty),
    if (results.containsKey('')) '',
  ];
  for (final k in keys) {
    final r = results[k]!;
    final c = r.comparisons[r.headline];
    b.writeln(
      '${k.isEmpty ? 'Whole scenario' : 'Screen $k'}: ${r.status.name}. '
      '${r.verdict} ${r.evidence}',
    );
    for (final n in r.notes) {
      b.writeln('  Note: $n');
    }
    data[k.isEmpty ? '(whole scenario)' : k] = {
      'status': r.status.name,
      'metric': r.headline.label,
      'beforeMs': c?.beforeMedian,
      'afterMs': c?.afterMedian,
      'changePct': c?.medianChangePct,
      'pairsFaster': c?.faster,
      'pairsSlower': c?.slower,
      'pairs': c?.pairs,
      'verdict': r.verdict,
    };
  }
  for (final w in outcome.warnings) {
    b.writeln('Warning: $w');
  }
  // Judge by screen; with no screen results (the app doesn't name its
  // screens, or each screen drew too few frames) judge the whole scenario.
  final statuses = [
    for (final e in results.entries)
      if (e.key.isNotEmpty) e.value.status,
  ];
  if (statuses.isEmpty && results.containsKey('')) {
    statuses.add(results['']!.status);
  }
  b.writeln();
  if (statuses.contains(ProveStatus.cannotCompare)) {
    b.writeln(
      'Some replays did not match the recording, so not everything could '
      'be compared (see the notes). Fix that and prove again.',
    );
  } else if (statuses.contains(ProveStatus.regressed)) {
    b.writeln(
      'The "after" code is slower (on at least one screen). Revert or try '
      'another approach; do not report this as an improvement.',
    );
  } else if (statuses.contains(ProveStatus.improved)) {
    b.writeln(
      'The fix is measurably faster. Remove the JankProof.isAfter switch and '
      'keep the new code.',
    );
  } else {
    b.writeln(
      'No measurable change. Tell the user the numbers did not move; '
      'check the change runs on the screens in the recording.',
    );
  }
  return ToolResult(
    b.toString().trimRight(),
    data: {'screens': data, 'warnings': outcome.warnings},
  );
}
