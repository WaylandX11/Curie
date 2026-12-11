# Curie

Xray-клиент для Android, который вырос из личной задачи: чтобы всё работало по нажатию
одной кнопки. Кроме того, в планах — максимально быстрое обновление при выходе новой
версии ядра Xray.

Исходный код опубликован: его можно читать, изучать и собирать для себя. iOS, возможно,
в планах, если будет востребовано: 100$ на аккаунт разработчика пока выделять жалко.

## Скачать

[Последний релиз](https://github.com/WaylandX11/Curie/releases/latest) — универсальный APK
для всех архитектур, а также отдельные сборки `arm64-v8a`, `armeabi-v7a`, `x86_64`, каждая
с файлом `.sha256`. Нужен Android 7.0 или новее.

## Возможности

### Российские сервисы напрямую

**Приложения.** Делал для раздельной маршрутизации. Приложение находит на устройстве банки,
госуслуги, маркеты и сервисы Яндекса и предлагает пустить их напрямую. Согласие включает
режим «выбранные идут мимо VPN», отказ больше не переспрашивается — вернуться можно из
«Маршрутизации». Если доберусь до iOS, там это работать не будет ввиду ограничений системы.

**Домены.** 802 правила для банков, госуслуг, маркетплейсов и медиа, которые работают при
белых списках. Они попадают в «Домены: direct», редактируются как обычные правила,
повторное применение ничего не дублирует.

Смысл простой: банки и госуслуги обычно надёжнее работают напрямую, а всё остальное —
через VPN.

### Подключение

- VLESS, VMess, Trojan, Shadowsocks, SOCKS, Hysteria2 и другие схемы, которые понимает Xray.
- Три режима: TUN, TUN + SOCKS5 для других приложений, только SOCKS5.
- SOCKS5 слушает `127.0.0.1`: случайный порт и пароль при первом запуске, при желании —
  обязательные логин и пароль.

### Импорт

Одна точка входа для всего, что приходит извне: буфер обмена (можно вставить сразу
несколько ссылок), QR-код камерой, QR из картинки, ручной ввод. Ссылка становится сервером,
`http(s)` — подпиской. Битая ссылка не мешает остальным и попадает в журнал.

### Подписки

- Remnawave (JSON), Marzban, 3x-ui и совместимые панели; base64-списки и обычные ссылки.
- Автообновление с настраиваемым интервалом или только вручную, обновление при запуске.
- Остаток трафика и срок действия, число узлов, отображение свайпом или списком.
- Копирование и отправка ссылки подписки, идентификатор устройства (HWID) для панелей
  с лимитом устройств.

### Маршрутизация

- Три варианта: всё через прокси, только выбранные приложения, выбранные — напрямую.
- Выбор приложений с поиском и показом системных, «выбрать все» / «снять все».
- Группы приложений: наборы сохраняются и выбираются одним тапом.
- Домены вручную: списки «напрямую» и «через прокси», понимаются `domain:`, `full:`,
  `keyword:`, `regexp:` и голые имена; некорректные строки отбрасываются с предупреждением.
- Явные geo-правила `geoip:` / `geosite:` — поверх правил подписки.

### Два ядра

Основное ядро — Xray (libXray), встроено в приложение. В «Экспериментальном» есть
переключатель на Rust-ядро `xray-rust`: выключено по умолчанию, поддерживает меньше
конфигураций, чем Xray, и требует переподключения после включения.

### Приватность

Ни аналитики, ни крэш-репортов. Скорость считается по локальным метрикам Xray на
`127.0.0.1`, HWID — HMAC от идентификатора устройства. Наружу уходит только то, что нужно
для подписки, панели и проверки обновлений на GitHub.

## Исходный код и лицензия

Исходники Curie опубликованы в этом репозитории под
[Curie Source-Available License 1.0](LICENSE): просмотр, изучение и личная некоммерческая
сборка разрешены; перепубликация, распространение и коммерческое использование — только
с разрешения автора. Сторонние компоненты (Xray-core, libXray, Flutter и другие) живут по
своим лицензиям — см. [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

# Curie (English)

An Xray client for Android that grew out of a personal need: everything should work by
pressing a single button. There is also a plan to ship new Xray core versions as fast as
possible.

The source code is published: you can read it, study it and build it for yourself. iOS is
possibly on the roadmap if there is demand — $100 for a developer account is still a lot to
spend.

## Download

[Latest release](https://github.com/WaylandX11/Curie/releases/latest) — a universal APK for
all architectures, plus separate `arm64-v8a`, `armeabi-v7a` and `x86_64` builds, each with a
`.sha256` checksum. Requires Android 7.0 or newer.

## Features

### Russian services, direct

**Apps.** Built for split routing. The app finds banks, government services, marketplaces
and Yandex apps installed on the device and offers to send them directly. Accepting enables
"selected apps bypass the VPN"; declining is not asked again — you can come back from
"Routing". If I ever get to iOS, this will not work there because of system restrictions.

**Domains.** 802 rules for banks, government portals, marketplaces and media that matter when
providers use allowlists. They land in "Domains: direct", are edited like any other rule, and
applying them again never duplicates anything.

The idea is simple: banks and government services usually work more reliably when they go
straight out, and everything else goes through the VPN.

### Connection

- VLESS, VMess, Trojan, Shadowsocks, SOCKS, Hysteria2 and other schemes that Xray supports.
- Three modes: TUN, TUN + SOCKS5 for other apps, SOCKS5 only.
- SOCKS5 listens on `127.0.0.1`: a random port and password on first launch, optional login
  and password requirement.

### Import

One entry point for everything that comes from outside: clipboard (paste several links at
once), camera QR, QR from an image, manual input. A proxy link becomes a server, an
`http(s)` link becomes a subscription. A broken link does not block the rest and is reported
in the log.

### Subscriptions

- Remnawave (JSON), Marzban, 3x-ui and compatible panels; base64 lists and plain links.
- Auto-update with a configurable interval or manual only, refresh on launch.
- Traffic left and expiry date, node count, swipe or list display.
- Copy and share the subscription link, device ID (HWID) for panels with a device limit.

### Routing

- Three options: all apps through the proxy, only selected apps, selected apps bypass.
- App picker with search and system apps, select all / clear all.
- App groups: saved sets applied with a single tap.
- Manual domain rules: "direct" and "through proxy" lists accept `domain:`, `full:`,
  `keyword:`, `regexp:` and bare names; invalid lines are dropped with a warning.
- Explicit `geoip:` / `geosite:` rules on top of the subscription rules.

### Two cores

The main core is Xray (libXray), bundled into the app. "Experimental" holds a switch to the
Rust core `xray-rust`: off by default, supports fewer configurations than Xray, and needs a
reconnect after being enabled.

### Privacy

No analytics, no crash reporting. Speed comes from local Xray metrics on `127.0.0.1`, HWID is
an HMAC of the device identifier. Only what is needed for subscriptions, the panel and GitHub
update checks leaves the device.

## Source and license

The Curie source is published in this repository under the
[Curie Source-Available License 1.0](LICENSE): viewing, studying and personal non-commercial
building are allowed; republishing, redistribution and commercial use require the author's
permission. Third-party components (Xray-core, libXray, Flutter and others) keep their own
licenses — see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
