import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/generated/build_info.dart';
import 'src/services/app_log.dart';
import 'src/services/core.dart';
import 'src/services/locale_controller.dart';
import 'src/services/store.dart';
import 'src/services/subscriptions.dart';
import 'src/services/theme_controller.dart';
import 'src/services/tunnel_monitor.dart';
import 'src/services/user_agent.dart';
import 'src/services/vpn.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final freshStart = await AppLog.init();
  await Store.instance.load();
  await LocaleController.load();
  await ThemeController.load();
  await Vpn.init();
  TunnelMonitor.start();
  if (freshStart) {
    AppLog.add(
      'app',
      'запуск Curie $buildStamp, ядро ${await coreVersion()}',
    );
  }
  unawaited(currentUserAgent());

  // Обновляем подписки при запуске, если это включено в настройках
  if (Store.instance.state.value.settings.refreshSubscriptionsOnLaunch &&
      Store.instance.state.value.subscriptions.isNotEmpty) {
    // Запускаем в фоне, не блокируя UI
    unawaited(
      Subscriptions.refreshAllOnLaunch().then((errors) {
        if (errors.isNotEmpty) {
          AppLog.add(
            'subscription',
            'ошибки при обновлении на запуске: ${errors.length}',
          );
        }
      }),
    );
  }

  runApp(const CurieApp());
}
