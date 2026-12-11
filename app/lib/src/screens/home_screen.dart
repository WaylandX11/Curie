import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../generated/build_info.dart';
import '../l10n/app_localizations.dart';
import '../models/app_state.dart';
import '../models/profile.dart';
import '../models/settings.dart';
import '../models/subscription.dart';
import '../services/app_log.dart';
import '../services/connection.dart';
import '../services/connection_check.dart';
import '../services/core.dart';
import '../services/core_log.dart';
import '../services/country.dart';
import '../services/direct_apps.dart';
import '../services/direct_domains.dart';
import '../services/geo_assets.dart';
import '../services/ping.dart';
import '../services/store.dart';
import '../services/subscriptions.dart';
import '../services/theme_controller.dart';
import '../services/traffic.dart';
import '../services/update_notifier.dart';
import '../services/vpn.dart';
import '../services/xray.dart';
import '../services/xray_config.dart';
import '../theme.dart';
import '../widgets/add_sheet.dart';
import '../widgets/battery_dialog.dart';
import '../widgets/common.dart';
import '../widgets/direct_apps_dialog.dart';
import '../widgets/direct_domains_dialog.dart';
import '../widgets/profile_editor_sheet.dart';
import '../widgets/provider_card.dart';
import '../widgets/update_dialog.dart';
import 'log_screen.dart';
import 'server_picker_screen.dart';
import 'subscriptions_screen.dart';

/// Подпись настроек DNS: по её изменению переподключаем туннель, иначе
/// переключатели DNS сохраняются, но продолжает работать старый конфиг.
String _dnsOf(Settings settings) =>
    '${settings.dns}|${settings.dnsUsePanel}|${settings.dnsRoute.wireName}';

/// Одна группа узлов на главном экране: либо ручные ссылки, либо подписка.
class _HomeGroup {
  const _HomeGroup({
    required this.title,
    required this.profiles,
    this.subscription,
  });

  final String title;
  final List<Profile> profiles;
  final Subscription? subscription;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _busy = false;
  String _appVersion = '';
  String _coreVersion = '';
  bool _rustCore = rustCoreEnabled;
  VpnStatus _status = VpnStatus.disconnected;

  Timer? _ticker;
  Timer? _connectWatchdog;
  Duration _uptime = Duration.zero;
  bool _checking = false;
  CheckResult? _lastCheck;
  int _geoRestartSeen = 0;
  bool _restartingGeo = false;
  bool _autoConnectAttempted = false;
  String? _dnsSignature;
  bool _promptDialogOpen = false;

  @override
  void initState() {
    super.initState();
    _status = Vpn.status.value;
    final initialSettings = Store.instance.state.value.settings;
    _dnsSignature = _dnsOf(initialSettings);
    Vpn.status.addListener(_onStatus);
    UpdateNotifier.coreDialog.addListener(_onCoreDialog);
    GeoAssets.prompt.addListener(_onGeoPrompt);
    GeoAssets.restartRequested.addListener(_onGeoRestart);
    DirectApps.prompt.addListener(_onDirectPrompt);
    DirectDomains.prompt.addListener(_onDirectPrompt);
    Store.instance.state.addListener(_onSettingsChanged);
    _geoRestartSeen = GeoAssets.restartRequested.value;
    _loadVersions();
    _syncTimer();
    // Уведомления могли прийти до монтирования экрана — не теряем их.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onCoreDialog();
      _onGeoPrompt();
      _onGeoRestart();
      _onDirectPrompt();
      _maybeAutoConnect();
    });
  }

  @override
  void dispose() {
    Vpn.status.removeListener(_onStatus);
    UpdateNotifier.coreDialog.removeListener(_onCoreDialog);
    GeoAssets.prompt.removeListener(_onGeoPrompt);
    GeoAssets.restartRequested.removeListener(_onGeoRestart);
    DirectApps.prompt.removeListener(_onDirectPrompt);
    DirectDomains.prompt.removeListener(_onDirectPrompt);
    Store.instance.state.removeListener(_onSettingsChanged);
    _ticker?.cancel();
    _connectWatchdog?.cancel();
    super.dispose();
  }

  /// AAR может потерять колбэк запуска при подмене узла. Без таймера кнопка
  /// оставалась бы в «Подключение…» до перезапуска приложения.
  void _armConnectWatchdog() {
    _connectWatchdog?.cancel();
    _connectWatchdog = Timer(const Duration(seconds: 25), () {
      _connectWatchdog = null;
      AppLog.add('vpn', 'таймаут подключения: ядро не подтвердило запуск');
      unawaited(Vpn.disconnect());
      if (mounted) {
        showMessage(
          context,
          AppLocalizations.of(context).tr('connectionTimeout'),
        );
      }
    });
  }

  void _cancelConnectWatchdog() {
    _connectWatchdog?.cancel();
    _connectWatchdog = null;
  }

  void _onCoreDialog() {
    final notice = UpdateNotifier.coreDialog.value;
    if (notice == null || !mounted) return;
    UpdateNotifier.dismissDialog();
    showUpdateDialog(context, notice.release, coreUpdated: notice.coreUpdated);
  }

  void _onGeoPrompt() {
    if (!GeoAssets.prompt.value || !mounted) return;
    GeoAssets.dismissPrompt();
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.tr('geoAssetsNeededTitle')),
        content: Text(l10n.tr('geoAssetsNeededBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.tr('geoAssetsLater')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(_downloadGeoAssets());
            },
            child: Text(l10n.tr('geoAssetsDownloadAll')),
          ),
        ],
      ),
    );
  }

  /// Предложения прямого обхода: сначала приложения, потом домены российских
  /// сервисов. Окна показываем строго по одному — два диалога друг на друге
  /// читаются как сбой, а флаги могут прийти из планировщика одновременно.
  Future<void> _showDirectPrompts() async {
    if (_promptDialogOpen || !mounted) return;
    _promptDialogOpen = true;
    try {
      while (mounted) {
        if (DirectApps.prompt.value) {
          final apps = DirectApps.pending.value;
          DirectApps.dismissPrompt();
          if (apps.isNotEmpty) {
            await showDirectAppsDialog(context, apps: apps);
          }
          continue;
        }
        if (DirectDomains.prompt.value) {
          final domains = DirectDomains.pending.value;
          DirectDomains.dismissPrompt();
          if (domains.isNotEmpty) {
            await showDirectDomainsPresetDialog(context, domains: domains);
          }
          continue;
        }
        break;
      }
    } finally {
      _promptDialogOpen = false;
    }
  }

  /// Слушатель флагов обоих предложений.
  void _onDirectPrompt() => unawaited(_showDirectPrompts());

  Future<void> _downloadGeoAssets() async {
    final l10n = AppLocalizations.of(context);
    final errors = await GeoAssets.downloadAll(proxyPort: Vpn.tunnelProxyPort);
    if (!mounted) return;
    final failed = errors.entries
        .where((entry) => entry.value != null)
        .map((entry) => '${entry.key.fileName}: ${entry.value}')
        .toList();
    if (failed.isEmpty) {
      showMessage(context, l10n.tr('geoAssetsReady'));
    } else {
      showMessage(
        context,
        l10n.fmt('geoAssetsFailed', {
          'file': 'geoip.dat / geosite.dat',
          'error': failed.join('; '),
        }),
      );
    }
  }

  void _onGeoRestart() {
    final value = GeoAssets.restartRequested.value;
    if (value <= _geoRestartSeen) return;
    _geoRestartSeen = value;
    if (!mounted || _busy || _restartingGeo) return;
    final settings = Store.instance.state.value.settings;
    final profile = Store.instance.state.value.selected;
    if (!settings.geoAssetsRestartXray ||
        profile == null ||
        Vpn.status.value != VpnStatus.connected) {
      return;
    }
    _restartingGeo = true;
    unawaited(() async {
      try {
        await _connect(profile);
      } finally {
        _restartingGeo = false;
      }
    }());
  }

  void _onSettingsChanged() {
    final state = Store.instance.state.value;

    // Настройки DNS читаются только при подключении: без переподключения
    // переключатели «Из подписки» / «Свой» и «Через туннель» ничего не меняют.
    final dns = _dnsOf(state.settings);
    if (_dnsSignature != null && dns != _dnsSignature) {
      _dnsSignature = dns;
      if (!_busy &&
          Vpn.status.value == VpnStatus.connected &&
          state.selected != null) {
        unawaited(_connect(state.selected!));
      }
    } else {
      _dnsSignature = dns;
    }

    // Переключатель ядра меняется на экране настроек: подпись главного экрана
    // должна сразу показать версию выбранного ядра, а не старую с запроса при старте.
    final useRust = rustCoreEnabled;
    if (useRust == _rustCore) return;
    _rustCore = useRust;
    _loadVersions();
  }

  Future<void> _loadVersions() async {
    final version = await coreVersion();
    if (!mounted) return;
    setState(() {
      _appVersion = buildStamp;
      _coreVersion = version;
    });
  }

  void _onStatus() {
    if (!mounted) return;
    final next = Vpn.status.value;
    setState(() => _status = next);
    _syncTimer();
    if (next != VpnStatus.connecting && next != VpnStatus.disconnecting) {
      _cancelConnectWatchdog();
    }

    if (next == VpnStatus.error) {
      final message = Vpn.lastError.value ?? '';
      AppLog.add('vpn', 'ошибка: $message');
      _showError(message);
    }
  }

  void _syncTimer() {
    if (_status == VpnStatus.connected) {
      // Время старта приходит из сервиса: после возвращения в приложение
      // счётчик не должен начинаться заново.
      final started = Vpn.connectedAt.value ?? DateTime.now();
      _uptime = DateTime.now().difference(started);
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(
          () => _uptime = DateTime.now().difference(
            Vpn.connectedAt.value ?? started,
          ),
        );
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
      _uptime = Duration.zero;
    }
  }

  void _showError(String message) {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.tr('errorDetails')),
        content: SingleChildScrollView(
          child: SelectableText(
            message.isEmpty ? l10n.tr('statusError') : message,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => ClipboardCopy.copy(context, message),
            child: Text(l10n.tr('copyLog')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.tr('close')),
          ),
        ],
      ),
    );
  }

  /// Автоподключение работает только на холодном старте: если туннель уже
  /// поднят нативным сервисом или пользователь начал подключение вручную,
  /// ничего не делаем.
  void _maybeAutoConnect() {
    if (_autoConnectAttempted || !mounted) return;
    _autoConnectAttempted = true;
    final state = Store.instance.state.value;
    if (!state.settings.autoConnectOnLaunch) return;
    if (_busy || Vpn.status.value != VpnStatus.disconnected) return;
    final profile = state.selected;
    if (profile == null) return;
    unawaited(_connect(profile));
  }

  Future<void> _toggle() async {
    final l10n = AppLocalizations.of(context);
    final state = Store.instance.state.value;

    if (_status == VpnStatus.connecting || _status == VpnStatus.disconnecting) {
      return;
    }

    if (_status == VpnStatus.connected) {
      await Vpn.disconnect();
      return;
    }

    if (!Vpn.isSupported) {
      showMessage(context, l10n.tr('iosNotSupported'));
      return;
    }

    final profile = state.selected;
    if (profile == null) {
      await showAddSheet(context);
      return;
    }
    await _connect(profile);
  }

  Future<void> _connect(Profile profile) async {
    final l10n = AppLocalizations.of(context);
    final settings = Store.instance.state.value.settings;

    setState(() => _busy = true);
    _armConnectWatchdog();
    // Раньше здесь был системный диалог, который на ряде прошивок «соглашался»,
    // но не менял настройку. Теперь показываем понятную инструкцию один раз.
    unawaited(maybeExplainBatteryExemption(context));
    try {
      final outbounds = await outboundsFor(profile);
      final base = baseConfigOf(profile);
      // Один и тот же адрес уходит в Xray-конфиг и в нативный резолвер.
      // Явно выбранный сервер (включая 77.88.8.8) больше не подменяется.
      final effectiveDns = effectiveDnsAddress(settings, base?['dns']);
      AppLog.add(
        'vpn',
        'подключение: ${profile.name} (outbound: ${outbounds.length}, '
            'routing: ${base?['routing'] != null}, dns: $effectiveDns '
            '(${settings.dnsUsePanel ? 'из подписки' : 'свой'}, '
            '${settings.dnsRoute.wireName}))',
      );
      final ports = await const Xray().freePorts(2);
      final metricsPort = ports.isNotEmpty ? ports[0] : Traffic.defaultPort;
      final checkPort = ports.length > 1 ? ports[1] : metricsPort + 1;
      // Файл может быть ещё открыт старым ядром: чистим его только на старте
      // приложения, когда туннель гарантированно не работает.
      final logPath = await CoreLog.ensurePath();
      final geoAssetDir = await GeoAssets.assetDirectory();
      _lastCheck = null;
      final activeSettings = settings.copyWith(dns: effectiveDns);
      final config = buildXrayConfig(
        outbounds: outbounds,
        settings: activeSettings,
        base: base,
        metricsPort: metricsPort,
        checkPort: checkPort,
        logPath: logPath,
        geoAssetDir: geoAssetDir,
      );
      await Vpn.connect(
        config: activeSettings.useRustCore
            ? adaptConfigForRust(config)
            : config,
        settings: activeSettings,
        geoDir: geoAssetDir,
      );
    } on VpnException catch (e) {
      _cancelConnectWatchdog();
      AppLog.add('vpn', 'ошибка канала: ${e.code} ${e.message}');
      if (mounted) {
        showMessage(context, e.isDenied ? l10n.tr('vpnDenied') : e.message);
      }
    } catch (e, stack) {
      _cancelConnectWatchdog();
      AppLog.add('vpn', 'ошибка ${e.runtimeType}: $e');
      AppLog.add('vpn', stack.toString().split('\n').take(3).join(' | '));
      if (mounted) _showError('${e.runtimeType}: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _select(Profile profile) async {
    // Плитки узлов остаются нажимаемыми во время подключения — не даём
    // вторая команда переподключения встать в очередь к первой.
    if (_busy) return;
    await Store.instance.update(
      (state) => state.copyWith(selectedId: profile.id),
    );
    // Как в привычных клиентах: выбор другого узла во время работы переподключает.
    if (Vpn.status.value == VpnStatus.connected) {
      await _connect(profile);
    }
  }

  Future<void> _refresh(Subscription subscription) async {
    final l10n = AppLocalizations.of(context);
    final failure = await Subscriptions.refresh(subscription);
    if (!mounted) return;
    if (failure == null) {
      showMessage(context, l10n.tr('subscriptionUpdated'));
      return;
    }
    showMessage(
      context,
      l10n.fmt('subscriptionFailed', {
        'error': subscriptionErrorText(l10n, failure.code, failure.detail),
      }),
    );
  }

  Future<void> _ping(List<Profile> profiles) async {
    final settings = Store.instance.state.value.settings;
    await Ping.measure(profiles, settings);
  }

  Future<void> _editProfile(Profile profile) async {
    final updated = await showProfileEditor(context, profile);
    // id JSON-узла зависит от имени, поэтому при переименовании он меняется —
    // сравнивать его здесь нельзя, иначе правка молча потеряется.
    if (updated == null) return;
    await Store.instance.update((state) {
      if (profile.subscriptionUrl == null) {
        return state.copyWith(
          profiles: state.profiles
              .map((p) => p.id == profile.id ? updated : p)
              .toList(),
        );
      }
      final subscriptions = state.subscriptions.map((s) {
        if (s.url != profile.subscriptionUrl) return s;
        return s.copyWith(
          nodes: s.nodes.map((p) => p.id == profile.id ? updated : p).toList(),
          edits: {...s.edits, profile.id: updated.toJson()},
        );
      }).toList();
      return state.copyWith(subscriptions: subscriptions);
    });
    if (mounted) {
      showMessage(context, AppLocalizations.of(context).tr('saved'));
    }
  }

  Future<void> _check() async {
    final port = Vpn.tunnelProxyPort;
    if (_checking || port == 0) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _checking = true;
      _lastCheck = null;
    });
    try {
      final result = await const ConnectionCheck().run(port);
      if (!mounted) return;
      setState(() => _lastCheck = result);
      showMessage(
        context,
        result.ok
            ? l10n.fmt('checkOk', {'ms': result.ms ?? 0})
            : l10n.fmt('checkFail', {'error': result.error ?? '—'}),
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Curie',
              style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.4),
            ),
            Text(
              [
                if (_appVersion.isNotEmpty) 'v$_appVersion',
                if (_coreVersion.isNotEmpty) coreLabel(_coreVersion),
              ].join(' · '),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          // Переключатель вида: компактный (одна кнопка) или развёрнутый
          // список серверов прямо на главном. Выбор сохраняется в настройках.
          ValueListenableBuilder<AppState>(
            valueListenable: Store.instance.state,
            builder: (context, state, _) {
              final expanded = state.settings.homeLayout == HomeLayout.expanded;
              return IconButton(
                tooltip: expanded
                    ? l10n.tr('collapseServers')
                    : l10n.tr('expandServers'),
                icon: Icon(
                  expanded
                      ? Icons.unfold_less_rounded
                      : Icons.unfold_more_rounded,
                ),
                onPressed: () => unawaited(
                  Store.instance.update(
                    (s) => s.copyWith(
                      settings: s.settings.copyWith(
                        homeLayout: expanded
                            ? HomeLayout.compact
                            : HomeLayout.expanded,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          ValueListenableBuilder<AppTheme>(
            valueListenable: ThemeController.theme,
            builder: (context, selectedTheme, _) => IconButton(
              tooltip: l10n.tr('themeToggle'),
              icon: Icon(
                selectedTheme.brightness == Brightness.dark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
              ),
              onPressed: ThemeController.toggle,
            ),
          ),
          // «Проверить» живёт в шапке: ссылка может быть любой длины, а
          // кнопка посередине экрана больше не мешает компактной раскладке.
          IconButton(
            tooltip: l10n.tr('checkConnection'),
            icon: _checking
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.network_check_outlined),
            onPressed: _status == VpnStatus.connected && !_checking
                ? _check
                : null,
          ),
          IconButton(
            tooltip: l10n.tr('log'),
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const LogScreen())),
          ),
        ],
      ),
      body: SafeArea(
        child: ValueListenableBuilder<AppState>(
          valueListenable: Store.instance.state,
          builder: (context, state, _) {
            final selected = state.selected;
            final hasServers = state.allProfiles.isNotEmpty;
            final expanded = state.settings.homeLayout == HomeLayout.expanded;
            final groups = <_HomeGroup>[
              if (state.profiles.isNotEmpty)
                _HomeGroup(
                  title: l10n.tr('manualLinks'),
                  profiles: state.profiles,
                ),
              for (final s in state.subscriptions)
                _HomeGroup(title: s.title, profiles: s.nodes, subscription: s),
            ];
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                const SizedBox(height: 4),
                Center(child: _connectButton(l10n, theme)),
                const SizedBox(height: 8),
                Center(child: _statusLabel(l10n, theme)),
                const SizedBox(height: 16),
                if (expanded)
                  ..._expandedServers(l10n, theme, state, groups)
                else if (hasServers)
                  _currentServerCard(l10n, theme, state, selected)
                else
                  _emptyCard(l10n, theme),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _busy ? null : () => showAddSheet(context),
                        icon: const Icon(Icons.add),
                        label: Text(l10n.tr('add')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => importFromClipboard(context),
                        icon: const Icon(Icons.content_paste),
                        label: Text(l10n.tr('paste')),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Center(
                  child: TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SubscriptionsScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.subscriptions_outlined, size: 18),
                    label: Text(l10n.tr('manageSubscriptions')),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Смена узла не вынесена на главный экран: одна кнопка подключается к
  /// запомненному серверу, а полный список открывается по нажатию на карточку.
  void _openServerPicker() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ServerPickerScreen(
          onSelect: (profile) => unawaited(_select(profile)),
        ),
      ),
    );
  }

  /// Развёрнутый режим: серверы лежат прямо на главном экране — как раньше,
  /// с трафиком, обновлением и выбором узла внутри карточки.
  List<Widget> _expandedServers(
    AppLocalizations l10n,
    ThemeData theme,
    AppState state,
    List<_HomeGroup> groups,
  ) {
    if (groups.isEmpty) return [_emptyCard(l10n, theme)];
    return [
      for (final g in groups)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ProviderCard(
            profiles: g.profiles,
            selectedId: state.selected?.id,
            updateHours: g.subscription == null
                ? state.settings.subscriptionUpdateHours
                : g.subscription!.effectiveUpdateHours(
                    state.settings.subscriptionUpdateHours,
                  ),
            subscription: g.subscription,
            onSelect: _select,
            onRefresh: g.subscription == null
                ? null
                : () => _refresh(g.subscription!),
            onPing: () => _ping(g.profiles),
            onManage: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SubscriptionsScreen(),
              ),
            ),
            onEdit: _editProfile,
            expanded: g.subscription?.expanded,
            onExpandedChanged: g.subscription == null
                ? null
                : (value) =>
                      Subscriptions.setExpanded(g.subscription!.url, value),
          ),
        ),
    ];
  }

  Widget _currentServerCard(
    AppLocalizations l10n,
    ThemeData theme,
    AppState state,
    Profile? selected,
  ) {
    final code = selected == null ? null : Country.of(selected);
    final name = selected == null
        ? l10n.tr('noServerSelected')
        : Country.cleanName(selected.name);
    var provider = l10n.tr('manualLinks');
    if (selected?.subscriptionUrl != null) {
      for (final subscription in state.subscriptions) {
        if (subscription.url == selected!.subscriptionUrl) {
          provider = subscription.title;
          break;
        }
      }
    }
    final chips = selected?.chips ?? const <String>[];

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _busy ? null : _openServerPicker,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Text(
                code == null ? '🏳️' : Country.flag(code),
                style: const TextStyle(fontSize: 30),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.tr('currentServer'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      name.isEmpty ? selected?.name ?? '—' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        provider,
                        if (chips.isNotEmpty) chips.join(' · '),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.unfold_more, color: theme.colorScheme.primary),
                  const SizedBox(height: 2),
                  Text(
                    l10n.tr('changeServer'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyCard(AppLocalizations l10n, ThemeData theme) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.tr('emptyTitle'), style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            l10n.tr('emptyBody'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _statusLabel(AppLocalizations l10n, ThemeData theme) {
    final settings = Store.instance.state.value.settings;
    final routingSummary = switch (settings.routingMode) {
      RoutingMode.all => l10n.tr('routingHomeSummaryAll'),
      RoutingMode.onlySelected => l10n.fmt('routingHomeSummaryOnly', {
        'count': settings.selectedApps.length,
      }),
      RoutingMode.bypassSelected => l10n.fmt('routingHomeSummaryBypass', {
        'count': settings.selectedApps.length,
      }),
    };
    final routingWidget = Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        routingSummary,
        textAlign: TextAlign.center,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    if (_status == VpnStatus.connected) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.tr('statusConnected'),
            style: theme.textTheme.titleSmall?.copyWith(
              color: curieGood(theme),
            ),
          ),
          if (_lastCheck != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _lastCheck!.ok
                    ? l10n.fmt('checkOk', {'ms': _lastCheck!.ms ?? 0})
                    : l10n.fmt('checkFail', {
                        'error': _lastCheck!.error ?? '—',
                      }),
                textAlign: TextAlign.center,
                maxLines: 2,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: _lastCheck!.ok
                      ? curieGood(theme)
                      : theme.colorScheme.error,
                ),
              ),
            ),
          routingWidget,
        ],
      );
    }

    final label = switch (_status) {
      VpnStatus.connecting => l10n.tr('statusConnecting'),
      VpnStatus.disconnecting => l10n.tr('statusDisconnecting'),
      VpnStatus.error => l10n.tr('statusError'),
      _ => l10n.tr('tapToConnect'),
    };
    final color = _status == VpnStatus.error
        ? theme.colorScheme.error
        : theme.colorScheme.onSurfaceVariant;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.titleSmall?.copyWith(color: color)),
        routingWidget,
      ],
    );
  }

  static String _formatUptime(Duration duration) {
    String two(int v) => v.toString().padLeft(2, '0');
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    return hours > 0
        ? '${two(hours)}:${two(minutes)}:${two(seconds)}'
        : '${two(minutes)}:${two(seconds)}';
  }

  Widget _connectButton(AppLocalizations l10n, ThemeData theme) {
    final active = _status == VpnStatus.connected;
    final busy =
        _busy ||
        _status == VpnStatus.connecting ||
        _status == VpnStatus.disconnecting;
    final color = active ? curieGood(theme) : curieAccent(theme);

    return Semantics(
      button: true,
      label: active ? l10n.tr('disconnect') : l10n.tr('connect'),
      child: GestureDetector(
        onTap: busy ? null : _toggle,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          // Чуть крупнее прежней кнопки: это самое заметное действие на экране.
          width: 202,
          height: 202,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color.withValues(alpha: 0.22), Colors.transparent],
              stops: const [0.55, 1],
            ),
            border: Border.all(
              color: color.withValues(alpha: 0.85),
              width: 2.5,
            ),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.22),
                blurRadius: 36,
                spreadRadius: 4,
              ),
            ],
          ),
          child: Center(
            child: busy
                ? const SizedBox(
                    width: 42,
                    height: 42,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        active
                            ? Icons.shield
                            : Icons.power_settings_new_rounded,
                        size: active ? 46 : 56,
                        color: color,
                      ),
                      // Время подключения и скорость — внутри кнопки, чтобы
                      // экран не разрастался вертикально во время работы.
                      if (active) ...[
                        const SizedBox(height: 2),
                        Text(
                          _formatUptime(_uptime),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: color,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        ValueListenableBuilder<TrafficSample>(
                          valueListenable: Traffic.speed,
                          builder: (context, sample, _) {
                            // Стрелки убраны: показываем только общую скорость
                            // и только когда она действительно есть.
                            if (sample.total <= 0) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(
                                '${l10n.tr('speed')}: '
                                '${formatBytes(sample.total)}/s',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurface,
                                  fontSize: 11,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
