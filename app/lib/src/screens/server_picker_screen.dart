import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/app_state.dart';
import '../models/profile.dart';
import '../models/subscription.dart';
import '../services/ping.dart';
import '../services/store.dart';
import '../services/subscriptions.dart';
import '../widgets/common.dart';
import '../widgets/node_tile.dart';
import '../widgets/profile_editor_sheet.dart';
import 'subscriptions_screen.dart';

/// Список серверов для смены узла. Главный экран подключается одним касанием,
/// а сюда пользователь заходит, только когда хочет выбрать другой узел.
class ServerPickerScreen extends StatefulWidget {
  const ServerPickerScreen({super.key, required this.onSelect});

  /// Сохраняет выбор и переподключает активный туннель.
  final ValueChanged<Profile> onSelect;

  @override
  State<ServerPickerScreen> createState() => _ServerPickerScreenState();
}

class _ServerPickerScreenState extends State<ServerPickerScreen> {
  final TextEditingController _search = TextEditingController();
  final Set<String> _updating = {};
  bool _refreshingAll = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(Profile profile, String query) {
    if (query.isEmpty) return true;
    final haystack = [
      profile.name,
      profile.address ?? '',
      profile.protocol ?? '',
      profile.chips.join(' '),
    ].join(' ').toLowerCase();
    return haystack.contains(query);
  }

  Future<void> _refresh(Subscription subscription) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _updating.add(subscription.url));
    final failure = await Subscriptions.refresh(subscription);
    if (!mounted) return;
    setState(() => _updating.remove(subscription.url));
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

  Future<void> _refreshAll() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _refreshingAll = true);
    final errors = await Subscriptions.refreshAll();
    if (!mounted) return;
    setState(() => _refreshingAll = false);
    if (errors.isNotEmpty) {
      showMessage(
        context,
        l10n.fmt('subscriptionFailed', {
          'error': subscriptionErrorText(
            l10n,
            errors.first.code,
            errors.first.detail,
          ),
        }),
      );
    } else if (Store.instance.state.value.subscriptions.isNotEmpty) {
      showMessage(context, l10n.tr('subscriptionUpdated'));
    }
  }

  Future<void> _pingAll() async {
    final state = Store.instance.state.value;
    if (state.allProfiles.isEmpty) return;
    await Ping.measure(state.allProfiles, state.settings);
  }

  Future<void> _edit(Profile profile) async {
    final updated = await showProfileEditor(context, profile);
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

  void _choose(Profile profile) {
    widget.onSelect(profile);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.tr('selectServer')),
        actions: [
          IconButton(
            tooltip: l10n.tr('ping'),
            icon: const Icon(Icons.radar_outlined),
            onPressed: _pingAll,
          ),
          IconButton(
            tooltip: l10n.tr('updateAll'),
            icon: _refreshingAll
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_download_outlined),
            onPressed: _refreshingAll ? null : _refreshAll,
          ),
          IconButton(
            tooltip: l10n.tr('subscriptions'),
            icon: const Icon(Icons.list_alt_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SubscriptionsScreen(),
              ),
            ),
          ),
        ],
      ),
      body: ValueListenableBuilder<AppState>(
        valueListenable: Store.instance.state,
        builder: (context, state, _) {
          final query = _search.text.trim().toLowerCase();
          final manual = state.profiles
              .where((p) => _matches(p, query))
              .toList();
          final subscriptions = <(Subscription, List<Profile>)>[
            for (final s in state.subscriptions)
              (s, s.nodes.where((p) => _matches(p, query)).toList()),
          ];
          final visible = subscriptions
              .where((entry) => entry.$2.isNotEmpty)
              .toList();
          final hasAny = manual.isNotEmpty || visible.isNotEmpty;

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: l10n.tr('searchServers'),
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.tr('close'),
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _search.clear();
                              setState(() {});
                            },
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: hasAny
                    ? ListView(
                        padding: const EdgeInsets.only(bottom: 24),
                        children: [
                          if (manual.isNotEmpty) ...[
                            _header(
                              l10n,
                              theme,
                              l10n.tr('manualLinks'),
                              count: manual.length,
                            ),
                            for (final profile in manual)
                              _node(profile, state.selectedId),
                          ],
                          for (final entry in visible) ...[
                            _header(
                              l10n,
                              theme,
                              entry.$1.title,
                              count: entry.$2.length,
                              subscription: entry.$1,
                            ),
                            for (final profile in entry.$2)
                              _node(profile, state.selectedId),
                          ],
                        ],
                      )
                    : Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            state.allProfiles.isEmpty
                                ? l10n.tr('emptyTitle')
                                : l10n.tr('noServersFound'),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _node(Profile profile, String? selectedId) => NodeTile(
    profile: profile,
    selected: profile.id == selectedId,
    onTap: () => _choose(profile),
    onLongPress: () => _edit(profile),
  );

  Widget _header(
    AppLocalizations l10n,
    ThemeData theme,
    String title, {
    required int count,
    Subscription? subscription,
  }) {
    final subtitle = [
      l10n.fmt('nodesCount', {'count': count}),
      if (subscription != null)
        if (subscription.updatedAt == null)
          l10n.tr('neverUpdated')
        else
          l10n.fmt('updated', {
            'time': formatDateTime(subscription.updatedAt!),
          }),
    ].join(' · ');
    final updating = subscription != null && _updating.contains(subscription.url);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (subscription != null)
            IconButton(
              tooltip: l10n.tr('update'),
              icon: updating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_download_outlined),
              onPressed: updating ? null : () => _refresh(subscription),
            ),
        ],
      ),
    );
  }
}
