import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:curie_windows/src/services/windows_xray.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('via Proxy performs a real GET through the node', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType('text', 'plain');
      request.response.contentLength = 2;
      request.response.write('ok');
      unawaited(request.response.close());
    });
    addTearDown(server.close);

    const config = <String, dynamic>{
      'outbounds': [
        <String, dynamic>{
          'tag': 'proxy',
          'protocol': 'freedom',
          'settings': <String, dynamic>{},
        },
      ],
    };
    final Map<String, dynamic> item = {
      'xrayJson': jsonEncode(config),
      'outboundTag': 'proxy',
    };

    final results = await WindowsXray.pingBatch(
      [item],
      timeoutSeconds: 5,
      url: 'http://127.0.0.1:${server.port}/generate_204',
      warm: true,
    );

    expect(results, hasLength(1));
    expect(results.single['success'], isTrue, reason: results.toString());
    expect(results.single['delay'], isA<int>());
  });

  test('a failed probe is reported as failure, not as a huge delay', () async {
    const config = <String, dynamic>{
      'outbounds': [
        <String, dynamic>{
          'tag': 'proxy',
          'protocol': 'freedom',
          'settings': <String, dynamic>{},
        },
      ],
    };
    final Map<String, dynamic> item = {
      'xrayJson': jsonEncode(config),
      'outboundTag': 'proxy',
    };

    final results = await WindowsXray.pingBatch(
      [item],
      timeoutSeconds: 1,
      url: 'http://127.0.0.1:1/generate_204',
      warm: false,
    );

    expect(results.single['success'], isFalse);
    expect(results.single['error'], isNotEmpty);
  });
}
