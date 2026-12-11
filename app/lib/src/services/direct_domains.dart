import 'package:material_ui/material_ui.dart';

import '../config/direct_domains.dart';
import '../models/settings.dart';
import 'app_log.dart';
import 'store.dart';
import 'xray_config.dart';

/// Пресет «российские сервисы напрямую».
///
/// При работе с белыми списками панель пускает через прокси только разрешённые
/// домены, а банки, госуслуги и магазины надёжнее открывать с российского IP.
/// Пресет кладёт готовые правила в «Домены: напрямую»; предлагаем его один раз
/// на чистой установке, как и обход российских приложений.
class DirectDomains {
  /// Сигнал главному экрану показать диалог.
  static final ValueNotifier<bool> prompt = ValueNotifier(false);

  /// Что именно предложим добавить.
  static final ValueNotifier<List<String>> pending = ValueNotifier(const []);

  /// Готовые правила в нотации Xray (`domain:` — по вхождению, `full:` — точно).
  static const List<String> preset = russianDirectDomains;

  /// Пара узнаваемых доменов для предпросмотра в диалоге: весь список из
  /// восьми сотен строк читать не нужно.
  static const List<String> _previewRules = [
    'domain:gosuslugi.ru',
    'full:mos.ru',
    'domain:nalog.gov.ru',
    'domain:vk.com',
    'domain:ok.ru',
    'domain:yandex',
    'domain:wildberries.ru',
    'domain:avito.ru',
    'domain:ozon.ru',
    'domain:rt.ru',
    'domain:2gis.ru',
    'domain:rzd.ru',
  ];

  /// Имена без matcher'а — так предпросмотр читается как список сайтов.
  static List<String> get preview => [
    for (final rule in _previewRules) rule.substring(rule.indexOf(':') + 1),
  ];

  /// Правила пресета, которых ещё нет в настройках.
  static List<String> missing(Settings settings) {
    final existing = normalizeDomainRules(settings.directDomains).toSet();
    return [
      for (final rule in normalizeDomainRules(preset))
        if (!existing.contains(rule)) rule,
    ];
  }

  /// Спрашивать имеет смысл один раз и только у чистой установки: свои правила
  /// пользователя не смешиваем с пресетом без его согласия.
  static bool shouldPrompt(Settings settings) =>
      !settings.directDomainsPromptShown && settings.directDomains.isEmpty;

  /// Новые настройки с добавленными правилами. Сортировка делает результат
  /// стабильным: повторное согласие ничего не дублирует и не переставляет.
  static Settings withPreset(Settings settings, {Iterable<String>? rules}) =>
      settings.copyWith(
        directDomains: merge(settings.directDomains, rules ?? preset),
        directDomainsPromptShown: true,
      );

  static List<String> merge(Iterable<String> existing, Iterable<String> added) {
    final rules = <String>{
      ...normalizeDomainRules(existing),
      ...normalizeDomainRules(added),
    }.toList()..sort();
    return rules;
  }

  /// Поднимаем флаг, если диалог ещё имеет смысл показывать.
  static Future<void> maybePrompt() async {
    if (!shouldPrompt(Store.instance.state.value.settings)) return;
    pending.value = preset;
    prompt.value = true;
  }

  /// Добавляет правила и запоминает, что предложение больше не нужно.
  /// Возвращает число реально новых правил.
  static Future<int> apply({Iterable<String>? rules}) async {
    final normalized = normalizeDomainRules(rules ?? preset);
    final before = normalizeDomainRules(
      Store.instance.state.value.settings.directDomains,
    ).toSet();
    final added = normalized.where((rule) => !before.contains(rule)).length;

    await Store.instance.update(
      (state) => state.copyWith(
        settings: withPreset(state.settings, rules: normalized),
      ),
    );
    AppLog.add('routing', 'пресет «российские сервисы»: правил $added');
    pending.value = const [];
    return added;
  }

  /// Отказ запоминаем, чтобы не спрашивать каждый запуск.
  static Future<void> dismiss() async {
    await Store.instance.update(
      (state) => state.copyWith(
        settings: state.settings.copyWith(directDomainsPromptShown: true),
      ),
    );
    AppLog.add('routing', 'пресет «российские сервисы» отклонён');
    pending.value = const [];
  }

  static void dismissPrompt() => prompt.value = false;
}
