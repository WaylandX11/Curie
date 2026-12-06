import 'package:material_ui/material_ui.dart';

import '../config/direct_apps.dart';
import '../models/app_info.dart';
import '../models/settings.dart';
import 'app_log.dart';
import 'apps.dart';
import 'store.dart';

/// Приложения, которым предлагаем ходить напрямую, мимо туннеля.
///
/// При первом запуске сверяем встроенный список с установленными пакетами и
/// показываем диалог. Согласие включает режим «выбранные идут напрямую» и
/// запоминает найденные пакеты, отказ больше не переспрашивается — вернуться
/// к предложению можно из раздела «Маршрутизация».
class DirectApps {
  /// Сигнал главному экрану показать диалог.
  static final ValueNotifier<bool> prompt = ValueNotifier(false);

  /// Что именно нашли на устройстве.
  static final ValueNotifier<List<AppInfo>> pending =
      ValueNotifier(const []);

  /// Пакет — кандидат на прямой доступ, если он в явном списке либо в его ID
  /// есть `yandex`: так новые приложения Яндекса (например, Метро) попадают
  /// в диалог без ручного обновления списка.
  static bool isDirectCandidate(String package) =>
      package.contains('yandex') || defaultDirectApps.contains(package);

  /// Установленные приложения из встроенного списка, по алфавиту.
  static Future<List<AppInfo>> installedMatches() async {
    if (!Apps.isSupported) return const [];
    final installed = await Apps.list();
    final found = installed.where((app) => isDirectCandidate(app.packageName)).toList();
    found.sort(
      (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
    );
    return found;
  }

  /// Спрашивать имеет смысл только на чистой установке: если пользователь уже
  /// выбрал приложения или другой режим, не перетираем его настройки.
  static bool shouldPrompt(Settings settings) =>
      !settings.directAppsPromptShown &&
      settings.routingMode == RoutingMode.all &&
      settings.bypassedApps.isEmpty;

  /// Один раз за запуск: если список установленных пересекается с нашим —
  /// поднимаем флаг. Если совпадений нет, спросим при следующем старте.
  static Future<void> maybePrompt() async {
    if (!Apps.isSupported) return;
    if (!shouldPrompt(Store.instance.state.value.settings)) return;
    final found = await installedMatches();
    if (found.isEmpty) return;
    pending.value = found;
    prompt.value = true;
  }

  /// Включаем обход: выбранные пакеты идут напрямую, остальные — через VPN.
  static Future<void> apply(Iterable<String> packages) async {
    final added = packages.toList()..sort();
    await Store.instance.update((state) {
      final settings = state.settings;
      return state.copyWith(
        settings: settings.copyWith(
          routingMode: RoutingMode.bypassSelected,
          bypassedApps: merge(settings.bypassedApps, added),
          directAppsPromptShown: true,
        ),
      );
    });
    AppLog.add('routing', 'напрямую: ${added.length} приложений');
    pending.value = const [];
  }

  /// Отказ запоминаем, чтобы не спрашивать каждый запуск.
  static Future<void> dismiss() async {
    await Store.instance.update(
      (state) => state.copyWith(
        settings: state.settings.copyWith(directAppsPromptShown: true),
      ),
    );
    AppLog.add('routing', 'предложение обхода отклонено');
    pending.value = const [];
  }

  static void dismissPrompt() => prompt.value = false;

  /// Объединение без повторов, отсортированное: порядок пакетов в состоянии
  /// стабилен, а повторное согласие ничего не дублирует.
  static List<String> merge(Iterable<String> existing, Iterable<String> added) =>
      <String>{...existing, ...added}.toList()..sort();
}
