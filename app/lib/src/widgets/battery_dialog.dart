import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../services/vpn.dart';

/// Объяснение, почему Curie просит снять ограничения батареи.
///
/// Системный диалог `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` на части прошивок
/// возвращает согласие, но статус не меняется. Здесь честно говорим, что
/// пользователь должен включить режим «Без ограничений» сам, и открываем
/// соответствующий системный экран.
Future<void> maybeExplainBatteryExemption(BuildContext context) async {
  if (!Platform.isAndroid) return;
  final status = await Vpn.batteryExemptionStatus();
  if (status['exempt'] == true || status['shown'] == true || !context.mounted) {
    return;
  }

  final l10n = AppLocalizations.of(context);
  final open = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.tr('batteryDialogTitle')),
      content: Text(l10n.tr('batteryDialogBody')),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.tr('batteryDialogLater')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.tr('batteryDialogOpen')),
        ),
      ],
    ),
  );

  await Vpn.markBatteryDialogShown();
  if (open == true && context.mounted) {
    await Vpn.openBatterySettings();
  }
}
