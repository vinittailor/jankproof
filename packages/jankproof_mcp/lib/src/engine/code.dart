import 'frames.dart';

/// One function in a CPU sample's call stack.
class CodeFrame {
  /// A function; [file] and [line] when the VM knows them.
  const CodeFrame({
    required this.name,
    required this.library,
    this.file,
    this.line,
  });

  /// Qualified name, such as `HomePage.build.<closure>`.
  final String name;

  /// Library URI, such as `package:my_app/home.dart` or `dart:ui`.
  final String library;

  /// Resolved file URI (`file:///...`), when the VM knows it.
  final String? file;

  /// Line where the function starts, when the VM knows it.
  final int? line;

  /// `lib/home.dart:42`: the part of the path a developer recognises.
  String get shortLocation {
    final f = file;
    String path;
    if (f == null) {
      path = library;
    } else {
      final p = Uri.decodeFull(f.replaceFirst(RegExp('^file:/+'), ''));
      final i = p.lastIndexOf('/lib/');
      path = i >= 0 ? p.substring(i + 1) : p.split('/').last;
    }
    return line == null ? path : '$path:$line';
  }

  /// Full path and line, for copying into an editor or an AI assistant.
  String get fullLocation {
    final f = file;
    if (f == null) return shortLocation;
    final p = Uri.decodeFull(f.replaceFirst(RegExp('^file:/+'), ''));
    // Windows paths come as C:/...; Unix ones need their leading slash.
    final path = RegExp('^[A-Za-z]:/').hasMatch(p) ? p : '/$p';
    return line == null ? path : '$path:$line';
  }

  String get _key => '$name|$library|$line';
}

/// A function that ran during a frame, with how many samples it was in.
class CodeSpot {
  /// [frame] was in [samples] of [total] samples.
  const CodeSpot(this.frame, this.samples, this.total);

  /// The function.
  final CodeFrame frame;

  /// Samples it was in.
  final int samples;

  /// All samples taken during the frame.
  final int total;

  /// [samples] as a percentage of [total].
  double get sharePct => total == 0 ? 0 : samples * 100 / total;
}

/// Where a frame's UI-thread time went, from the VM's CPU samples.
class FrameCode {
  /// Where a frame's time went.
  const FrameCode({
    required this.samples,
    required this.yourCode,
    required this.hottest,
  });

  /// Samples taken during the frame (the VM takes about one per ms).
  final int samples;

  /// Your own functions on the stack, most samples first, the function
  /// nearest the work first when tied. "Inclusive": a function counts when
  /// it, or something it called, was running.
  final List<CodeSpot> yourCode;

  /// Where the time actually was (top of the stack), any code.
  final List<CodeSpot> hottest;

  /// No samples at all.
  static const empty = FrameCode(samples: 0, yourCode: [], hottest: []);
}

/// Turns call stacks (top of the stack first) into a [FrameCode]. Code is
/// "yours" when its library is in [appPackage] (`package:<appPackage>/`).
FrameCode attributeCpu(
  List<List<CodeFrame>> stacks, {
  required String? appPackage,
  int maxSpots = 5,
}) {
  final total = stacks.length;
  final prefix = appPackage == null ? null : 'package:$appPackage/';
  bool yours(CodeFrame f) => prefix != null && f.library.startsWith(prefix);

  final inclusive = <String, int>{};
  final depthSum = <String, int>{};
  final self = <String, int>{};
  final byKey = <String, CodeFrame>{};
  for (final stack in stacks) {
    if (stack.isEmpty) continue;
    final top = stack.first;
    byKey[top._key] = top;
    self[top._key] = (self[top._key] ?? 0) + 1;
    final seen = <String>{};
    for (var depth = 0; depth < stack.length; depth++) {
      final f = stack[depth];
      if (!yours(f) || !seen.add(f._key)) continue;
      byKey[f._key] = f;
      inclusive[f._key] = (inclusive[f._key] ?? 0) + 1;
      depthSum[f._key] = (depthSum[f._key] ?? 0) + depth;
    }
  }

  final mine = inclusive.keys.toList()
    ..sort((a, b) {
      final bySamples = inclusive[b]!.compareTo(inclusive[a]!);
      if (bySamples != 0) return bySamples;
      // Same samples: the one nearer the top of the stack did the work.
      return (depthSum[a]! / inclusive[a]!).compareTo(
        depthSum[b]! / inclusive[b]!,
      );
    });
  final hot = self.keys.toList()..sort((a, b) => self[b]!.compareTo(self[a]!));
  return FrameCode(
    samples: total,
    yourCode: [
      for (final k in mine.take(maxSpots))
        CodeSpot(byKey[k]!, inclusive[k]!, total),
    ],
    hottest: [
      for (final k in hot.take(3)) CodeSpot(byKey[k]!, self[k]!, total),
    ],
  );
}

/// A ready-to-paste request for an AI coding assistant about one slow
/// frame: the measured numbers, where the time went, and how to prove a fix.
String framePrompt({
  required FrameSample frame,
  required FrameBudget budget,
  FrameCode? code,
  String? device,
}) {
  final limit = budget.ms;
  String ms(double v) => '${v.toStringAsFixed(2)} ms';
  final uiOver = frame.uiMs > limit, rasterOver = frame.rasterMs > limit;
  final b = StringBuffer()
    ..writeln(
      'My Flutter app drops frames. JankProof measured this in profile mode'
      '${device == null ? '' : ' on $device'}:',
    )
    ..writeln()
    ..writeln(
      '- Frame budget: ${ms(limit)} (${budget.refreshHz.round()} Hz display).',
    )
    ..writeln('- Screen: ${frame.route ?? 'unknown'}.')
    ..writeln(
      '- UI thread (Dart code: build, layout, other work): ${ms(frame.uiMs)}'
      '${uiOver ? ', over budget by ${ms(frame.uiMs - limit)}' : ''}.',
    )
    ..writeln(
      '- Raster thread (drawing the layers): ${ms(frame.rasterMs)}'
      '${rasterOver ? ', over budget by ${ms(frame.rasterMs - limit)}' : ''}.',
    );
  final spots = code?.yourCode ?? const <CodeSpot>[];
  if (spots.isNotEmpty) {
    b
      ..writeln()
      ..writeln(
        'CPU samples taken during this frame (${code!.samples}, about one '
        'per ms) were inside these functions of my code (a function counts '
        'when it, or something it called, was running):',
      );
    for (final s in spots) {
      b.writeln(
        '- ${s.frame.name} (function starts at ${s.frame.fullLocation}): '
        '${s.samples} of ${s.total} samples (${s.sharePct.round()}%).',
      );
    }
  } else if (code != null && code.samples > 0 && code.hottest.isNotEmpty) {
    b
      ..writeln()
      ..writeln(
        'None of the CPU samples were in my own code. The time was mostly '
        'in: ${code.hottest.map((s) => '${s.frame.name} '
            '(${s.frame.shortLocation})').join(', ')}.',
      );
  }
  b
    ..writeln()
    ..writeln(
      rasterOver && !uiOver
          ? 'The raster thread is over budget, so look for costly layers on '
                'this screen: blur (ImageFilter, BackdropFilter), Opacity, '
                'clips, shadows, saveLayer and large images.'
          : 'Please read that code, explain why it is slow when this frame is '
                'drawn, and suggest a fix.',
    )
    ..writeln()
    ..writeln(
      'Keep the old code reachable so I can prove the fix: wrap the change in '
      '`if (JankProof.isAfter) { new code } else { old code }` '
      "(import 'package:jankproof/jankproof.dart'). JankProof's Prove tab "
      'then replays the same interaction before and after and tells me if '
      'it really got faster.',
    );
  return b.toString();
}
