import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'share_link_parser.dart';

/// Серверная часть «моста» для Windows.
///
/// В Android-версии все запросы идут в libXray через MethodChannel. На Windows
/// используется официальный `xray.exe`: версия берётся из CLI, сетевые проверки
/// — из Dart, а ссылки разбираются [ShareLinkParser]. Публичный контракт
/// `Xray.invoke` при этом остаётся тем же `{success, data, error}`.
class WindowsXray {
  static const String executableName = 'xray.exe';

  static String? findExecutable() {
    final explicit = Platform.environment['CURIE_XRAY_EXE'];
    if (explicit != null && explicit.isNotEmpty && File(explicit).existsSync()) {
      return explicit;
    }

    final dirs = <String>[
      _dirOf(Platform.resolvedExecutable),
      Directory.current.path,
      _join(Directory.current.path, 'tools', 'xray'),
      _join(_dirOf(Platform.resolvedExecutable), 'data', 'flutter_assets', 'tools'),
      _join(_dirOf(Platform.resolvedExecutable), 'tools', 'xray'),
    ];
    for (final dir in dirs) {
      final file = File(_join(dir, executableName));
      if (file.existsSync()) return file.path;
    }
    return null;
  }

  /// Обработка JSON-envelope из `Xray.invoke`.
  static Future<Map<String, dynamic>> invoke(
    String method,
    Map<String, dynamic> payload,
  ) async {
    switch (method) {
      case 'xrayVersion':
        return {'version': await version()};
      case 'getFreePorts':
        final count = (payload['count'] as num?)?.toInt() ?? 1;
        return {'ports': await freePorts(count)};
      case 'convertShareLinksToXrayJson':
        final text = (payload['text'] as String?)?.trim() ?? '';
        return {'outbounds': await convertShareLinks(text)};
      case 'pingBatch':
        final configs = (payload['configs'] as List?) ?? const [];
        final timeout = (payload['timeout'] as num?)?.toInt() ?? 5;
        final url = (payload['url'] as String?) ?? '';
        final warm = payload['warm'] == true;
        return {
          'results': await pingBatch(
            configs,
            timeoutSeconds: timeout,
            url: url,
            warm: warm,
          ),
        };
      default:
        throw WindowsXrayException('неизвестный метод Xray: $method');
    }
  }

  static Future<String> version() async {
    final executable = findExecutable();
    if (executable == null) {
      throw const WindowsXrayException(
        'xray.exe не найден. Положите его рядом с Curie.exe '
        'или задайте CURIE_XRAY_EXE.',
      );
    }
    final result = await Process.run(executable, ['version']);
    final output = (result.stdout as String?)?.trim() ?? '';
    final match = RegExp(r'Xray\s+(v?\d+\.\d+\.\d+(?:[.-][0-9A-Za-z]+)*)')
        .firstMatch(output);
    if (match != null) return 'Xray ${match.group(1)}';
    if (output.isNotEmpty) return output.split(RegExp(r'\r?\n')).first;
    throw WindowsXrayException(
      'xray version вернул ${result.exitCode}: ${result.stderr}',
    );
  }

  /// Кандидаты свободных localhost-портов. Как и в libXray, это не бронь:
  /// слушатели сразу закрываются, но шанс коллизии минимален.
  static Future<List<int>> freePorts(int count) async {
    if (count <= 0) return const [];
    final sockets = <ServerSocket>[];
    try {
      for (var i = 0; i < count; i++) {
        sockets.add(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));
      }
      return sockets.map((socket) => socket.port).toList();
    } finally {
      for (final socket in sockets) {
        await socket.close();
      }
    }
  }

  static Future<List<Map<String, dynamic>>> convertShareLinks(String text) async {
    final outbounds = ShareLinkParser.parseText(text);
    if (outbounds.isEmpty) {
      throw const WindowsXrayException('не удалось разобрать ссылку');
    }
    return outbounds;
  }

  /// Реальный GET через узел: поднимаем xray.exe с локальным HTTP-входом и
  /// гоним запрос через выбранный outbound. Раньше здесь был TCP-connect,
  /// из-за чего «через прокси» показывало те же цифры, что и режим TCP, а
  /// неудачные пробы публиковались как успешные.
  static Future<List<Map<String, dynamic>>> pingBatch(
    List<Object?> configs, {
    required int timeoutSeconds,
    required String url,
    required bool warm,
  }) async {
    final results = <Map<String, dynamic>>[];
    final timeout = Duration(seconds: timeoutSeconds > 0 ? timeoutSeconds : 5);

    for (final item in configs) {
      try {
        final ms = await _measureThroughProxy(
          item: item,
          url: url.trim().isEmpty ? 'https://www.gstatic.com/generate_204' : url,
          timeout: timeout,
          warm: warm,
        );
        results.add({'success': true, 'delay': ms});
      } on Object catch (e) {
        results.add({'success': false, 'error': e.toString()});
      }
    }
    return results;
  }

  static Future<int> _measureThroughProxy({
    required Object? item,
    required String url,
    required Duration timeout,
    required bool warm,
  }) async {
    final executable = findExecutable();
    if (executable == null) {
      throw const WindowsXrayException(
        'xray.exe не найден. Положите его рядом с Curie.exe '
        'или задайте CURIE_XRAY_EXE.',
      );
    }
    final probe = _probeConfig(item);
    if (probe == null) {
      throw const WindowsXrayException('нет адреса узла');
    }

    final ports = await freePorts(1);
    if (ports.isEmpty) {
      throw const WindowsXrayException('нет свободного порта');
    }
    final port = ports.first;

    final decoded = jsonDecode(probe.raw);
    if (decoded is! Map) {
      throw const WindowsXrayException('битый конфиг узла');
    }
    final configForPing = <String, dynamic>{
      'log': {'loglevel': 'none'},
      'inbounds': [
        {
          'tag': 'curie-ping-in',
          'listen': '127.0.0.1',
          'port': port,
          'protocol': 'http',
          'settings': {'auth': 'noauth'},
        },
      ],
      'outbounds': decoded['outbounds'],
      if (probe.tag != null)
        'routing': {
          'rules': [
            {
              'type': 'field',
              'inboundTag': ['curie-ping-in'],
              'outboundTag': probe.tag,
            },
          ],
        },
    };

    final dir = await Directory.systemTemp.createTemp('curie-ping-');
    final file = File(_join(dir.path, 'config.json'));
    Process? process;
    HttpClient? client;
    try {
      await file.writeAsString(jsonEncode(configForPing));
      process = await Process.start(executable, ['-c', file.path]);
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());

      client = HttpClient()..findProxy = (uri) => 'PROXY 127.0.0.1:$port';
      client.connectionTimeout = timeout;

      var last = 0;
      for (var run = 0; run < (warm ? 2 : 1); run++) {
        final watch = Stopwatch()..start();
        HttpClientResponse? response;
        // Ядро может ещё не принять слушатель: первый запрос иногда закрывается
        // до заголовков. Повторяем, пока не пройдёт, но не дольше тайм-аута.
        for (var attempt = 0; attempt < 3; attempt++) {
          try {
            final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
            response = await request.close().timeout(timeout);
            await response.drain<void>();
            break;
          } on Object catch (e) {
            // Повторяем только гонку старта ядра. Мёртвый узел должен
            // возвращать ошибку сразу, а не умножать тайм-аут на три.
            final startupRace = e is HttpException &&
                e.message.contains('Connection closed before full header');
            if (!startupRace || attempt == 2) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        }
        watch.stop();
        final code = response?.statusCode ?? 0;
        if (code < 200 || code >= 400) {
          throw WindowsXrayException('HTTP $code');
        }
        last = watch.elapsedMilliseconds;
      }
      return last;
    } finally {
      client?.close();
      process?.kill();
      if (process != null) {
        await process.exitCode.timeout(
          const Duration(seconds: 2),
          onTimeout: () => -1,
        );
      }
      try {
        await dir.delete(recursive: true);
      } on Object {
        // Временный каталог мог быть ещё занят ядром — не важно.
      }
    }
  }

  static ({String raw, String? tag})? _probeConfig(Object? item) {
    if (item is! Map) return null;
    final map = item.cast<String, dynamic>();
    final raw = map['xrayJson'] as String?;
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final outbounds = (decoded['outbounds'] as List?)
            ?.whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList() ??
        const <Map<String, dynamic>>[];
    if (outbounds.isEmpty) return null;
    final requested = map['outboundTag'] as String?;
    final tag = requested != null && outbounds.any((e) => e['tag'] == requested)
        ? requested
        : outbounds.first['tag'] as String?;
    return (raw: raw, tag: tag);
  }

  static String _join(String a, String b, [String? c, String? d]) {
    var result = '$a${Platform.pathSeparator}$b';
    if (c != null) result += '${Platform.pathSeparator}$c';
    if (d != null) result += '${Platform.pathSeparator}$d';
    return result;
  }

  static String _dirOf(String filePath) {
    final separator = Platform.pathSeparator;
    final index = filePath.lastIndexOf(separator);
    return index <= 0 ? filePath : filePath.substring(0, index);
  }
}

class WindowsXrayException implements Exception {
  const WindowsXrayException(this.message);

  final String message;

  @override
  String toString() => message;
}
