import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:jankproof_mcp/vm.dart';
import 'package:jankproof_mcp/jankproof_mcp.dart';
import 'package:test/test.dart';

const _info = AppInfo(
  deepMode: true,
  buildMode: BuildMode.profile,
  refreshHz: 60,
  canReset: true,
  protocol: supportedProtocol,
);

final _recording = AppRecording({
  'version': 1,
  'inputs': [
    {'type': 'down', 't': 0, 'x': 10, 'y': 10, 'g': 0},
    {'type': 'up', 't': 60000, 'x': 10, 'y': 10, 'g': 0},
  ],
  'durationUs': 4000000,
  'window': {'w': 400, 'h': 800},
  'screensOpened': <String>[],
  'pops': 0,
});

const _slowLabel = CodeFrame(
  name: '_slowLabel',
  library: 'package:my_app/main.dart',
  file: 'file:///C:/work/my_app/lib/main.dart',
  line: 50,
);

/// "before" home frames take 20 ms in _slowLabel; "after" ones 5 ms.
class _FakeLink implements AppLink {
  int calls = 0;
  bool recording = false;
  final frameOut = StreamController<List<FrameSample>>.broadcast();

  @override
  Future<AppInfo> info() async => _info;
  @override
  Stream<List<FrameSample>> get frames => frameOut.stream;
  @override
  Stream<RouteChange> get screenOpened => const Stream.empty();
  @override
  Stream<(String, Map<String, int>)> get leaks => const Stream.empty();
  @override
  Future<void> recordStart() async => recording = true;
  @override
  Future<AppRecording> recordStop() async => _recording;

  @override
  Future<AppReplay> replay(AppRecording r, {required String side}) async {
    final wobble = 1 + ((calls++ % 3) - 1) * 0.02;
    final ui = (side == 'after' ? 5.0 : 20.0) * wobble;
    return AppReplay(
      side,
      [
        for (var i = 0; i < 120; i++)
          FrameSample(
            startMicros: i * 16667,
            uiMs: i.isEven ? ui : 3,
            rasterMs: 3,
            route: '/',
          ),
      ],
      r.trace,
      side == 'after' ? 4 : 0,
    );
  }

  @override
  Future<FrameCode> frameCode(FrameSample frame) async => attributeCpu([
    for (var i = 0; i < 18; i++) [_slowLabel],
    [const CodeFrame(name: '_drawFrame', library: 'dart:ui')],
  ], appPackage: 'my_app');

  @override
  void dispose() {}
}

void main() {
  late Directory dir;
  late _FakeLink fake;
  late AgentSession session;
  late Map<String, ToolDef> tools;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('jankproof_mcp_test');
    fake = _FakeLink();
    session = AgentSession(
      projectDir: dir.path,
      connector: (ws) async => (fake as AppLink, () async {}),
    );
    tools = {for (final t in jankProofTools(session)) t.name: t};
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<ToolResult> call(
    String name, [
    Map<String, Object?> args = const {},
  ]) => tools[name]!.run(args, ToolContext());

  test('packageVersion matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*(\S+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);
    expect(version, packageVersion);
  });

  group('VM address', () {
    test('accepts what flutter run prints', () {
      expect(
        normalizeVmUri('http://127.0.0.1:52201/DhXELlE8Wgo=/'),
        'ws://127.0.0.1:52201/DhXELlE8Wgo=/ws',
      );
    });
    test('accepts a ws address as is', () {
      expect(
        normalizeVmUri('ws://127.0.0.1:52201/DhXELlE8Wgo=/ws'),
        'ws://127.0.0.1:52201/DhXELlE8Wgo=/ws',
      );
    });
    test('accepts a DevTools link', () {
      expect(
        normalizeVmUri(
          'http://127.0.0.1:52201/DhXELlE8Wgo=/devtools/?uri=ws://127.0.0.1:52201/DhXELlE8Wgo=/ws',
        ),
        'ws://127.0.0.1:52201/DhXELlE8Wgo=/ws',
      );
    });
  });

  group('tools', () {
    test('need a connection first and say how to get one', () async {
      final r = await call('slow_frames');
      expect(r.isError, isTrue);
      expect(r.text, contains('start_app'));
    });

    test('status after connect says to record first', () async {
      final r = await call('connect', {'vm_uri': 'http://127.0.0.1:1/x=/'});
      expect(r.isError, isFalse);
      expect(r.text, contains('60 Hz'));
      expect(r.text, contains('16.67 ms'));
      expect(r.text, contains('record_start'));
    });

    test('record saves the recording in the project', () async {
      await call('connect', {'vm_uri': 'ws://127.0.0.1:1/x=/ws'});
      await call('record_start');
      expect(fake.recording, isTrue);
      final r = await call('record_stop');
      expect(r.isError, isFalse);
      expect(session.recordingFile.existsSync(), isTrue);
      expect(session.loadRecording()!.inputCount, 2);
    });

    test(
      'slow_frames names the slow function with its file and line',
      () async {
        await call('connect', {'vm_uri': 'ws://127.0.0.1:1/x=/ws'});
        session.saveRecording(_recording);
        final r = await call('slow_frames');
        expect(r.isError, isFalse);
        expect(r.text, contains('over budget on the UI thread'));
        expect(
          r.text,
          contains('_slowLabel at C:/work/my_app/lib/main.dart:50: 18 of 19'),
        );
        final slow = (r.data!['slowFrames']! as List).first as Map;
        expect((slow['yourCode'] as List).first['function'], '_slowLabel');
      },
    );

    test('prove gives a measured verdict per screen', () async {
      await call('connect', {'vm_uri': 'ws://127.0.0.1:1/x=/ws'});
      session.saveRecording(_recording);
      final r = await call('prove', {'pairs': 6});
      expect(r.isError, isFalse, reason: r.text);
      expect(r.text, contains('Screen /: improved.'));
      expect(r.text, contains('Remove the JankProof.isAfter switch'));
      final home = (r.data!['screens']! as Map)['/'] as Map;
      expect(home['status'], 'improved');
      expect(home['pairsFaster'], 6);
    });

    test('prove without a recording says how to make one', () async {
      await call('connect', {'vm_uri': 'ws://127.0.0.1:1/x=/ws'});
      final r = await call('prove');
      expect(r.isError, isTrue);
      expect(r.text, contains('record_start'));
    });
  });

  group('MCP protocol', () {
    late McpServer server;
    setUp(
      () => server = McpServer(tools.values.toList(), instructions: workflow),
    );

    test('initialize answers with tools and the workflow', () async {
      final r = (await server.handle({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {
          'protocolVersion': '2025-06-18',
          'capabilities': {},
          'clientInfo': {'name': 'test', 'version': '1'},
        },
      }))!;
      final result = r['result']! as Map;
      expect(result['protocolVersion'], '2025-06-18');
      expect(result['capabilities'], containsPair('tools', isA<Map>()));
      expect(result['instructions'], contains('JankProof.isAfter'));
    });

    test('an unknown protocol version gets the newest one', () async {
      final r = (await server.handle({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '1999-01-01'},
      }))!;
      expect((r['result']! as Map)['protocolVersion'], '2025-06-18');
    });

    test('tools/list lists every tool with a schema', () async {
      final r = (await server.handle({
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/list',
      }))!;
      final listed = ((r['result']! as Map)['tools'] as List).cast<Map>();
      expect(
        listed.map((t) => t['name']),
        containsAll(['start_app', 'slow_frames', 'prove', 'record_start']),
      );
      expect(listed.first['inputSchema'], containsPair('type', 'object'));
    });

    test('tools/call returns text content', () async {
      final r = (await server.handle({
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'tools/call',
        'params': {'name': 'status', 'arguments': {}},
      }))!;
      final result = r['result']! as Map;
      expect(result['isError'], isFalse);
      expect(
        (result['content'] as List).first['text'],
        contains('Not connected'),
      );
    });

    test('notifications get no reply; unknown methods get an error', () async {
      expect(
        await server.handle({
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        }),
        isNull,
      );
      final r = (await server.handle({
        'jsonrpc': '2.0',
        'id': 4,
        'method': 'resources/list',
      }))!;
      expect((r['error']! as Map)['code'], -32601);
    });

    test('serve reads lines and writes one JSON reply per line', () async {
      final out = <String>[];
      await server.serve(
        Stream.fromIterable([
          jsonEncode({'jsonrpc': '2.0', 'id': 7, 'method': 'ping'}),
          '',
          'not json',
        ]),
        out.add,
      );
      expect(out, hasLength(2));
      expect(jsonDecode(out.first), {'jsonrpc': '2.0', 'id': 7, 'result': {}});
      expect((jsonDecode(out.last) as Map)['error']['code'], -32700);
    });
  });
}
