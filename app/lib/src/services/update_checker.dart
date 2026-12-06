import '../generated/core_info.dart';
import 'app_log.dart';
import 'store.dart';
import 'update.dart';
import 'update_notifier.dart';
import 'vpn.dart';

enum UpdateCheckResult { skipped, upToDate, available, error }

/// Раз в сутки проверяет GitHub в фоне.
///
/// Пользователю показываем только смену ядра Xray — один диалог на версию.
/// Новые версии самого приложения не баннерим: они не должны мешать запуску.
class UpdateChecker {
  static const Duration _daily = Duration(hours: 24);

  static Future<UpdateCheckResult> check({
    bool force = false,
    bool showCoreDialog = false,
  }) async {
    final settings = Store.instance.state.value.settings;
    final now = DateTime.now();
    final last = settings.lastUpdateCheckAt;
    if (!force && last != null && now.difference(last) < _daily) {
      return UpdateCheckResult.skipped;
    }

    try {
      final release = await GithubUpdate.fetchLatest(
        proxyPort: Vpn.tunnelProxyPort,
      );
      if (release == null || release.version.isEmpty) {
        return UpdateCheckResult.error;
      }

      final coreUpdated =
          release.coreVersion != null &&
          GithubUpdate.isNewerCore(release.coreVersion!, libXrayVersion);
      final firstCoreNotice =
          coreUpdated &&
          settings.lastNotifiedCoreVersion != release.coreVersion;

      await Store.instance.update(
        (state) => state.copyWith(
          settings: state.settings.copyWith(
            lastUpdateCheckAt: now,
            lastNotifiedCoreVersion: firstCoreNotice
                ? release.coreVersion
                : null,
          ),
        ),
      );

      if (!coreUpdated) {
        UpdateNotifier.clear();
        AppLog.add(
          'update',
          'ядро актуально: $libXrayVersion '
              '(последний релиз ${release.version})',
        );
        return UpdateCheckResult.upToDate;
      }

      AppLog.add(
        'update',
        'доступно обновление Xray ${release.coreVersion} '
            '(релиз ${release.version})',
      );
      UpdateNotifier.publish(
        UpdateNotice(release, coreUpdated: true),
        showCoreDialog: showCoreDialog && firstCoreNotice,
      );
      return UpdateCheckResult.available;
    } on Object catch (e) {
      AppLog.add('update', 'ошибка проверки: $e');
      return UpdateCheckResult.error;
    }
  }
}
