import '../generated/build_info.dart';
import '../generated/core_info.dart';
import 'app_log.dart';
import 'store.dart';
import 'update.dart';
import 'update_notifier.dart';
import 'vpn.dart';

enum UpdateCheckResult { skipped, upToDate, available, error }

/// Раз в сутки проверяет GitHub в фоне.
///
/// Фоновая проверка сообщает только о смене ядра Xray — баннеры новых версий
/// приложения не должны мешать запуску. Версию самого приложения проверяем
/// по явному запросу (`includeApp`), когда пользователь открыл «О приложении»:
/// иначе новая сборка Curie оставалась бы незамеченной, если ядро в ней то же.
class UpdateChecker {
  static const Duration _daily = Duration(hours: 24);

  static Future<UpdateCheckResult> check({
    bool force = false,
    bool showCoreDialog = false,
    bool includeApp = false,
    Future<GithubRelease?> Function({int proxyPort})? fetch,
  }) async {
    final settings = Store.instance.state.value.settings;
    final now = DateTime.now();
    final last = settings.lastUpdateCheckAt;
    if (!force && last != null && now.difference(last) < _daily) {
      return UpdateCheckResult.skipped;
    }

    try {
      final release = await (fetch ?? GithubUpdate.fetchLatest)(
        proxyPort: Vpn.tunnelProxyPort,
      );
      if (release == null || release.version.isEmpty) {
        return UpdateCheckResult.error;
      }

      final appUpdated = GithubUpdate.isNewer(release.version, buildStamp);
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

      // Фоновую проверку версия приложения не интересует: о ней сообщаем
      // только тогда, когда пользователь сам попросил проверить обновления.
      final appNotice = includeApp && appUpdated;
      if (!coreUpdated && !appNotice) {
        UpdateNotifier.clear();
        AppLog.add(
          'update',
          'обновлений нет: приложение $buildStamp, '
              'ядро $libXrayVersion (релиз ${release.version})',
        );
        return UpdateCheckResult.upToDate;
      }

      if (appNotice) {
        AppLog.add(
          'update',
          'доступна версия приложения ${release.version} '
              '(установлена $buildStamp)',
        );
      }
      if (coreUpdated) {
        AppLog.add(
          'update',
          'доступно обновление Xray ${release.coreVersion} '
              '(релиз ${release.version})',
        );
      }
      UpdateNotifier.publish(
        UpdateNotice(
          release,
          coreUpdated: coreUpdated,
          appUpdated: appNotice,
        ),
        showCoreDialog: showCoreDialog && firstCoreNotice,
      );
      return UpdateCheckResult.available;
    } on Object catch (e) {
      AppLog.add('update', 'ошибка проверки: $e');
      return UpdateCheckResult.error;
    }
  }
}
