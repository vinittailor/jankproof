import 'dart:convert';
import 'dart:io';

import 'package:jankproof_mcp/jankproof_mcp.dart';

const _usage = '''
JankProof for AI assistants.

  jankproof_mcp                  Run the MCP server on stdin/stdout. This is
                                 what Claude Code, Cursor, Copilot and other
                                 MCP clients start.
  jankproof_mcp <tool> [options] Run one tool and print its answer.
  jankproof_mcp record           Record an interaction (press Enter to stop).
  jankproof_mcp help             This text and the workflow.

Tools: status, start_app, connect, record_start, record_stop, slow_frames,
       prove, restart_app, stop_app (dashes work too: slow-frames).

Options:
  --vm-uri <address>   Connect first (the address `flutter run` prints).
  --project <folder>   The Flutter app folder (default: current folder).
                       The recording is kept in <folder>/.jankproof/.
  --json               Print the data as JSON instead of text.
  Any other --name value is passed to the tool (for example --pairs 10,
  --side after, --device emulator-5554).

Add it to Claude Code, from the app folder:
  claude mcp add jankproof -- dart run jankproof_mcp
Cursor / VS Code (.cursor/mcp.json or .vscode/mcp.json):
  {"mcpServers": {"jankproof": {"command": "dart", "args": ["run", "jankproof_mcp"]}}}
''';

Future<void> main(List<String> argv) async {
  if (argv.isEmpty) return _serve();
  final command = argv.first.replaceAll('-', '_');
  if (command == 'help' || command == '__help' || command == '_h') {
    stdout
      ..writeln(_usage)
      ..writeln(workflow);
    return;
  }

  final options = <String, Object?>{};
  for (var i = 1; i < argv.length; i++) {
    final a = argv[i];
    if (!a.startsWith('--')) {
      stderr.writeln('Unexpected "$a". See: jankproof_mcp help');
      exit(64);
    }
    final key = a.substring(2).replaceAll('-', '_');
    if (key == 'json') {
      options[key] = true;
    } else if (i + 1 < argv.length) {
      final v = argv[++i];
      options[key] = num.tryParse(v) ?? v;
    } else {
      stderr.writeln('$a needs a value.');
      exit(64);
    }
  }
  final json = options.remove('json') == true;
  final session = AgentSession(
    projectDir: options.remove('project') as String?,
  );
  final tools = {for (final t in jankProofTools(session)) t.name: t};
  final ctx = ToolContext(onProgress: (text, _) => stderr.writeln(text));

  Future<ToolResult> run(String name, [Map<String, Object?>? args]) =>
      tools[name]!.run(args ?? options, ctx);

  void show(ToolResult r) {
    stdout.writeln(
      json && r.data != null
          ? const JsonEncoder.withIndent('  ').convert(r.data)
          : r.text,
    );
  }

  var code = 0;
  try {
    final uri = options.remove('vm_uri');
    if (uri != null && command != 'connect') {
      final r = await run('connect', {'vm_uri': '$uri'});
      if (r.isError) {
        show(r);
        exit(1);
      }
    } else if (uri != null) {
      options['vm_uri'] = uri;
    }
    if (command == 'record') {
      final start = await run('record_start', const {});
      show(start);
      if (start.isError) exit(1);
      stdout.writeln('Press Enter when you are done.');
      stdin.readLineSync();
      final stop = await run('record_stop', const {});
      show(stop);
      code = stop.isError ? 1 : 0;
    } else if (tools.containsKey(command)) {
      final r = await run(command);
      show(r);
      code = r.isError ? 1 : 0;
    } else {
      stderr.writeln('Unknown command "${argv.first}".\n\n$_usage');
      code = 64;
    }
  } finally {
    if (session.app != null) {
      // A one-shot command doesn't leave the app it started running.
      await session.stopApp();
    } else {
      await session.disconnect();
    }
  }
  exit(code);
}

Future<void> _serve() async {
  final session = AgentSession();
  final server = McpServer(jankProofTools(session), instructions: workflow);
  await server.serve(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
    stdout.writeln,
  );
  await session.stopApp();
  exit(0);
}
