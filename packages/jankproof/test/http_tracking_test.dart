// Kept apart from widget tests: flutter_test's widget binding replaces
// HttpClient with a fake that answers 400 to everything.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jankproof/src/platform_io.dart';
import 'package:jankproof/src/readiness.dart';

void main() {
  late HttpServer server;
  late Uri url;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    url = Uri.parse('http://127.0.0.1:${server.port}/');
    server.listen((request) async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      request.response.write('hello');
      await request.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  test('a request is loading until its body has been read', () async {
    final readiness = Readiness();
    final client = trackingHttpClient(HttpClient(), readiness.begin);
    final request = await client.getUrl(url);
    expect(readiness.pending, 1);
    final response = await request.close();
    expect(readiness.pending, 1, reason: 'body not read yet');
    final body = await response.transform(utf8.decoder).join();
    expect(body, 'hello');
    expect(readiness.pending, 0);
    client.close();
  });

  test('cancelling the body ends loading', () async {
    final readiness = Readiness();
    final client = trackingHttpClient(HttpClient(), readiness.begin);
    final response = await (await client.getUrl(url)).close();
    await response.listen((_) {}).cancel();
    expect(readiness.pending, 0);
    client.close();
  });

  test('a failed connection ends loading', () async {
    final readiness = Readiness();
    final client = trackingHttpClient(HttpClient(), readiness.begin);
    await server.close(force: true);
    await expectLater(client.getUrl(url), throwsA(isA<SocketException>()));
    expect(readiness.pending, 0);
    client.close();
  });

  test('installing wraps every new HttpClient', () async {
    final previous = HttpOverrides.current;
    addTearDown(() => HttpOverrides.global = previous);
    final readiness = Readiness();
    installHttpTracking(readiness.begin);
    final client = HttpClient();
    final response = await (await client.getUrl(url)).close();
    expect(readiness.pending, 1);
    await response.drain<void>();
    expect(readiness.pending, 0);
    client.close();
  });
}
