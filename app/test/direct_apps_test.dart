import 'package:curie/src/config/direct_apps.dart';
import 'package:curie/src/l10n/app_localizations.dart';
import 'package:curie/src/models/app_info.dart';
import 'package:curie/src/models/settings.dart';
import 'package:curie/src/services/direct_apps.dart';
import 'package:curie/src/widgets/direct_apps_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('the built-in list has no duplicates', () {
    expect(
      defaultDirectApps.toSet().length,
      defaultDirectApps.length,
      reason: 'в списке есть повторяющиеся пакеты',
    );
  });

  test('every entry looks like an Android package name', () {
    final pattern = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z0-9_]+)+$');
    final bad = defaultDirectApps
        .where((package) => !pattern.hasMatch(package))
        .toList();
    expect(bad, isEmpty, reason: 'не похоже на пакет: $bad');
  });

  test('the list covers the apps from the request', () {
    for (final package in [
      'ru.sberbankmobile',
      'ru.alfabank.mobile.android',
      'ru.rzd.pass',
      'ru.pyaterochka.app.browser',
      'com.wildberries.ru',
      'ru.vk.store',
      'ru.oneme.app',
      'ru.gosuslugi.goskey',
      'ru.plus.bookmate',
      'ru.sportmaster.app',
    ]) {
      expect(defaultDirectApps, contains(package));
    }
    expect(defaultDirectApps.length, greaterThan(50));
  });

  test('any Yandex package is a direct candidate', () {
    // Метро, Карты и будущие приложения подхватываются по ID без правки списка.
    expect(DirectApps.isDirectCandidate('ru.yandex.metro'), isTrue);
    expect(DirectApps.isDirectCandidate('com.yandex.metro'), isTrue);
    expect(DirectApps.isDirectCandidate('ru.yandex.something.new'), isTrue);
    expect(DirectApps.isDirectCandidate('ru.yandex.taxi'), isTrue);
    // Обычные приложения не попадают под правило.
    expect(DirectApps.isDirectCandidate('com.whatsapp'), isFalse);
    expect(DirectApps.isDirectCandidate('ru.sportmaster.app'), isTrue);
  });

  test('the same app is not listed under two package names', () {
    // Яндекс Маркет живёт в ru.beru.android; старый ru.yandex.market убран,
    // иначе одно приложение попало бы в список дважды.
    expect(defaultDirectApps, isNot(contains('ru.yandex.market')));
    // Дзен — только ru.zen.android.
    expect(defaultDirectApps, isNot(contains('ru.yandex.zen')));
    expect(
      defaultDirectApps.where((package) => package == 'ru.vk.store').length,
      1,
    );
  });

  test('merge adds new packages, keeps old ones and sorts', () {
    expect(DirectApps.merge(['b', 'a'], ['c', 'a']), ['a', 'b', 'c']);
    expect(DirectApps.merge(const [], ['z']), ['z']);
    expect(DirectApps.merge(['a'], const []), ['a']);
  });

  test('the prompt is offered only on a fresh, unconfigured install', () {
    expect(DirectApps.shouldPrompt(const Settings()), isTrue);

    expect(
      DirectApps.shouldPrompt(const Settings(directAppsPromptShown: true)),
      isFalse,
    );
    expect(
      DirectApps.shouldPrompt(
        const Settings(routingMode: RoutingMode.onlySelected),
      ),
      isFalse,
    );
    expect(
      DirectApps.shouldPrompt(
        const Settings(
          routingMode: RoutingMode.bypassSelected,
          bypassedApps: ['ru.sberbankmobile'],
        ),
      ),
      isFalse,
      reason: 'у пользователя уже настроен обход',
    );
  });

  test('settings remember the prompt and the launch refresh', () {
    expect(const Settings().directAppsPromptShown, isFalse);
    expect(const Settings().refreshSubscriptionsOnLaunch, isTrue);

    final restored = Settings.fromJson(
      const Settings(
        directAppsPromptShown: true,
        refreshSubscriptionsOnLaunch: false,
      ).toJson(),
    );
    expect(restored.directAppsPromptShown, isTrue);
    expect(restored.refreshSubscriptionsOnLaunch, isFalse);
  });

  testWidgets('the offer lists the found apps and explains the choice', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDirectAppsDialog(
              context,
              apps: const [
                AppInfo(packageName: 'ru.sberbankmobile', label: 'Сбербанк'),
                AppInfo(packageName: 'ru.rzd.pass', label: 'РЖД Пассажирам'),
              ],
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Send Russian apps directly'), findsOneWidget);
    expect(find.textContaining('Found apps on this device: 2'), findsOneWidget);
    expect(find.text('Сбербанк'), findsOneWidget);
    expect(find.text('РЖД Пассажирам'), findsOneWidget);
    expect(find.text('Enable'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
  });
}
