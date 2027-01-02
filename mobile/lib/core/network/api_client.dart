import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../constants/service_end.dart';

const accountSuspendedCode = 'ACCOUNT_SUSPENDED';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode, this.code});

  final String message;

  final int? statusCode;

  final String? code;

  @override
  String toString() => message;
}

// Messages for when the server itself can't answer.
abstract final class ServerMessages {
  static const String timeout = 'The server took too long to respond.';
  static const String unreachable =
      "You're offline or the server can't be reached.";
  static const String unavailable =
      'The server is unavailable right now. Try again in a minute.';
  static const String unreadable =
      "The server's reply couldn't be read. Try again in a moment.";
  static const String ended = 'SaveSpoon has ended.';

  static const Set<String> all = {
    timeout,
    unreachable,
    unavailable,
    unreadable,
  };
}

enum ServerWait { none, waking, slow }

class ApiClient {
  ApiClient({
    http.Client? client,
    this.baseUrl = ApiConfig.baseUrl,
    this.timeout = ApiConfig.requestTimeout,
    this.slowAfter = ApiConfig.slowAfter,
    this.longWaitAfter = ApiConfig.longWaitAfter,
    this.awakeFor = ApiConfig.awakeFor,
    this.tokenReader,
    this.onUnauthorized,
    this.onSuspended,
    this.serviceEnded,
    this.onServiceEnded,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;
  final Duration slowAfter;
  final Duration longWaitAfter;
  final Duration awakeFor;
  final Future<String?> Function()? tokenReader;

  final void Function()? onUnauthorized;

  // Called with the server's message, before onUnauthorized, when the
  // account was suspended while signed in.
  final void Function(String message)? onSuspended;

  // Whether to stop sending requests; [ServiceEnd] decides when null.
  final bool Function()? serviceEnded;
  final void Function()? onServiceEnded;

  // The same for every request: waking once one has waited slowAfter, slow
  // once one has waited longWaitAfter.
  final ValueNotifier<ServerWait> serverWait = ValueNotifier(ServerWait.none);
  int _wakingRequests = 0;
  int _slowRequests = 0;
  bool _closed = false;

  // After a request times out, the error screens explain the outage, so the
  // banner stays hidden until a request sent after that timeout gets a reply.
  // Requests from before it no longer count at all.
  int _round = 0;

  DateTime? _answeredAt;

  bool get _awake {
    final answered = _answeredAt;
    return answered != null && DateTime.now().difference(answered) < awakeFor;
  }

  bool _gaveUp = false;

  Future<dynamic> get(String path) => _send(
    (headers) => _client.get(_uri(path), headers: headers),
    needsBody: true,
  );

  Future<dynamic> post(String path, {Map<String, dynamic>? body}) => _send(
    (headers) =>
        _client.post(_uri(path), headers: headers, body: jsonEncode(body)),
  );

  Future<dynamic> patch(String path, {Map<String, dynamic>? body}) => _send(
    (headers) =>
        _client.patch(_uri(path), headers: headers, body: jsonEncode(body)),
  );

  Future<dynamic> put(String path, {Map<String, dynamic>? body}) => _send(
    (headers) =>
        _client.put(_uri(path), headers: headers, body: jsonEncode(body)),
  );

  Future<dynamic> delete(String path, {Map<String, dynamic>? body}) => _send(
    (headers) => _client.delete(
      _uri(path),
      headers: headers,
      body: body == null ? null : jsonEncode(body),
    ),
  );

  // Sends one file as multipart form data, with PUT unless [method] says.
  Future<dynamic> putFile(
    String path, {
    required String field,
    required List<int> bytes,
    required String filename,
    Map<String, String> fields = const {},
    String method = 'PUT',
  }) => _send((headers) async {
    final request = http.MultipartRequest(method, _uri(path))
      ..headers.addAll(headers..remove('Content-Type'))
      ..fields.addAll(fields)
      ..files.add(
        http.MultipartFile.fromBytes(field, bytes, filename: filename),
      );
    return http.Response.fromStream(await _client.send(request));
  });

  // Starts a sleeping server early. Errors are ignored.
  Future<void> wakeUp() async {
    try {
      await _send(
        (headers) => _client.get(_uri('/api/health'), headers: headers),
        withToken: false,
      );
    } on Object {
      return;
    }
  }

  void close() {
    _closed = true;
    serverWait.dispose();
    _client.close();
  }

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  void _updateWait({int waking = 0, int slow = 0, int? round}) {
    if (round != null && round != _round) return;
    _wakingRequests += waking;
    _slowRequests += slow;
    if (_closed) return;
    serverWait.value = _gaveUp
        ? ServerWait.none
        : _slowRequests > 0
        ? ServerWait.slow
        : _wakingRequests > 0
        ? ServerWait.waking
        : ServerWait.none;
  }

  // Render answers 502, 503 or 504 with its own page while the server is
  // starting, suspended or down.
  bool _hostUnavailable(http.Response response, dynamic data) =>
      const {502, 503, 504}.contains(response.statusCode) &&
      !(data is Map && data['error'] is String);

  Future<dynamic> _send(
    Future<http.Response> Function(Map<String, String> headers) request, {
    bool withToken = true,
    bool needsBody = false,
  }) async {
    if (serviceEnded?.call() ?? ServiceEnd.reached(baseUrl: baseUrl)) {
      // A page may send this while it is being built.
      await null;
      onServiceEnded?.call();
      throw const ApiException(ServerMessages.ended);
    }
    final token = withToken ? await tokenReader?.call() : null;
    final headers = {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };

    final round = _round;
    var stage = ServerWait.none;
    final wakingTimer = Timer(slowAfter, () {
      if (round != _round || stage != ServerWait.none || _awake) return;
      stage = ServerWait.waking;
      _updateWait(waking: 1);
    });
    final slowTimer = Timer(longWaitAfter, () {
      if (round != _round) return;
      final was = stage;
      stage = ServerWait.slow;
      _updateWait(waking: was == ServerWait.waking ? -1 : 0, slow: 1);
    });

    final http.Response response;
    try {
      response = await request(headers).timeout(timeout);
    } on TimeoutException {
      _round++;
      _gaveUp = true;
      _wakingRequests = 0;
      _slowRequests = 0;
      _updateWait();
      throw const ApiException(ServerMessages.timeout);
    } on IOException {
      throw const ApiException(ServerMessages.unreachable);
    } on http.ClientException {
      throw const ApiException(ServerMessages.unreachable);
    } finally {
      wakingTimer.cancel();
      slowTimer.cancel();
      switch (stage) {
        case ServerWait.waking:
          _updateWait(waking: -1, round: round);
        case ServerWait.slow:
          _updateWait(slow: -1, round: round);
        case ServerWait.none:
          break;
      }
    }

    if (_gaveUp && round == _round) {
      _gaveUp = false;
      _updateWait();
    }

    final data = _decode(response.body);
    if (_hostUnavailable(response, data)) {
      throw ApiException(
        ServerMessages.unavailable,
        statusCode: response.statusCode,
      );
    }
    _answeredAt = DateTime.now();

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final unreadable =
          (response.body.trim().isNotEmpty && data == null) ||
          (needsBody && data is! Map && data is! List);
      if (unreadable) {
        throw ApiException(
          ServerMessages.unreadable,
          statusCode: response.statusCode,
        );
      }
      return data;
    }

    final map = data is Map ? data : const {};
    if (response.statusCode == 401 && token != null) {
      if (map['code'] == accountSuspendedCode && map['error'] is String) {
        onSuspended?.call(map['error'] as String);
      }
      onUnauthorized?.call();
    }

    throw ApiException(
      map['error'] is String ? map['error'] as String : 'Something went wrong.',
      statusCode: response.statusCode,
      code: map['code'] is String ? map['code'] as String : null,
    );
  }

  dynamic _decode(String body) {
    if (body.isEmpty) return null;
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }
}
