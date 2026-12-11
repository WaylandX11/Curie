import 'package:flutter/foundation.dart';

import 'update.dart';

/// Уведомление о новой версии Curie и/или ядра Xray в свежем релизе.
class UpdateNotice {
  const UpdateNotice(
    this.release, {
    this.coreUpdated = false,
    this.appUpdated = false,
  });

  final GithubRelease release;

  /// В релизе новое ядро Xray — о нём сообщаем и фоновой проверкой.
  final bool coreUpdated;

  /// Само приложение новее установленного. Показываем только тогда, когда
  /// пользователь сам открыл «О приложении» и попросил проверку: в фоне такие
  /// баннеры мешают запуску, поэтому их не поднимаем.
  final bool appUpdated;
}

/// Показывает обновление ядра Xray в фоне и версию приложения по явному
/// запросу. Фоновая проверка работает раз в сутки и молчит, если ядро то же:
/// пользователь узнаёт из неё лишь о смене ядра.
class UpdateNotifier {
  static final ValueNotifier<UpdateNotice?> available = ValueNotifier(null);
  static final ValueNotifier<UpdateNotice?> coreDialog = ValueNotifier(null);

  static void publish(UpdateNotice notice, {required bool showCoreDialog}) {
    if (!notice.coreUpdated && !notice.appUpdated) return;
    available.value = notice;
    // Фоновое окно — только про ядро: версия приложения там не всплывает.
    if (showCoreDialog && notice.coreUpdated) coreDialog.value = notice;
  }

  static void dismissDialog() => coreDialog.value = null;

  static void clear() {
    available.value = null;
    coreDialog.value = null;
  }
}
