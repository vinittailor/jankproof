import 'dart:async';
import 'dart:convert' show Encoding;
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

/// Counts in-flight HTTP requests made through `dart:io` (which covers
/// `package:http` and `dio` on Android, iOS and desktop) as loading work.
///
/// A request is busy from the moment it's opened until its response body
/// has been read, fails, or is cancelled. Any `HttpOverrides` the app had
/// already installed keep working: their clients get wrapped too.
///
/// If the app sets `HttpOverrides.global` after this, its overrides replace
/// ours and tracking stops; [httpTrackingActive] then says so.
bool installHttpTracking(void Function() Function() begin) {
  HttpOverrides.global = _TrackingOverrides(HttpOverrides.current, begin);
  return true;
}

/// Whether the HTTP tracking installed by [installHttpTracking] is still
/// the one `dart:io` uses.
bool httpTrackingActive() => HttpOverrides.current is _TrackingOverrides;

/// Emulators and simulators draw with the computer's graphics, so their
/// timings aren't like a real phone's.
Future<bool> detectEmulator() async {
  try {
    if (Platform.isIOS) {
      return Platform.environment.containsKey('SIMULATOR_DEVICE_NAME');
    }
    if (!Platform.isAndroid) return false;
    Future<String> prop(String name) async =>
        ((await Process.run('getprop', [name])).stdout as String).trim();
    if (await prop('ro.kernel.qemu') == '1') return true;
    if (await prop('ro.boot.qemu') == '1') return true;
    final hardware = await prop('ro.hardware');
    if (hardware.contains('goldfish') || hardware.contains('ranchu')) {
      return true;
    }
    final model = await prop('ro.product.model');
    return model.contains('sdk_gphone') || model.contains('Emulator');
  } catch (_) {
    return false;
  }
}

@visibleForTesting
HttpClient trackingHttpClient(
  HttpClient inner,
  void Function() Function() begin,
) => _TrackingClient(inner, begin);

class _TrackingOverrides extends HttpOverrides {
  _TrackingOverrides(this._previous, this._begin);

  final HttpOverrides? _previous;
  final void Function() Function() _begin;

  @override
  HttpClient createHttpClient(SecurityContext? context) => _TrackingClient(
    _previous?.createHttpClient(context) ?? super.createHttpClient(context),
    _begin,
  );

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) =>
      _previous?.findProxyFromEnvironment(url, environment) ??
      super.findProxyFromEnvironment(url, environment);
}

class _TrackingClient implements HttpClient {
  _TrackingClient(this._inner, this._begin);

  final HttpClient _inner;
  final void Function() Function() _begin;

  Future<HttpClientRequest> _track(Future<HttpClientRequest> open) {
    final end = _begin();
    return open.then<HttpClientRequest>(
      (r) => _TrackingRequest(r, end),
      onError: (Object e, StackTrace s) {
        end();
        Error.throwWithStackTrace(e, s);
      },
    );
  }

  @override
  Future<HttpClientRequest> open(
    String method,
    String host,
    int port,
    String path,
  ) => _track(_inner.open(method, host, port, path));

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      _track(_inner.openUrl(method, url));

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      _track(_inner.get(host, port, path));
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _track(_inner.getUrl(url));
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      _track(_inner.post(host, port, path));
  @override
  Future<HttpClientRequest> postUrl(Uri url) => _track(_inner.postUrl(url));
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      _track(_inner.put(host, port, path));
  @override
  Future<HttpClientRequest> putUrl(Uri url) => _track(_inner.putUrl(url));
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      _track(_inner.delete(host, port, path));
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => _track(_inner.deleteUrl(url));
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      _track(_inner.head(host, port, path));
  @override
  Future<HttpClientRequest> headUrl(Uri url) => _track(_inner.headUrl(url));
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      _track(_inner.patch(host, port, path));
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => _track(_inner.patchUrl(url));

  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration v) => _inner.idleTimeout = v;
  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? v) => _inner.connectionTimeout = v;
  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? v) => _inner.maxConnectionsPerHost = v;
  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool v) => _inner.autoUncompress = v;
  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? v) => _inner.userAgent = v;

  @override
  set authenticate(
    Future<bool> Function(Uri url, String scheme, String? realm)? f,
  ) => _inner.authenticate = f;
  @override
  void addCredentials(
    Uri url,
    String realm,
    HttpClientCredentials credentials,
  ) => _inner.addCredentials(url, realm, credentials);
  @override
  set connectionFactory(
    Future<ConnectionTask<Socket>> Function(
      Uri url,
      String? proxyHost,
      int? proxyPort,
    )?
    f,
  ) => _inner.connectionFactory = f;
  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;
  @override
  set authenticateProxy(
    Future<bool> Function(String host, int port, String scheme, String? realm)?
    f,
  ) => _inner.authenticateProxy = f;
  @override
  void addProxyCredentials(
    String host,
    int port,
    String realm,
    HttpClientCredentials credentials,
  ) => _inner.addProxyCredentials(host, port, realm, credentials);
  @override
  set badCertificateCallback(
    bool Function(X509Certificate cert, String host, int port)? callback,
  ) => _inner.badCertificateCallback = callback;
  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;
  @override
  void close({bool force = false}) => _inner.close(force: force);
}

class _TrackingRequest implements HttpClientRequest {
  _TrackingRequest(this._inner, this._end);

  final HttpClientRequest _inner;
  final void Function() _end;

  late final Future<HttpClientResponse> _response = _inner.done.then(
    (r) => _TrackingResponse(r, _end),
    onError: (Object e, StackTrace s) {
      _end();
      Error.throwWithStackTrace(e, s);
    },
  );

  @override
  Future<HttpClientResponse> get done => _response;

  @override
  Future<HttpClientResponse> close() {
    // Errors also arrive through `done`, which the caller handles.
    _inner.close().ignore();
    return _response;
  }

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    _inner.abort(exception, stackTrace);
    _end();
  }

  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  set persistentConnection(bool v) => _inner.persistentConnection = v;
  @override
  bool get followRedirects => _inner.followRedirects;
  @override
  set followRedirects(bool v) => _inner.followRedirects = v;
  @override
  int get maxRedirects => _inner.maxRedirects;
  @override
  set maxRedirects(int v) => _inner.maxRedirects = v;
  @override
  int get contentLength => _inner.contentLength;
  @override
  set contentLength(int v) => _inner.contentLength = v;
  @override
  bool get bufferOutput => _inner.bufferOutput;
  @override
  set bufferOutput(bool v) => _inner.bufferOutput = v;
  @override
  String get method => _inner.method;
  @override
  Uri get uri => _inner.uri;
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding v) => _inner.encoding = v;
  @override
  void add(List<int> data) => _inner.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);
  @override
  Future<void> addStream(Stream<List<int>> stream) => _inner.addStream(stream);
  @override
  Future<void> flush() => _inner.flush();
  @override
  void write(Object? object) => _inner.write(object);
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      _inner.writeAll(objects, separator);
  @override
  void writeln([Object? object = '']) => _inner.writeln(object);
  @override
  void writeCharCode(int charCode) => _inner.writeCharCode(charCode);
}

class _TrackingResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _TrackingResponse(this._inner, this._end);

  final HttpClientResponse _inner;
  final void Function() _end;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final sub = _TrackingSubscription(
      _inner.listen(null, cancelOnError: cancelOnError),
      _end,
      cancelOnError ?? false,
    );
    sub
      ..onData(onData)
      ..onError(onError)
      ..onDone(onDone);
    return sub;
  }

  @override
  int get statusCode => _inner.statusCode;
  @override
  String get reasonPhrase => _inner.reasonPhrase;
  @override
  int get contentLength => _inner.contentLength;
  @override
  HttpClientResponseCompressionState get compressionState =>
      _inner.compressionState;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  bool get isRedirect => _inner.isRedirect;
  @override
  List<RedirectInfo> get redirects => _inner.redirects;
  @override
  Future<HttpClientResponse> redirect([
    String? method,
    Uri? url,
    bool? followLoops,
  ]) => _inner.redirect(method, url, followLoops);
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  Future<Socket> detachSocket() {
    _end();
    return _inner.detachSocket();
  }

  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  X509Certificate? get certificate => _inner.certificate;
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
}

/// Ends the request's busy time when the body is done, fails (with
/// cancelOnError) or is cancelled, however the handlers get attached.
class _TrackingSubscription implements StreamSubscription<List<int>> {
  _TrackingSubscription(this._inner, this._end, this._cancelOnError);

  final StreamSubscription<List<int>> _inner;
  final void Function() _end;
  final bool _cancelOnError;

  @override
  void onData(void Function(List<int> data)? handleData) =>
      _inner.onData(handleData);

  @override
  void onError(Function? handleError) {
    _inner.onError((Object e, StackTrace s) {
      if (_cancelOnError) _end();
      if (handleError is void Function(Object, StackTrace)) {
        handleError(e, s);
      } else if (handleError is void Function(Object)) {
        handleError(e);
      } else {
        Zone.current.handleUncaughtError(e, s);
      }
    });
  }

  @override
  void onDone(void Function()? handleDone) {
    _inner.onDone(() {
      _end();
      handleDone?.call();
    });
  }

  @override
  Future<void> cancel() {
    _end();
    return _inner.cancel();
  }

  @override
  void pause([Future<void>? resumeSignal]) => _inner.pause(resumeSignal);
  @override
  void resume() => _inner.resume();
  @override
  bool get isPaused => _inner.isPaused;

  @override
  Future<E> asFuture<E>([E? futureValue]) {
    final done = Completer<E>();
    onDone(() => done.complete(futureValue as E));
    _inner.onError((Object e, StackTrace s) {
      _end();
      _inner.cancel();
      done.completeError(e, s);
    });
    return done.future;
  }
}
