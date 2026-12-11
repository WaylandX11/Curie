import 'package:curie/src/generated/build_info.dart';
import 'package:curie/src/generated/core_info.dart';
import 'package:curie/src/models/app_state.dart';
import 'package:curie/src/services/store.dart';
import 'package:curie/src/services/update.dart';
import 'package:curie/src/services/update_checker.dart';
import 'package:curie/src/services/update_notifier.dart';
import 'package:curie/src/services/vault.dart';
import 'package:flutter_test/flutter_test.dart';

/// Хранилище в памяти: настройки доходят до «диска» без Keystore.
class _MemoryVault extends Vault {
  @override
  Future<Map<String, dynamic>> read() async => const {};

  @override
  Future<void> write(Map<String, dynamic> data) async {}
}

GithubRelease _releaseAt(String version, {String? core}) => GithubRelease(
  version: version,
  tag: 'v$version-alpha',
  htmlUrl: 'page',
  notes: '',
  downloadUrl: 'apk',
  coreVersion: core,
);

Future<GithubRelease?> Function({int proxyPort}) _serves(
  GithubRelease release,
) => ({int proxyPort = 0}) async => release;

const _release = GithubRelease(
  version: '26.12.06.1458',
  tag: 'v26.12.06.1458-alpha',
  htmlUrl: 'page',
  notes: 'Xray-core: v26.12.1',
  downloadUrl: 'apk',
  coreVersion: '26.12.1',
);

void main() {
  setUp(() {
    Store.instance = Store(vault: _MemoryVault());
    Store.instance.state.value = const AppState();
    UpdateNotifier.clear();
  });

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

  test('an app update is published for a manual check', () {
    UpdateNotifier.publish(
      const UpdateNotice(_release, appUpdated: true),
      showCoreDialog: true,
    );

    expect(UpdateNotifier.available.value?.appUpdated, isTrue);
    expect(
      UpdateNotifier.coreDialog.value,
      isNull,
      reason: 'без нового ядра фоновый диалог не открывается',
    );
  });

  test('manual check reports an app update while the core is current', () async {
    final result = await UpdateChecker.check(
      force: true,
      includeApp: true,
      fetch: _serves(_releaseAt('99.99.99.9999', core: libXrayVersion)),
    );

    expect(result, UpdateCheckResult.available);
    expect(UpdateNotifier.available.value?.release.version, '99.99.99.9999');
    expect(UpdateNotifier.available.value?.appUpdated, isTrue);
    expect(
      UpdateNotifier.available.value?.coreUpdated,
      isFalse,
      reason: 'ядро в релизе то же, что установлено',
    );
    expect(
      Store.instance.state.value.settings.lastUpdateCheckAt,
      isNotNull,
      reason: 'время проверки сохраняется, чтобы фон не повторял её сразу',
    );
  });

  test('the daily background check stays quiet about an app-only release', () async {
    final result = await UpdateChecker.check(
      force: true,
      fetch: _serves(_releaseAt('99.99.99.9999', core: libXrayVersion)),
    );

    expect(result, UpdateCheckResult.upToDate);
    expect(UpdateNotifier.available.value, isNull);
  });

  test('a release with the same version and core shows nothing', () async {
    final result = await UpdateChecker.check(
      force: true,
      includeApp: true,
      fetch: _serves(_releaseAt(buildStamp, core: libXrayVersion)),
    );

    expect(result, UpdateCheckResult.upToDate);
    expect(UpdateNotifier.available.value, isNull);
  });

  test('a new core still opens the background dialog', () async {
    final result = await UpdateChecker.check(
      force: true,
      showCoreDialog: true,
      fetch: _serves(_releaseAt('99.99.99.9999', core: '99.1.1')),
    );

    expect(result, UpdateCheckResult.available);
    expect(UpdateNotifier.available.value?.coreUpdated, isTrue);
    expect(UpdateNotifier.coreDialog.value, isNotNull);
  });
}
