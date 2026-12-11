import 'package:curie/src/models/app_state.dart';
import 'package:curie/src/models/profile.dart';
import 'package:curie/src/models/settings.dart';
import 'package:curie/src/models/subscription.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('routing mode has a stable wire name for the platform channel', () {
    expect(RoutingMode.all.wireName, 'all');
    expect(RoutingMode.onlySelected.wireName, 'only');
    expect(RoutingMode.bypassSelected.wireName, 'bypass');
    expect(RoutingMode.fromName('only'), RoutingMode.onlySelected);
    expect(RoutingMode.fromName(null), RoutingMode.all);
  });

  test(
    'experimental Rust core is off by default and survives a round trip',
    () {
      expect(const Settings().useRustCore, isFalse);
      expect(Settings.fromJson({'tunnelMode': 'tun'}).useRustCore, isFalse);

      const enabled = Settings(
        tunnelMode: TunnelMode.tunProxy,
        useRustCore: true,
      );
      final restored = Settings.fromJson(enabled.toJson());
      expect(restored.useRustCore, isTrue);
      expect(restored.tunnelMode, TunnelMode.tunProxy);
      expect(restored.copyWith(useRustCore: false).useRustCore, isFalse);
    },
  );

  test('DNS comes from the subscription by default', () {
    const settings = Settings();
    expect(settings.dnsUsePanel, isTrue);
    expect(settings.dns, '8.8.8.8', reason: 'адрес на случай пустой подписки');
  });

  test('old DNS default migrates once, a custom address is kept', () {
    final oldDefault = Settings.fromJson({
      'dns': '77.88.8.8',
      'dnsUsePanel': false,
    });
    expect(oldDefault.dnsUsePanel, isTrue);

    final legacy = Settings.fromJson({'dns': '1.1.1.1', 'dnsUsePanel': false});
    expect(legacy.dns, '8.8.8.8');
    expect(legacy.dnsUsePanel, isTrue);

    final custom = Settings.fromJson({'dns': '9.9.9.9', 'dnsUsePanel': false});
    expect(custom.dns, '9.9.9.9');
    expect(custom.dnsUsePanel, isFalse);

    // После миграции ручной выбор фиксированного адреса не перетирается.
    final manual = Settings.fromJson(
      Settings(dns: '9.9.9.9', dnsUsePanel: false).toJson(),
    );
    expect(manual.dnsUsePanel, isFalse);
  });

  test('selected apps depend on the mode', () {
    const settings = Settings(
      routingMode: RoutingMode.onlySelected,
      allowedApps: ['a', 'b'],
      bypassedApps: ['c'],
    );
    expect(settings.selectedApps, ['a', 'b']);
    expect(
      settings.copyWith(routingMode: RoutingMode.bypassSelected).selectedApps,
      ['c'],
    );
  });

  test('app groups, DNS profiles and rule lists survive storage', () {
    const settings = Settings(
      appGroups: [
        AppGroup(id: 'g1', name: 'Banks', packages: ['ru.bank.app']),
        AppGroup(id: 'g2', name: 'Work'),
      ],
      dnsProfiles: [
        DnsProfile(id: 'd1', name: 'Cloudflare', address: '1.1.1.1'),
      ],
      activeDnsProfileId: 'd1',
      directDomains: ['example.com', ' *.foo.ru '],
      proxyDomains: ['bar.com'],
      directDomainsPromptShown: true,
      geoDirectRules: ['geoip:ru'],
      geoProxyRules: ['geosite:google'],
    );
    final restored = Settings.fromJson(settings.toJson());

    expect(restored.appGroups, hasLength(2));
    expect(restored.appGroups.first.name, 'Banks');
    expect(restored.appGroups.first.packages, ['ru.bank.app']);
    expect(restored.dnsProfiles.single.address, '1.1.1.1');
    expect(restored.activeDnsProfile?.name, 'Cloudflare');
    expect(restored.directDomains, ['example.com', '*.foo.ru']);
    expect(restored.proxyDomains, ['bar.com']);
    expect(restored.directDomainsPromptShown, isTrue);
    expect(restored.geoDirectRules, ['geoip:ru']);
    expect(restored.geoProxyRules, ['geosite:google']);
  });

  test('clearing the active DNS profile leaves the address in place', () {
    const settings = Settings(
      dns: '1.1.1.1',
      dnsUsePanel: false,
      dnsProfiles: [
        DnsProfile(id: 'd1', name: 'Cloudflare', address: '1.1.1.1'),
      ],
      activeDnsProfileId: 'd1',
    );
    final cleared = settings.copyWith(clearActiveDnsProfile: true);
    expect(cleared.activeDnsProfile, isNull);
    expect(cleared.dns, '1.1.1.1');
  });

  test('settings survive a storage round trip', () {
    const settings = Settings(
      routingMode: RoutingMode.bypassSelected,
      bypassedApps: ['ru.bank.app'],
      dns: '9.9.9.9',
      bypassLan: false,
      mtu: 1400,
    );
    final restored = Settings.fromJson(settings.toJson());

    expect(restored.routingMode, settings.routingMode);
    expect(restored.bypassedApps, settings.bypassedApps);
    expect(restored.dns, '9.9.9.9');
    expect(restored.bypassLan, isFalse);
    expect(restored.mtu, 1400);
  });

  test('new scheduler and log settings survive a storage round trip', () {
    const settings = Settings(
      subscriptionUpdateHours: 6,
      subscriptionUpdateHoursCustom: true,
      autoConnectOnLaunch: true,
      xrayLogEnabled: false,
      xrayLogLevel: XrayLogLevel.error,
      xrayLogRetentionHours: 72,
      lastNotifiedCoreVersion: '26.11.9',
    );
    final restored = Settings.fromJson(settings.toJson());

    expect(restored.subscriptionUpdateHours, 6);
    expect(restored.subscriptionUpdateHoursCustom, isTrue);
    expect(restored.autoConnectOnLaunch, isTrue);
    expect(restored.xrayLogEnabled, isFalse);
    expect(restored.xrayLogLevel, XrayLogLevel.error);
    expect(restored.xrayLogRetentionHours, 72);
    expect(restored.lastNotifiedCoreVersion, '26.11.9');
  });

  test('auto-connect is off by default and survives a round trip', () {
    expect(const Settings().autoConnectOnLaunch, isFalse);
    final restored = Settings.fromJson({'autoConnectOnLaunch': true});
    expect(restored.autoConnectOnLaunch, isTrue);
  });

  test('manual hours are clamped to a sane range', () {
    final low = Settings.fromJson({
      'subscriptionUpdateHours': 0,
      'xrayLogRetentionHours': 0,
    });
    expect(low.subscriptionUpdateHours, Settings.minSubscriptionUpdateHours);
    expect(low.xrayLogRetentionHours, Settings.minLogRetentionHours);

    final high = Settings.fromJson({
      'subscriptionUpdateHours': 9999,
      'xrayLogRetentionHours': 9999,
    });
    expect(high.subscriptionUpdateHours, Settings.maxSubscriptionUpdateHours);
    expect(high.xrayLogRetentionHours, Settings.maxLogRetentionHours);
  });

  test('ping mode survives storage and old ICMP migrates to TCP', () {
    expect(PingMode.fromName('icmp'), PingMode.tcp);
    expect(PingMode.fromName('tcp'), PingMode.tcp);
    expect(PingMode.fromName('http'), PingMode.proxy);
    expect(PingMode.fromName(null), PingMode.tcp);
    expect(const Settings().pingMode, PingMode.tcp);

    final restored = Settings.fromJson(
      const Settings(pingMode: PingMode.tcp).toJson(),
    );
    expect(restored.pingMode, PingMode.tcp);
  });

  test('selected node falls back when the subscription loses it', () {
    const node = Profile(link: 'vless://a', name: 'A');
    const other = Profile(link: 'vless://b', name: 'B');
    final state = AppState(
      subscriptions: [
        Subscription(
          url: 'https://panel/sub',
          title: 'Panel',
          nodes: [node, other],
        ),
      ],
      selectedId: node.id,
    );
    expect(state.selected!.id, node.id);

    final updated = AppState(
      subscriptions: [
        Subscription(url: 'https://panel/sub', title: 'Panel', nodes: [other]),
      ],
      selectedId: node.id,
    );
    expect(updated.selected!.id, other.id);
  });

  test('state survives a storage round trip', () {
    const state = AppState(
      profiles: [Profile(link: 'vless://x', name: 'X')],
      selectedId: 'vless://x',
    );
    final restored = AppState.fromJson(state.toJson());

    expect(restored.profiles.single.name, 'X');
    expect(restored.selectedId, 'vless://x');
    expect(restored.settings.routingMode, RoutingMode.all);
  });
}
