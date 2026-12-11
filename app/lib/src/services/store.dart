import 'package:material_ui/material_ui.dart';

import '../models/app_state.dart';
import 'vault.dart';

/// Единственный источник правды для экранов. Любое изменение сразу
/// шифруется и пишется на диск.
class Store {
  Store({Vault? vault}) : _vault = vault ?? Vault();

  static Store instance = Store();

  final Vault _vault;
  final ValueNotifier<AppState> state = ValueNotifier(const AppState());

  Future<void>? _loaded;
  Future<void> _writes = Future<void>.value();

  Future<void> load() => _loaded ??= _load();

  Future<void> _load() async {
    try {
      final json = await _vault.read();
      if (json.isNotEmpty) {
        state.value = AppState.fromJson(json);
      }
      // При первом запуске (пустой файл) порт и пароль SOCKS5 ещё не созданы.
      // Фиксируем их сразу, чтобы они не менялись между перезапусками.
      final settings = state.value.settings.materializeSocksDefaults();
      if (!identical(settings, state.value.settings)) {
        state.value = state.value.copyWith(settings: settings);
        await _vault.write(state.value.toJson());
      }
    } on Object {
      // Повреждённый файл или недоступный ключ: стартуем с чистого состояния,
      // но не падаем — пользователь сможет добавить сервер заново.
    }
  }

  /// Состояние меняется сразу, а на диск записи уходят по очереди: два
  /// параллельных `write` пишут один и тот же `.tmp`, и более медленная
  /// запись может затереть свежую.
  Future<void> update(AppState Function(AppState current) change) {
    final next = change(state.value);
    state.value = next;
    final write = _writes.then((_) => _vault.write(next.toJson()));
    _writes = write.catchError((Object _) {});
    return write;
  }
}
