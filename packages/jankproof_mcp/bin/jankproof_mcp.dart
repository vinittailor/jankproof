import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:jankproof_mcp/src/cli.dart';
import 'package:jankproof_mcp/src/launcher.dart';
import 'package:jankproof_mcp/src/server.dart';
import 'package:jankproof_mcp/src/session.dart';
import 'package:jankproof_mcp/src/tools.dart';

const _usage = '''
JankProof for AI assistants.

  jankproof_mcp [--project <folder>]
                                 Run the MCP server on stdin/stdout. This is
                                 what Claude Code, Cursor, Copilot and other
                                 MCP clients start.
  jankproof_mcp <tool> [options] Run one tool and print its answer.
  jankproof_mcp record           Record an interaction (press Enter to stop).
  jankproof_mcp help             This text and the workflow.

Tools: status, start_app, connect, record_start, record_stop, slow_frames,
       prove, restart_app, stop_app (dashes work too: slow-frames).

Options:
  --project <folder>   The Flutter app folder. The recording is kept in
                       <folder>/.jankproof/. Without it: the folder in the
                       JANKPROOF_PROJECT environment variable, else the
                       current folder. The only option the server takes.
  --vm-uri <address>   Connect first (the address `flutter run` prints).
  --json               Print the data as JSON instead of text.
  Any other --name value is passed to the tool (for example --pairs 10,
  --side after, --device emulator-5554). --seconds, --top and --pairs are
  numbers; every other value is kept as text.

A one-shot command stops any app it started when it ends. To use several
commands on one app, start it yourself with `flutter run --profile` and
pass the address it prints with --vm-uri.

Add it to Claude Code, from the app folder:
  claude mcp add jankproof -- dart run jankproof_mcp
Cursor / VS Code (.cursor/mcp.json or .vscode/mcp.json):
  {"mcpServers": {"jankproof": {"command": "dart", "args": ["run", "jankproof_mcp"]}}}
''';

Future<void> main(List<String> argv) async {
  final CliArgs args;
  try {
    args = parseCli(argv, environment: Platform.environment);
  } on UsageError catch (e) {
    stderr.writeln('$e\n\n$_usage');
    exit(64);
  }
  final String? project;
  try {
    project = args.project == null ? null : resolveProjectDir(args.project!);
  } on LaunchFailure catch (e) {
    stderr.writeln(e.message);
    exit(64);
  }
  if (args.serve) return _serve(project);
  if (args.command == 'help') {
    stdout
      ..writeln(_usage)
      ..writeln(workflow);
    return;
  }
  exit(await _runOnce(args, project));
}

/// Runs one command and returns the exit code. Always cleans up first.
Future<int> _runOnce(CliArgs args, String? project) async {
  final command = args.command!;
  final options = args.options;
  final session = AgentSession(projectDir: project);
  final tools = {for (final t in jankProofTools(session)) t.name: t};
  if (command != 'record' && !tools.containsKey(command)) {
    stderr.writeln('Unknown command "$command".\n\n$_usage');
    return 64;
  }
  final ctx = ToolContext(onProgress: (text, _) => stderr.writeln(text));

  Future<ToolResult> run(String name, [Map<String, Object?>? a]) =>
      tools[name]!.run(a ?? options, ctx);

  void show(ToolResult r) {
    stdout.writeln(
      args.json && r.data != null
          ? const JsonEncoder.withIndent('  ').convert(r.data)
          : r.text,
    );
  }

  try {
    final uri = args.vmUri;
    if (uri != null && command != 'connect') {
      final r = await run('connect', {'vm_uri': uri});
      if (r.isError) {
        show(r);
        return 1;
      }
    } else if (uri != null) {
      options['vm_uri'] = uri;
    }
    if (command == 'record') {
      final start = await run('record_start', const {});
      show(start);
      if (start.isError) return 1;
      stdout.writeln('Press Enter when you are done.');
      stdin.readLineSync();
      final stop = await run('record_stop', const {});
      show(stop);
      return stop.isError ? 1 : 0;
    }
    final r = await run(command);
    show(r);
    return r.isError ? 1 : 0;
  } finally {
    if (session.app != null) {
      // A one-shot command doesn't leave the app it started running.
      await session.stopApp();
    } else {
      await session.disconnect();
    }
  }
}

Future<void> _serve(String? project) async {
  final session = AgentSession(projectDir: project);
  final server = McpServer(jankProofTools(session), instructions: workflow);
  var stopping = false;
  Future<void> shutdown(int code) async {
    if (stopping) return;
    stopping = true;
    // Cancel calls still running (a start_app kills its build), then stop
    // the app this server started.
    await server.close();
    await session.stopApp();
    exit(code);
  }

  final signals = [
    ProcessSignal.sigint.watch().listen((_) => shutdown(130)),
    // Windows can't watch SIGTERM.
    if (!Platform.isWindows)
      ProcessSignal.sigterm.watch().listen((_) => shutdown(143)),
  ];
  await server.serve(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
    stdout.writeln,
  );
  for (final s in signals) {
    unawaited(s.cancel());
  }
  await shutdown(0);
}
