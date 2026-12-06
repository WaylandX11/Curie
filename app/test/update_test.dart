import 'package:curie/src/services/update.dart';
import 'package:curie/src/services/update_notifier.dart';
import 'package:flutter_test/flutter_test.dart';

const _release = GithubRelease(
  version: '26.12.06.1458',
  tag: 'v26.12.06.1458-alpha',
  htmlUrl: 'page',
  notes: 'Xray-core: v26.12.1',
  downloadUrl: 'apk',
  coreVersion: '26.12.1',
);

void main() {
  test('an app-only release is not shown anywhere', () {
    UpdateNotifier.clear();
    UpdateNotifier.publish(const UpdateNotice(_release), showCoreDialog: true);
    expect(UpdateNotifier.available.value, isNull);
    expect(UpdateNotifier.coreDialog.value, isNull);
  });

  test('a new Xray core is published and may open the dialog', () {
    UpdateNotifier.clear();
    UpdateNotifier.publish(
      const UpdateNotice(_release, coreUpdated: true),
      showCoreDialog: true,
    );
    expect(UpdateNotifier.available.value?.release.coreVersion, '26.12.1');
    expect(UpdateNotifier.coreDialog.value?.coreUpdated, isTrue);
  });

  test('parses tag, notes and the universal APK', () {
    final release = GithubUpdate.parseRelease({
      'tag_name': 'v26.11.24.1513-alpha',
      'html_url': 'https://github.com/WaylandX11/Curie/releases/tag/x',
      'body': 'новая версия',
      'assets': [
        {
          'name': 'curie-v26.11.24.1513-alpha-universal.apk',
          'browser_download_url': 'u',
        },
        {
          'name': 'curie-v26.11.24.1513-alpha-arm64.apk',
          'browser_download_url': 'a64',
        },
        {
          'name': 'curie-v26.11.24.1513-alpha-universal.apk.sha256',
          'browser_download_url': 'bad',
        },
      ],
    });

    expect(release.version, '26.11.24.1513');
    expect(release.tag, 'v26.11.24.1513-alpha');
    expect(release.notes, 'новая версия');
    expect(release.downloadUrl, 'u');
  });

  test('falls back to the release page when there is no APK asset', () {
    final release = GithubUpdate.parseRelease({
      'tag_name': 'v26.11.24.1513',
      'html_url': 'page',
      'assets': [
        {
          'name': 'curie-v26.11.24.1513-arm64.apk',
          'browser_download_url': 'a64',
        },
      ],
    });
    expect(release.downloadUrl, 'page');

    final empty = GithubUpdate.parseRelease({
      'tag_name': 'v26.11.24.1513',
      'html_url': 'page',
    });
    expect(empty.downloadUrl, 'page');
  });

  test('version comparison ignores the release suffix', () {
    expect(GithubUpdate.isNewer('26.11.24.1513', '26.11.24.1430'), isTrue);
    expect(GithubUpdate.isNewer('26.11.25.0900', '26.11.24.2359'), isTrue);
    expect(GithubUpdate.isNewer('26.11.24.1513', '26.11.24.1513'), isFalse);
    expect(GithubUpdate.isNewer('26.11.24.1430', '26.11.24.1513'), isFalse);
    expect(
      GithubUpdate.isNewer('26.11.24.1513-alpha', '26.11.24.1430'),
      isTrue,
    );
  });

  test('core version is read from generated release notes', () {
    final release = GithubUpdate.parseRelease({
      'tag_name': 'v26.11.25.0900-alpha',
      'html_url': 'page',
      'body': 'Xray-core: v26.11.9\nlibXray: v26.11.9',
    });
    expect(release.coreVersion, '26.11.9');
    expect(GithubUpdate.parseCoreVersion('без версии ядра'), isNull);
  });

  test('core versions are compared by parts', () {
    expect(GithubUpdate.isNewerCore('26.11.10', '26.11.9'), isTrue);
    expect(GithubUpdate.isNewerCore('26.12.1', '26.11.9'), isTrue);
    expect(GithubUpdate.isNewerCore('27.1.0', '26.11.9'), isTrue);
    expect(GithubUpdate.isNewerCore('v26.11.9', '26.11.9'), isFalse);
    expect(GithubUpdate.isNewerCore('26.11.8', '26.11.9'), isFalse);
  });
}
