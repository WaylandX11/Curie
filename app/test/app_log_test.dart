import 'package:curie/src/services/app_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('subscription url keeps only the host', () {
    final masked = AppLog.redactUrl(
      'https://sub.example.com/api/sub/secret-token?device=abc',
    );

    expect(masked, 'https://sub.example.com/…');
    expect(masked.contains('secret'), isFalse);
    expect(masked.contains('device'), isFalse);
  });

  test('subscription url keeps a non-default port', () {
    expect(
      AppLog.redactUrl('http://10.0.0.5:8080/sub/123'),
      'http://10.0.0.5:8080/…',
    );
  });

  test('unparsable url is fully hidden', () {
    expect(AppLog.redactUrl('не ссылка'), '<ссылка скрыта>');
    expect(AppLog.redactUrl(''), '<ссылка скрыта>');
  });
}
