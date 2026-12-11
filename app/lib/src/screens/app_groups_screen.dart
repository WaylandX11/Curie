import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/app_state.dart';
import '../models/settings.dart';
import '../services/store.dart';
import '../widgets/common.dart';
import 'app_picker_screen.dart';

/// Группы приложений: наборы, которые можно применить к маршрутизации одним
/// нажатием. Сами группы не меняют VPN — они лишь заполняют список выбранных
/// приложений.
class AppGroupsScreen extends StatelessWidget {
  const AppGroupsScreen({super.key});

  Future<void> _saveGroup(AppGroup group) => Store.instance.update((state) {
    final groups = [...state.settings.appGroups];
    final index = groups.indexWhere((item) => item.id == group.id);
    if (index >= 0) {
      groups[index] = group;
    } else {
      groups.add(group);
    }
    return state.copyWith(settings: state.settings.copyWith(appGroups: groups));
  });

  Future<void> _removeGroup(String id) => Store.instance.update(
    (state) => state.copyWith(
      settings: state.settings.copyWith(
        appGroups: state.settings.appGroups
            .where((group) => group.id != id)
            .toList(),
      ),
    ),
  );

  Future<void> _addGroup(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final name = await promptText(
      context,
      title: l10n.tr('appGroupName'),
      hint: l10n.tr('appGroupNameHint'),
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty || !context.mounted) return;
    final group = AppGroup(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: trimmed,
    );
    await _saveGroup(group);
    if (!context.mounted) return;
    await _pickApps(context, group);
  }

  Future<void> _renameGroup(BuildContext context, AppGroup group) async {
    final l10n = AppLocalizations.of(context);
    final name = await promptText(
      context,
      title: l10n.tr('appGroupName'),
      hint: l10n.tr('appGroupNameHint'),
      initial: group.name,
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == group.name) return;
    await _saveGroup(group.copyWith(name: trimmed));
  }

  Future<void> _pickApps(BuildContext context, AppGroup group) async {
    final picked = await Navigator.of(context).push<Set<String>>(
      MaterialPageRoute<Set<String>>(
        builder: (_) =>
            AppPickerScreen(initial: group.packages.toSet(), title: group.name),
      ),
    );
    if (picked == null) return;
    await _saveGroup(group.copyWith(packages: picked.toList()..sort()));
  }

  Future<void> _deleteGroup(BuildContext context, AppGroup group) async {
    final confirmed = await confirmDelete(context, group.name);
    if (!confirmed) return;
    await _removeGroup(group.id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.tr('appGroupsTitle'))),
      body: SafeArea(
        child: ValueListenableBuilder<AppState>(
          valueListenable: Store.instance.state,
          builder: (context, state, _) {
            final groups = state.settings.appGroups;
            return ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  child: Text(
                    l10n.tr('appGroupsHint'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (groups.isEmpty)
                  ListTile(
                    leading: const Icon(Icons.category_outlined),
                    title: Text(l10n.tr('appGroupEmpty')),
                  ),
                for (final group in groups)
                  ListTile(
                    leading: const Icon(Icons.category_outlined),
                    title: Text(group.name),
                    subtitle: Text(
                      l10n.fmt('appGroupApps', {
                        'count': group.packages.length,
                      }),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: l10n.tr('appGroupPickApps'),
                          icon: const Icon(Icons.playlist_add_check),
                          onPressed: () => _pickApps(context, group),
                        ),
                        IconButton(
                          tooltip: l10n.tr('appGroupDelete'),
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _deleteGroup(context, group),
                        ),
                      ],
                    ),
                    onTap: () => _renameGroup(context, group),
                  ),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: Text(l10n.tr('appGroupAdd')),
                  onTap: () => _addGroup(context),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
