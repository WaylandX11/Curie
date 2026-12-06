import 'package:flutter/foundation.dart';

import 'update.dart';

/// Уведомление о новой версии Xray в свежем релизе Curie.
class UpdateNotice {
  const UpdateNotice(this.release, {this.coreUpdated = false});

  final GithubRelease release;
  final bool coreUpdated;
}

/// Показывает обновление только тогда, когда в релизе появилось новое ядро
/// Xray. Обновления самого приложения в интерфейсе не всплывают: проверка
/// работает в фоне, а пользователь узнаёт лишь о смене ядра.
class UpdateNotifier {
  static final ValueNotifier<UpdateNotice?> available = ValueNotifier(null);
  static final ValueNotifier<UpdateNotice?> coreDialog = ValueNotifier(null);

  static void publish(UpdateNotice notice, {required bool showCoreDialog}) {
    if (!notice.coreUpdated) return;
    available.value = notice;
    if (showCoreDialog) coreDialog.value = notice;
  }

  static void dismissDialog() => coreDialog.value = null;

  static void clear() {
    available.value = null;
    coreDialog.value = null;
  }
}
