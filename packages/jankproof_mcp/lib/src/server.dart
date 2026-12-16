import 'dart:async';
import 'dart:convert';

import 'tools.dart';
import 'version.dart';

/// A Model Context Protocol server over newline-delimited JSON-RPC 2.0
/// (the stdio transport AI assistants use to start local tools).
///
/// Only what JankProof needs: initialize, ping, tools/list, tools/call,
/// progress notifications for long calls, and cancellation.
///
/// Malformed messages get a JSON-RPC error and never stop the server.
/// Batches (a JSON array of messages) are answered with one array when the
/// client negotiated protocol 2024-11-05 or 2025-03-26, and refused with
/// -32600 otherwise: protocol 2025-06-18 removed them.
class McpServer {
  /// A server offering [tools], sending [instructions] on initialize.
  McpServer(
    this.tools, {
    required this.instructions,
    this.name = 'jankproof',
    this.version = packageVersion,
  });

  /// The tools offered.
  final List<ToolDef> tools;

  /// How to use the tools, sent to the client on initialize.
  final String instructions;

  /// The server name reported to clients.
  final String name;

  /// The server version reported to clients.
  final String version;

  /// Protocol versions spoken, newest first.
  static const protocolVersions = ['2025-06-18', '2025-03-26', '2024-11-05'];

  /// The first protocol version without JSON-RPC batches.
  static const _noBatchesFrom = '2025-06-18';

  final _running = <Object, ToolContext>{};
  final _cancelledByClient = <Object>{};
  final _pending = <Future<void>>{};
  String? _protocol;
  void Function(Object message)? _send;

  /// Serves until [lines] ends; writes one JSON message per line. When
  /// the input ends, calls still running are cancelled (see [close]).
  Future<void> serve(Stream<String> lines, void Function(String) writeLine) {
    _send = (m) => writeLine(jsonEncode(m));
    final done = Completer<void>();
    lines.listen(
      (line) {
        if (line.trim().isEmpty) return;
        final f = _onLine(line);
        _pending.add(f);
        f.whenComplete(() => _pending.remove(f));
      },
      onDone: () async {
        await close();
        if (!done.isCompleted) done.complete();
      },
    );
    return done.future;
  }

  /// Cancels every call still running and waits (up to [timeout]) for
  /// them to finish. Their answers are still written.
  Future<void> close({Duration timeout = const Duration(seconds: 30)}) async {
    for (final ctx in [..._running.values]) {
      ctx.cancel();
    }
    try {
      await Future.wait([..._pending]).timeout(timeout);
    } on TimeoutException {
      // Give up waiting; the caller cleans up.
    }
  }

  Future<void> _onLine(String line) async {
    final Object? msg;
    try {
      msg = jsonDecode(line);
    } on FormatException {
      return _send!(_error(null, -32700, 'Parse error'));
    }
    if (msg is List) {
      final p = _protocol;
      if (msg.isEmpty) {
        return _send!(_error(null, -32600, 'Invalid request: empty batch'));
      }
      if (p == null || p.compareTo(_noBatchesFrom) >= 0) {
        return _send!(
          _error(
            null,
            -32600,
            'Invalid request: batches are not supported '
            '(protocol ${p ?? 'not initialized'})',
          ),
        );
      }
      final replies = await Future.wait(msg.map(_reply));
      final answered = replies.nonNulls.toList();
      if (answered.isNotEmpty) _send!(answered);
      return;
    }
    final reply = await _reply(msg);
    if (reply != null) _send!(reply);
  }

  Future<Map<String, Object?>?> _reply(Object? m) async {
    if (m is! Map) return _error(null, -32600, 'Invalid request');
    try {
      return await handle(m.cast<String, Object?>());
    } catch (e) {
      final id = m['id'];
      return _error(
        id is String || id is num ? id : null,
        -32603,
        'Internal error: $e',
      );
    }
  }

  /// Answers one message; null for notifications, responses, and requests
  /// the client cancelled.
  Future<Map<String, Object?>?> handle(Map<String, Object?> msg) async {
    final hasId = msg.containsKey('id');
    final id = msg['id'];
    final validId = id == null || id is String || id is num;
    final replyId = validId ? id : null;
    final method = msg['method'];

    if (method == null &&
        (msg.containsKey('result') || msg.containsKey('error'))) {
      return null; // a response to us; we send no requests
    }
    if (msg['jsonrpc'] != '2.0') {
      return _error(
        replyId,
        -32600,
        'Invalid request: "jsonrpc" must be "2.0"',
      );
    }
    if (!validId) {
      return _error(
        null,
        -32600,
        'Invalid request: "id" must be a string or a number',
      );
    }
    if (method is! String) {
      return _error(
        replyId,
        -32600,
        'Invalid request: "method" must be a string',
      );
    }
    final rawParams = msg['params'];
    if (rawParams != null && rawParams is! Map) {
      return hasId
          ? _error(id, -32602, 'Invalid params: "params" must be an object')
          : null;
    }
    final params =
        (rawParams as Map?)?.cast<String, Object?>() ??
        const <String, Object?>{};

    if (!hasId) {
      // Notifications: never answered.
      if (method == 'notifications/cancelled') {
        final target = params['requestId'];
        final ctx = target == null ? null : _running[target];
        if (ctx != null) {
          _cancelledByClient.add(target!);
          ctx.cancel();
        }
      }
      return null;
    }

    switch (method) {
      case 'initialize':
        final asked = params['protocolVersion'];
        final chosen = protocolVersions.contains(asked)
            ? asked! as String
            : protocolVersions.first;
        _protocol = chosen;
        return _result(id, {
          'protocolVersion': chosen,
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
      default:
        return _error(id, -32601, 'Method not found: $method');
    }
  }

  Future<Map<String, Object?>?> _call(
    Object? id,
    Map<String, Object?> params,
  ) async {
    final name = params['name'];
    if (name is! String) {
      return _error(id, -32602, 'Invalid params: "name" must be a string');
    }
    final tool = tools.where((t) => t.name == name).firstOrNull;
    if (tool == null) return _error(id, -32602, 'Unknown tool: $name');
    final rawArgs = params['arguments'];
    if (rawArgs != null && rawArgs is! Map) {
      return _error(
        id,
        -32602,
        'Invalid params: "arguments" must be an object',
      );
    }
    final args =
        (rawArgs as Map?)?.cast<String, Object?>() ?? const <String, Object?>{};
    final meta = params['_meta'];
    final rawToken = meta is Map ? meta['progressToken'] : null;
    final token = rawToken is String || rawToken is num ? rawToken : null;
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
    Map<String, Object?> reply;
    try {
      final r = await tool.run(args, ctx);
      reply = _result(id, {
        'content': [
          {'type': 'text', 'text': r.text},
        ],
        if (r.data != null) 'structuredContent': r.data,
        'isError': r.isError,
      });
    } catch (e) {
      reply = _result(id, {
        'content': [
          {'type': 'text', 'text': 'JankProof failed: $e'},
        ],
        'isError': true,
      });
    } finally {
      _running.remove(id);
    }
    // The client said it no longer wants an answer.
    if (id != null && _cancelledByClient.remove(id)) return null;
    return reply;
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
