import 'dart:async';
import 'dart:convert';

import 'tools.dart';
import 'version.dart';

/// A Model Context Protocol server over newline-delimited JSON-RPC 2.0
/// (the stdio transport AI assistants use to start local tools).
///
/// Only what JankProof needs: initialize, ping, tools/list, tools/call,
/// progress notifications for long calls, and cancellation.
class McpServer {
  McpServer(
    this.tools, {
    required this.instructions,
    this.name = 'jankproof',
    this.version = packageVersion,
  });

  final List<ToolDef> tools;
  final String instructions;
  final String name, version;

  static const protocolVersions = ['2025-06-18', '2025-03-26', '2024-11-05'];

  final _running = <Object, ToolContext>{};
  void Function(Map<String, Object?> message)? _send;

  /// Serves until [input] ends; writes one JSON message per line.
  Future<void> serve(Stream<String> lines, void Function(String) writeLine) {
    _send = (m) => writeLine(jsonEncode(m));
    final pending = <Future<void>>[];
    final done = Completer<void>();
    lines.listen(
      (line) {
        if (line.trim().isEmpty) return;
        pending.add(_onLine(line));
      },
      onDone: () async {
        await Future.wait(pending);
        done.complete();
      },
    );
    return done.future;
  }

  Future<void> _onLine(String line) async {
    final Object? msg;
    try {
      msg = jsonDecode(line);
    } on FormatException {
      return _send!(_error(null, -32700, 'Parse error'));
    }
    if (msg is List) {
      for (final m in msg) {
        await _onMessage(m);
      }
    } else {
      await _onMessage(msg);
    }
  }

  Future<void> _onMessage(Object? m) async {
    if (m is! Map) return _send!(_error(null, -32600, 'Invalid request'));
    final reply = await handle(m.cast<String, Object?>());
    if (reply != null) _send!(reply);
  }

  /// Answers one message; null for notifications and responses.
  Future<Map<String, Object?>?> handle(Map<String, Object?> msg) async {
    final id = msg['id'];
    final method = msg['method'];
    final params =
        (msg['params'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    if (method is! String) return null; // a response to us; we send none
    final isRequest = msg.containsKey('id');

    switch (method) {
      case 'initialize':
        final asked = params['protocolVersion'];
        return _result(id, {
          'protocolVersion': protocolVersions.contains(asked)
              ? asked
              : protocolVersions.first,
          'capabilities': {'tools': <String, Object?>{}},
          'serverInfo': {'name': name, 'version': version},
          'instructions': instructions,
        });
      case 'ping':
        return _result(id, <String, Object?>{});
      case 'tools/list':
        return _result(id, {
          'tools': [for (final t in tools) t.schema],
        });
      case 'tools/call':
        return _call(id, params);
      case 'notifications/cancelled':
        final target = params['requestId'];
        if (target != null) _running[target]?.cancel();
        return null;
      default:
        if (!isRequest) return null; // notifications/initialized and others
        return _error(id, -32601, 'Method not found: $method');
    }
  }

  Future<Map<String, Object?>> _call(
    Object? id,
    Map<String, Object?> params,
  ) async {
    final name = params['name'];
    final tool = tools.where((t) => t.name == name).firstOrNull;
    if (tool == null) return _error(id, -32602, 'Unknown tool: $name');
    final args =
        (params['arguments'] as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};
    final token = (params['_meta'] as Map?)?['progressToken'];
    var step = 0;
    final ctx = ToolContext(
      onProgress: token == null
          ? null
          : (text, fraction) => _send?.call({
              'jsonrpc': '2.0',
              'method': 'notifications/progress',
              'params': {
                'progressToken': token,
                // Must increase on every notification.
                'progress': ++step,
                'message': '$text (${(fraction * 100).round()}%)',
              },
            }),
    );
    if (id != null) _running[id] = ctx;
    try {
      final r = await tool.run(args, ctx);
      return _result(id, {
        'content': [
          {'type': 'text', 'text': r.text},
        ],
        if (r.data != null) 'structuredContent': r.data,
        'isError': r.isError,
      });
    } catch (e) {
      return _result(id, {
        'content': [
          {'type': 'text', 'text': 'JankProof failed: $e'},
        ],
        'isError': true,
      });
    } finally {
      _running.remove(id);
    }
  }

  static Map<String, Object?> _result(Object? id, Object? result) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  static Map<String, Object?> _error(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };
}
