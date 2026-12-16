import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:jankproof_mcp/jankproof_mcp.dart';
import 'package:jankproof_mcp/src/launcher.dart';
import 'package:jankproof_mcp/src/session.dart';
import 'package:jankproof_mcp/src/tools.dart';
import 'package:jankproof_mcp/vm.dart';
import 'package:test/test.dart';

import 'fake_link.dart';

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

  group('VM address edge cases', () {
    test('a bare host and port gets ws://', () {
      expect(normalizeVmUri('localhost:8181/x'), 'ws://localhost:8181/x/ws');
      expect(
        normalizeVmUri(' 127.0.0.1:8181/AbC=/ '),
        'ws://127.0.0.1:8181/AbC=/ws',
      );
    });
    test('https becomes wss', () {
      expect(normalizeVmUri('https://host:1/x/'), 'wss://host:1/x/ws');
    });
    test('other schemes and empty input are refused', () {
      expect(() => normalizeVmUri('ftp://host:1/x'), throwsFormatException);
      expect(() => normalizeVmUri('  '), throwsFormatException);
    });
    test('loopback hosts', () {
      for (final h in ['localhost', '127.0.0.1', '127.1.2.3', '::1']) {
        expect(isLoopbackHost(h), isTrue, reason: h);
      }
      for (final h in ['192.168.1.10', 'example.com', '10.0.2.2']) {
        expect(isLoopbackHost(h), isFalse, reason: h);
      }
    });
  });

  group('tool arguments', () {
    test('start_app refuses a device id with shell characters', () async {
      for (final bad in ['x & calc', 'a;b', r'$(x)', 'a b', '']) {
        final r = await call('start_app', {'device': bad});
        expect(r.isError, isTrue, reason: bad);
        expect(r.text, contains('is not valid'));
      }
      expect(checkDeviceId('emulator-5554'), 'emulator-5554');
      expect(checkDeviceId('192.168.1.5:5555'), '192.168.1.5:5555');
      expect(checkDeviceId('00008030-001A2B3C4D5E'), isNotEmpty);
    });

    test('start_app refuses a project folder that does not exist', () async {
      final r = await call('start_app', {'project_dir': '${dir.path}/missing'});
      expect(r.isError, isTrue);
      expect(r.text, contains('does not exist'));
    });

    test('arguments of the wrong type are a tool error', () async {
      final r = await call('start_app', {'device': 5554});
      expect(r.isError, isTrue);
      expect(r.text, contains('"device" must be a string'));
      await call('connect', {'vm_uri': 'ws://127.0.0.1:1/x=/ws'});
      final p = await call('prove', {'pairs': 'ten'});
      expect(p.isError, isTrue);
      expect(p.text, contains('"pairs" must be a number'));
    });

    test('connect refuses what is not an address', () async {
      final r = await call('connect', {'vm_uri': 'ftp://x:1/y'});
      expect(r.isError, isTrue);
      expect(r.text, contains('is not a VM service address'));
    });

    test('connect warns when the app is on another machine', () async {
      final local = await call('connect', {'vm_uri': 'http://127.0.0.1:1/x/'});
      expect(local.text, isNot(contains('Warning')));
      final remote = await call('connect', {
        'vm_uri': 'http://192.168.1.10:5000/x=/',
      });
      expect(remote.isError, isFalse);
      expect(remote.text, contains('Warning: 192.168.1.10 is not this'));
      expect(remote.data!['warning'], isNotNull);
    });
  });

  group('tool calls', () {
    test(
      'state-changing tools run one at a time; status does not wait',
      () async {
        var running = 0, most = 0;
        final gate = Completer<void>();
        session = AgentSession(
          projectDir: dir.path,
          connector: (ws) async {
            running++;
            most = running > most ? running : most;
            await gate.future;
            running--;
            return (fake as AppLink, () async {});
          },
        );
        tools = {for (final t in jankProofTools(session)) t.name: t};
        final a = call('connect', {'vm_uri': 'ws://127.0.0.1:1/a/ws'});
        final b = call('connect', {'vm_uri': 'ws://127.0.0.1:1/b/ws'});
        final status = await call('status');
        expect(status.text, contains('Not connected'));
        gate.complete();
        await Future.wait([a, b]);
        expect(most, 1);
        expect(session.vmUri, 'ws://127.0.0.1:1/b/ws');
      },
    );

    test('slow_frames stops watching when cancelled', () async {
      await call('connect', {'vm_uri': 'ws://127.0.0.1:1/x=/ws'});
      final ctx = ToolContext();
      final sw = Stopwatch()..start();
      final r = tools['slow_frames']!.run({'seconds': 60}, ctx);
      await pumpEventQueue();
      ctx.cancel();
      expect((await r).text, contains('cancelled'));
      expect(sw.elapsed, lessThan(const Duration(seconds: 10)));
    });

    test(
      'prove advice uses the whole scenario when no screen is named',
      () async {
        final link = ConfigurableLink(route: null);
        session = AgentSession(
          projectDir: dir.path,
          connector: (ws) async => (link as AppLink, () async {}),
        );
        tools = {for (final t in jankProofTools(session)) t.name: t};
        await call('connect', {'vm_uri': 'ws://127.0.0.1:1/x=/ws'});
        session.saveRecording(fakeRecording);
        final r = await call('prove', {'pairs': 6});
        expect(r.isError, isFalse, reason: r.text);
        expect(r.text, contains('Whole scenario: improved.'));
        expect(r.text, contains('measurably faster'));
        expect(r.text, isNot(contains('No measurable change')));
      },
    );

    test('prove advice for a whole-scenario regression', () {
      const result = ProveResult(
        status: ProveStatus.regressed,
        headline: Metric.p90Ui,
        comparisons: {},
        issues: [],
        notes: [],
        pairsUsed: 6,
        pairsDropped: 0,
        verdict: 'Frames are 20% slower.',
        evidence: '',
      );
      final r = proveReport(
        const ProveOutcome(results: {'': result}, warnings: [], pairsRun: 6),
        fakeInfo,
      );
      expect(r.text, contains('The "after" code is slower'));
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
