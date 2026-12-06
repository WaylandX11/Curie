/// Пакеты российских приложений, которым обычно нужен прямой доступ.
///
/// Банки, госуслуги, магазины и операторы нередко блокируют запросы с
/// зарубежных адресов, поэтому их трафик разумно пускать мимо туннеля.
/// Список — только предложение при первом запуске: пользователь может
/// отказаться, а выбранные им приложения он всегда может поменять вручную
/// в разделе «Маршрутизация».
///
/// Поиск идёт по установленным пакетам, поэтому отсутствующие приложения
/// ни на что не влияют. Порядок не важен — список сортируется на месте.
///
/// Пакеты, в ID которых есть `yandex`, добавляются автоматически правилом
/// [DirectApps.isDirectCandidate]: так Яндекс-Метро и новые сервисы не
/// require ручного обновления этого файла.
const List<String> defaultDirectApps = <String>[
  // Android Auto и магазин приложений: без них не придут обновления и пуши.
  'com.google.android.projection.gearhead',
  'ru.vk.store',
  'ru.vk.store.sdk.service',

  // Яндекс.
  'com.yandex.searchapp',
  'com.yandex.browser',
  'ru.yandex.mail',
  'ru.yandex.disk',
  'ru.yandex.weatherplugin',
  'ru.yandex.yandexbus',
  'ru.yandex.translate',
  'ru.yandex.travel',
  'ru.yandex.realty',
  'ru.yandex.quasar.app',
  'ru.yandex.androidkeyboard',
  'com.yandex.launcher',
  'ru.yandex.bank',
  'ru.yandex.lavka',
  'ru.yandex.telemost',
  'com.yandex.plus.home',
  'ru.yandex.music',
  'ru.zen.android',
  'ru.yandex.eda',
  'ru.yandex.taxi',
  'ru.yandex.yandexnavi',
  'ru.yandex.yandexmaps',

  // VK и Mail.ru.
  'ru.mail.mailapp',
  'ru.mail.cloud',
  'ru.mail.calendar',
  'ru.ok.android',
  'com.uma.musicvk',
  'com.vkontakte.android',
  'com.vk.vkvideo',
  'ru.youla.android',
  'ru.oneme.app',

  // Музыка, видео и кино.
  'com.zvooq.openplay',
  'ru.more.play',
  'ru.rt.video.app.mobile',
  'ru.start.androidmobile',
  'ru.premier.app',
  'ru.rutube.app',
  'ru.kinopoisk',
  'ru.ivi.client',

  // Банки и платежи.
  'ru.sberbankmobile',
  'ru.alfabank.mobile.android',
  'com.idamob.tinkoff.android',
  'ru.vtb24.mobilebanking.android',
  'ru.gazprombank.android.mobilebank.app',
  'ru.nspk.mirpay',
  'ru.raiffeisennews',
  'ru.rshb.dbo',
  'ru.openbank',

  // Госуслуги и документы.
  'ru.rostel',
  'ru.mos.app',
  'ru.nalog.application',
  'com.gnivts.selfemployed',
  'ru.russianpost.mobileapp',
  'ru.gosuslugi.goskey',

  // Магазины и доставка.
  'ru.pyaterochka.app.browser',
  'ru.perekrestok.app',
  'ru.tander.magnit',
  'ru.vkusvill',
  'ru.lenta.lentochka',
  'ru.instamart',
  'ru.ozon.app.android',
  'com.wildberries.ru',
  'ru.beru.android',
  'com.avito.android',
  'ru.gismeteo.gismeteo',

  // Транспорт и путешествия.
  'ru.rzd.pass',
  'ru.aeroflot',
  'ru.aviasales',
  'ru.tutu.tutu_android',
  'ru.pobeda.android',
  'ru.s7.mobile',
  'ru.delimobil.android',
  'ru.dublgis.dgismobile',
  'ru.auto.ara',

  // Операторы связи.
  'ru.mts.mymts',
  'ru.tele2.mytele2',
  'ru.megafon.mlk',
  'ru.beeline.services',
  'ru.yota.android',

  // Работа и недвижимость.
  'ru.hh.android',
  'ru.cian.main',
  'ru.domclick.mortgage',
  'ru.plus.bookmate',
  'ru.sportmaster.app',
];
