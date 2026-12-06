import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/app_info.dart';
import '../services/direct_apps.dart';

/// Диалог «пустить найденные российские приложения напрямую».
///
/// Возвращает управление после того, как выбор сохранён: согласие включает
/// режим обхода, отказ (в том числе тап мимо окна) запоминается как «не надо».
Future<void> showDirectAppsDialog(
  BuildContext context, {
  required List<AppInfo> apps,
}) async {
  final l10n = AppLocalizations.of(context);
  final theme = Theme.of(context);

  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.tr('directAppsTitle')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.fmt('directAppsBody', {'count': '${apps.length}'})),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final app in apps)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.shield_outlined,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              app.label,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.tr('directAppsLater')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.tr('directAppsEnable')),
        ),
      ],
    ),
  );

  if (accepted == true) {
    await DirectApps.apply(apps.map((app) => app.packageName));
  } else {
    await DirectApps.dismiss();
  }
}
