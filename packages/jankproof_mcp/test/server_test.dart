import 'dart:async';
import 'dart:convert';

import 'package:jankproof_mcp/jankproof_mcp.dart';
import 'package:test/test.dart';

/// A tool that answers when cancelled (or after [wait]).
ToolDef _waitTool(List<ToolContext> seen, {Duration? wait}) => ToolDef(
  name: 'wait',
  description: 'Waits.',
  properties: const {},
  run: (args, ctx) async {
    seen.add(ctx);
    await Future.any([
      ctx.whenCancelled,
      if (wait != null) Future<void>.delayed(wait),
    ]);
    return ToolResult(ctx.cancelled ? 'stopped' : 'done');
  },
);

ToolDef _echo = ToolDef(
  name: 'echo',
  description: 'Echoes.',
  properties: const {},
  run: (args, ctx) async => ToolResult('${args['x']}'),
);

void main() {
  late List<ToolContext> seen;
  late McpServer server;

  setUp(() {
    seen = [];
    server = McpServer([_waitTool(seen), _echo], instructions: 'test');
  });

  /// Feeds [lines] (maps are JSON-encoded) and returns the decoded replies.
  Future<List<Object?>> exchange(List<Object> lines) async {
    final out = <String>[];
    await server.serve(
      Stream.fromIterable([
        for (final l in lines) l is String ? l : jsonEncode(l),
      ]),
      out.add,
    );
    return [for (final o in out) jsonDecode(o)];
  }

  int errorCode(Object? reply) => ((reply! as Map)['error'] as Map)['code'];

  group('malformed input gets an error and the server keeps going', () {
    test('params that are not an object', () async {
      final r = await exchange([
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': [1],
        },
        {'jsonrpc': '2.0', 'id': 2, 'method': 'ping'},
      ]);
      expect(errorCode(r[0]), -32602);
      expect(r[1], {'jsonrpc': '2.0', 'id': 2, 'result': {}});
    });

    test('arguments that are not an object', () async {
      final r = await exchange([
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {'name': 'echo', 'arguments': 'x'},
        },
      ]);
      expect(errorCode(r.single), -32602);
    });

    test('a tool name that is not a string', () async {
      final r = await exchange([
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {'name': 3},
        },
      ]);
      expect(errorCode(r.single), -32602);
    });

    test('an id but no method', () async {
      final r = await exchange([
        {'jsonrpc': '2.0', 'id': 5},
      ]);
      expect(errorCode(r.single), -32600);
      expect((r.single! as Map)['id'], 5);
    });

    test('a wrong or missing jsonrpc version', () async {
      final r = await exchange([
        {'id': 1, 'method': 'ping'},
        {'jsonrpc': '1.0', 'id': 2, 'method': 'ping'},
      ]);
      expect(r.map(errorCode), [-32600, -32600]);
    });

    test('an id that is an object', () async {
      final r = await exchange([
        {
          'jsonrpc': '2.0',
          'id': {'a': 1},
          'method': 'ping',
        },
      ]);
      expect(errorCode(r.single), -32600);
      expect((r.single! as Map)['id'], isNull);
    });

    test('a message that is not an object', () async {
      final r = await exchange(['5', '"x"']);
      expect(r.map(errorCode), [-32600, -32600]);
    });

    test('responses from the client get no reply', () async {
      final r = await exchange([
        {'jsonrpc': '2.0', 'id': 1, 'result': {}},
      ]);
      expect(r, isEmpty);
    });
  });

  group('batches', () {
    test('an empty batch is an invalid request', () async {
      final r = await exchange(['[]']);
      expect(errorCode(r.single), -32600);
    });

    test('are refused with protocol 2025-06-18', () async {
      final r = await exchange([
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': {'protocolVersion': '2025-06-18'},
        },
        [
          {'jsonrpc': '2.0', 'id': 2, 'method': 'ping'},
        ],
      ]);
      expect(errorCode(r.last), -32600);
    });

    test('get one array reply with protocol 2025-03-26', () async {
      final r = await exchange([
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': {'protocolVersion': '2025-03-26'},
        },
        [
          {'jsonrpc': '2.0', 'id': 2, 'method': 'ping'},
          {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
          {'jsonrpc': '2.0', 'id': 3, 'method': 'nope'},
        ],
      ]);
      final batch = r.last! as List;
      expect(batch, hasLength(2));
      expect((batch[0] as Map)['id'], 2);
      expect(errorCode(batch[1]), -32601);
    });
  });

  group('cancellation', () {
    test('a cancelled request gets no response', () async {
      final input = StreamController<String>();
      final out = <String>[];
      final done = server.serve(input.stream, out.add);
      input.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 9,
          'method': 'tools/call',
          'params': {'name': 'wait'},
        }),
      );
      await pumpEventQueue();
      expect(seen, hasLength(1));
      input.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'method': 'notifications/cancelled',
          'params': {'requestId': 9},
        }),
      );
      await pumpEventQueue();
      expect(seen.single.cancelled, isTrue);
      input.add(jsonEncode({'jsonrpc': '2.0', 'id': 10, 'method': 'ping'}));
      await input.close();
      await done;
      final ids = [for (final o in out) (jsonDecode(o) as Map)['id']];
      expect(ids, [10]);
    });

    test('closing the input cancels calls still running', () async {
      server = McpServer([
        _waitTool(seen, wait: const Duration(minutes: 5)),
      ], instructions: 'test');
      final sw = Stopwatch()..start();
      final r = await exchange([
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {'name': 'wait'},
        },
      ]);
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      expect(seen.single.cancelled, isTrue);
      // Not cancelled by the client, so the answer is still sent.
      final content = ((r.single! as Map)['result'] as Map)['content'] as List;
      expect((content.single as Map)['text'], 'stopped');
    });
  });
}
