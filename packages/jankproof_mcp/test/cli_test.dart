import 'package:jankproof_mcp/src/cli.dart';
import 'package:test/test.dart';

void main() {
  group('server mode', () {
    test('no arguments runs the server in the current folder', () {
      final a = parseCli([]);
      expect(a.serve, isTrue);
      expect(a.project, isNull);
    });

    test('takes --project', () {
      final a = parseCli(['--project', 'C:/apps/shop']);
      expect(a.serve, isTrue);
      expect(a.project, 'C:/apps/shop');
    });

    test('falls back to JANKPROOF_PROJECT', () {
      final a = parseCli([], environment: {'JANKPROOF_PROJECT': '/apps/x'});
      expect(a.project, '/apps/x');
      final b = parseCli(
        ['--project=/apps/y'],
        environment: {'JANKPROOF_PROJECT': '/apps/x'},
      );
      expect(b.project, '/apps/y');
    });

    test('refuses other options', () {
      expect(
        () => parseCli(['--pairs', '10']),
        throwsA(
          isA<UsageError>().having(
            (e) => e.message,
            'message',
            contains('only takes --project'),
          ),
        ),
      );
    });
  });

  group('one tool', () {
    test('dashes become underscores', () {
      final a = parseCli(['slow-frames', '--vm-uri', 'ws://x/ws']);
      expect(a.command, 'slow_frames');
      expect(a.vmUri, 'ws://x/ws');
      expect(a.options, isEmpty);
    });

    test('only known numeric options become numbers', () {
      final a = parseCli([
        'start_app',
        '--device',
        '5554',
        '--project-dir',
        '2024',
        '--pairs',
        '10',
        '--seconds=2.5',
      ]);
      expect(a.options['device'], '5554');
      expect(a.options['project_dir'], '2024');
      expect(a.options['pairs'], 10);
      expect(a.options['seconds'], 2.5);
    });

    test('a numeric option needs a number', () {
      expect(
        () => parseCli(['prove', '--pairs', 'ten']),
        throwsA(isA<UsageError>()),
      );
    });

    test('--json is a flag; a value is missing at the end', () {
      expect(parseCli(['status', '--json']).json, isTrue);
      expect(() => parseCli(['status', '--side']), throwsA(isA<UsageError>()));
      expect(() => parseCli(['status', 'extra']), throwsA(isA<UsageError>()));
    });

    test('help', () {
      expect(parseCli(['help']).command, 'help');
      expect(parseCli(['--help']).command, 'help');
    });
  });
}
