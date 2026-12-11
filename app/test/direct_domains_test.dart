import 'dart:convert';

import 'package:curie/src/config/direct_domains.dart';
import 'package:curie/src/l10n/app_localizations.dart';
import 'package:curie/src/models/app_state.dart';
import 'package:curie/src/models/settings.dart';
import 'package:curie/src/services/direct_domains.dart';
import 'package:curie/src/services/store.dart';
import 'package:curie/src/services/vault.dart';
import 'package:curie/src/services/xray_config.dart';
import 'package:curie/src/widgets/direct_domains_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Хранилище в памяти: изменения состояния доходят до «диска» без Keystore.
class _MemoryVault extends Vault {
  Map<String, dynamic> saved = const {};

  @override
  Future<Map<String, dynamic>> read() async => saved;

  @override
  Future<void> write(Map<String, dynamic> data) async => saved = data;
}

void main() {
  tearDown(() {
    Store.instance = Store(vault: _MemoryVault());
    Store.instance.state.value = const AppState();
  });

  test('the preset has no duplicate rules', () {
    expect(
      russianDirectDomains.toSet().length,
      russianDirectDomains.length,
      reason: 'в пресете есть повторяющиеся правила',
    );
  });

  test('every preset rule is a valid domain rule', () {
    final broken = russianDirectDomains
        .where((rule) => normalizeDomainRule(rule) == null)
        .toList();
    expect(broken, isEmpty, reason: 'ядро такое правило не примет: $broken');

    // Уже готовые matcher'ы должны дойти до конфига без изменений.
    final matchers = russianDirectDomains.where((rule) => rule.contains(':'));
    for (final rule in matchers) {
      expect(normalizeDomainRule(rule), rule);
    }
  });

  test('the preset covers the services from the request', () {
    for (final rule in [
      'domain:gosuslugi.ru',
      'full:gu-st.ru',
      'full:login.mos.ru',
      'domain:vk.com',
      'domain:yandex',
      'domain:wildberries.ru',
      'full:avito.ru',
      'domain:ozon.ru',
      'domain:nalog.gov.ru',
      'domain:2gis.ru',
      'domain:rzd.ru',
      'domain:hh.ru',
      'domain:mos.ru',
      'full:esmdtpep.vtb.ru',
    ]) {
      expect(russianDirectDomains, contains(rule));
    }
    expect(russianDirectDomains.length, greaterThan(600));
  });

  test('missing skips the rules the user already added', () {
    final missing = DirectDomains.missing(
      const Settings(directDomains: ['mos.ru', 'full:avito.ru']),
    );

    expect(missing, isNot(contains('domain:mos.ru')));
    expect(missing, isNot(contains('full:avito.ru')));
    // `full:` и `domain:` — разные matcher'ы, их нельзя считать дублем.
    expect(missing, contains('full:mos.ru'));
    expect(missing.length, lessThan(russianDirectDomains.length));
  });

  test('missing is empty when the whole preset is already in place', () {
    final settings = const Settings().copyWith(
      directDomains: DirectDomains.preset,
    );
    expect(DirectDomains.missing(settings), isEmpty);
  });

  test('the prompt is offered once on a clean install', () {
    expect(DirectDomains.shouldPrompt(const Settings()), isTrue);
    expect(
      DirectDomains.shouldPrompt(
        const Settings(directDomainsPromptShown: true),
      ),
      isFalse,
    );
    expect(
      DirectDomains.shouldPrompt(const Settings(directDomains: ['mos.ru'])),
      isFalse,
      reason: 'пользователь уже настраивал домены сам',
    );
  });

  test('applying the preset adds the rules once and keeps the mode', () async {
    final vault = _MemoryVault();
    Store.instance = Store(vault: vault);

    final added = await DirectDomains.apply();
    expect(added, russianDirectDomains.length);

    final settings = Store.instance.state.value.settings;
    expect(
      settings.directDomains.toSet(),
      normalizeDomainRules(russianDirectDomains).toSet(),
      reason: 'правила сохраняются в нормализованном виде',
    );
    expect(settings.directDomainsPromptShown, isTrue);
    expect(settings.routingMode, RoutingMode.all);
    expect(vault.saved, isNotEmpty, reason: 'состояние записано на диск');

    final again = await DirectDomains.apply();
    expect(again, 0, reason: 'повторное добавление ничего не дублирует');
  });

  test('dismissing the dialog is remembered', () async {
    final vault = _MemoryVault();
    Store.instance = Store(vault: vault);

    await DirectDomains.dismiss();

    final settings = Store.instance.state.value.settings;
    expect(settings.directDomainsPromptShown, isTrue);
    expect(settings.directDomains, isEmpty);
  });

  test('the preset becomes a direct rule before the panel rules', () {
    final json = buildXrayConfig(
      outbounds: const [
        {'tag': 'proxy', 'protocol': 'vless', 'settings': {}},
      ],
      settings: const Settings(
        directDomains: russianDirectDomains,
      ).copyWith(proxyDomains: ['blocked.example']),
      base: const {
        'routing': {
          'rules': [
            {
              'type': 'field',
              'domain': ['blocked.example'],
              'outboundTag': 'proxy',
            },
          ],
        },
      },
    );
    final config = jsonDecode(json) as Map<String, dynamic>;
    final rules = ((config['routing'] as Map)['rules'] as List)
        .cast<Map<String, dynamic>>();

    final direct = rules.firstWhere((rule) => rule['outboundTag'] == 'direct');
    final domains = (direct['domain'] as List).cast<String>();
    expect(domains, contains('domain:gosuslugi.ru'));
    expect(domains, contains('full:gu-st.ru'));
    expect(domains, contains('domain:yandex'));
    expect(rules.indexOf(direct), lessThan(rules.length - 1));
    expect(
      rules.last['outboundTag'],
      'proxy',
      reason: 'правила панели остаются после пользовательских',
    );
  });

  testWidgets('the dialog explains the choice and previews the domains', (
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
            onPressed: () => showDirectDomainsPresetDialog(context),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Send Russian services directly'), findsOneWidget);
    expect(
      find.textContaining('${russianDirectDomains.length} domain rules'),
      findsOneWidget,
    );
    // Предпросмотр показывает домены без матчеров, чтобы список был читаемым.
    expect(find.text('gosuslugi.ru'), findsOneWidget);
    expect(find.text('vk.com'), findsOneWidget);
    expect(find.text('Add rules'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
  });
}
