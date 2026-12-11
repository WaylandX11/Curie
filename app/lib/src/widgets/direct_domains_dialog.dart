import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../services/direct_domains.dart';
import 'common.dart';

/// Диалог «пустить российские сервисы напрямую».
///
/// Устроен как предложение обхода приложений: согласие добавляет правила
/// в «Домены: напрямую», отказ запоминается и больше не переспрашивается.
Future<void> showDirectDomainsPresetDialog(
  BuildContext context, {
  List<String>? domains,
}) async {
  final l10n = AppLocalizations.of(context);
  final theme = Theme.of(context);
  final rules = domains ?? DirectDomains.preset;
  // Показываем только те узнаваемые домены, которые действительно добавятся:
  // при повторном открытии часть правил уже может быть в настройках.
  final shown = [
    for (final domain in DirectDomains.preview)
      if (rules.any((rule) => rule == 'domain:$domain' || rule.endsWith(':$domain')))
        domain,
  ];
  final more = rules.length - shown.length;

  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.tr('directDomainsTitle')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.fmt('directDomainsBody', {'count': '${rules.length}'}),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final domain in shown)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.south_east,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              domain,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (more > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        l10n.fmt('directDomainsMore', {'count': '$more'}),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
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
          child: Text(l10n.tr('directDomainsLater')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.tr('directDomainsEnable')),
        ),
      ],
    ),
  );

  if (accepted == true) {
    final added = await DirectDomains.apply(rules: rules);
    if (context.mounted) {
      showMessage(
        context,
        l10n.fmt('directDomainsAdded', {'count': '$added'}),
      );
    }
  } else {
    await DirectDomains.dismiss();
  }
}
