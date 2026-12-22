// Приведение outbound'ов к плоскому формату настроек Xray-core.
//
// Начиная с Xray-core v26.12.22 (PR #7505) вложенные формы
// `settings.vnext[]` (VLESS/VMess) и `settings.servers[]` (Shadowsocks,
// Trojan, SOCKS, HTTP) больше не принимаются: адрес, порт и параметры
// пользователя должны лежать прямо в `settings`. xray-rust тоже не принимает
// смешивание плоских и вложенных полей, поэтому при конвертации старый ключ
// обязательно удаляется.
//
// Чтение конфигов (подписки, ссылки, уже сохранённые узлы) по-прежнему
// поддерживает обе формы: flattenOutboundSettings нормализует их перед
// сборкой рабочего конфига, пингом и передачей ядру.

const _nestedKeys = <String, String>{
  'vless': 'vnext',
  'vmess': 'vnext',
  'shadowsocks': 'servers',
  'trojan': 'servers',
  'socks': 'servers',
  'http': 'servers',
};

/// Поля, которые не относятся к плоской форме прокси-outbound'а и остаются
/// только от старых вложенных шаблонов панелей.
const _legacyOnlyKeys = <String>{'auth', 'udp'};

/// Возвращает outbound с плоскими `settings`, если в нём была вложенная форма.
/// Уже плоский outbound возвращается без изменений.
Map<String, dynamic> flattenOutboundSettings(Map<String, dynamic> outbound) {
  final settings =
      (outbound['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
  final protocol = (outbound['protocol'] as String?)?.toLowerCase();
  var nestedKey = protocol == null ? null : _nestedKeys[protocol];
  // Старые fixtures и сторонние конфиги могут не указывать protocol:
  // определяем форму по самому полю, но только если там список объектов
  // (у dns-outbound `servers` — список строк).
  nestedKey ??= const ['vnext', 'servers'].firstWhere(
    (key) {
      final value = settings[key];
      return value is List && value.isNotEmpty && value.first is Map;
    },
    orElse: () => '',
  );
  if (nestedKey.isEmpty) return outbound;

  final entries = settings[nestedKey];
  if (entries is! List || entries.isEmpty || entries.first is! Map) {
    return outbound;
  }
  final server = (entries.first as Map).cast<String, dynamic>();
  final flat = <String, dynamic>{};

  // Сначала поля сервера, затем его единственного пользователя, затем
  // плоские поля верхнего уровня (у них приоритет, как в Xray-core).
  for (final entry in server.entries) {
    if (entry.key != 'users') flat[entry.key] = entry.value;
  }
  final users = server['users'];
  if (users is List && users.isNotEmpty && users.first is Map) {
    flat.addAll((users.first as Map).cast<String, dynamic>());
  }
  for (final entry in settings.entries) {
    if (entry.key == nestedKey || entry.key == 'users') continue;
    if (_legacyOnlyKeys.contains(entry.key)) continue;
    flat[entry.key] = entry.value;
  }
  flat.remove('vnext');
  flat.remove('servers');
  flat.remove('users');

  return {...outbound, 'settings': flat};
}

List<Map<String, dynamic>> flattenOutbounds(
  Iterable<Map<String, dynamic>> outbounds,
) =>
    outbounds.map(flattenOutboundSettings).toList();

/// Нормализует `outbounds` внутри всего конфига Xray.
Map<String, dynamic> flattenConfigOutbounds(Map<String, dynamic> config) {
  final outbounds = (config['outbounds'] as List?)
      ?.whereType<Map>()
      .map((e) => e.cast<String, dynamic>())
      .toList();
  if (outbounds == null) return config;
  return {...config, 'outbounds': flattenOutbounds(outbounds)};
}
