# Radio Medved для Android

Нативное Android-приложение (Kotlin, Jetpack Compose, Media3/ExoPlayer) в
брендинге Radio Medved для **телефонов, планшетов, складных устройств и
Android TV / Google TV** в одном универсальном APK. Интерфейс следует
Material 3 и принципам доступности (адаптация Apple HIG-оптики из набора
`apple-design`): системная светлая/тёмная тема, контрастная палитра, крупные
зоны нажатия, TalkBack-семантика, Figtree в заголовках и акцентах.
Дизайн-система, токены и контраст — в [`DESIGN.md`](DESIGN.md), скриншоты всех
экранов — в [`../docs/GALLERY.md`](../docs/GALLERY.md).

## Возможности

- **Прямой эфир** двух станций из `/api/channels`:
  - Radio Medved — AAC 320 / AAC 128;
  - Zoomer Radio — AAC 320.
- **Фоновый плеер**: `MediaSessionService`, уведомление с обложкой и треком,
  управление с экрана блокировки/гарнитуры, пауза/стоп, автопереподключение
  живого потока при обрыве, остановка при отключении наушников.
- **Метаданные и обложки**: `/api/now-playing?channel=...` каждые 7 секунд,
  отображение в приложении, мини-плеере и системном медиа-уведомлении.
- **Кастомный 10-полосный эквалайзер** (`audio/Equalizer.kt`): полосы
  32/64/125/250/500/1000/2000/4000/8000/16000 Гц (±12 дБ), предусилитель
  (−12…+6 дБ), пресеты Flat, Bass Boost, Club, Electronic, Pop, Rock, Vocal,
  Acoustic, Lo-fi. Реализован как `AudioProcessor` (biquad peaking-фильтры,
  transposed direct form II) и применяется ко всему звуку приложения
  (эфир, подкасты, превью). Настройки хранятся в `SharedPreferences`.
- **История эфира**: выбор станции, даты и часа, список треков с временем.
- **Чарт и новинки**: `/api/chart`, `/api/new` с превью треков.
- **Подкасты**: список шоу, выпуски с треклистом и проигрывателем.
- **Поиск треков**: `/api/tracks/search`.
- **Страница трека**: обложка, статистика, превью, ссылки на Spotify / Apple
  Music / Яндекс.Музыку / YouTube / VK, избранное, комментарии (отправка,
  лайки, удаление своих/для админа).
- **Аккаунт** (сессия через cookie сохраняется между запусками):
  - вход по одноразовому коду на почту (с созданием профиля: пол и ник) и по
    паролю;
  - вход через ВКонтакте (WebView OAuth с синхронизацией cookie);
  - профиль: ник, био, аватар (загрузка/удаление), статистика;
  - безопасность: смена пароля, подтверждение почты кодом;
  - избранное и список своих комментариев.
- **Тест треков**: доступен при включённом разделе; оценка фрагментов 1–5,
  реакции (Люблю / Нравится / Норм / Надоел / Не знаю), история оценок.
- **О проекте**: тексты, контакты, донат-ссылка из `/api/settings`, иконки
  VK/Telegram и строка «Связь с разработчиком» — [@vudekosu](https://t.me/vudekosu).
- **Обновление из приложения (GitHub Releases)**: в карточке «Обновление
  приложения» на экране «О проекте» показывается текущая версия, по кнопке
  «Проверить обновления» запрашивается `releases/latest` репозитория
  `Vudek/radio-medved-widget` (только GitHub API и загрузка asset'ов, без
  телеметрии и Google Play Services), сравниваются версии без отката, затем
  скачиваются `SHA256SUMS` и `radio-medved-android.apk` в `cacheDir/updates/`.
  Перед установкой проверяются SHA-256, `packageName`, `versionCode` и
  совпадение сертификата подписи с установленным приложением; APK передаётся
  в `PackageManager`/`PackageInstaller` (`MODE_FULL_INSTALL`) с системным
  подтверждением Android и перезапуском приложения. Если разрешение «Установка
  неизвестных приложений» выключено, открываются системные настройки; при
  ошибке или несовпадении подписи доступна кнопка «Открыть страницу релиза».
  APK `v0.5.0` подписан эфемерным debug-ключом CI, который нельзя
  восстановить, поэтому при переходе на `v0.5.1` нужно один раз удалить
  старую версию и установить APK вручную; начиная с `v0.5.1` постоянный
  release-ключ обеспечивает обновление поверх с сохранением данных.
- **Сезонное и пасхалка**: с 25 декабря по 8 января (МСК) показывается
  новогодний логотип Medved; в каждом 10-м экране загрузки вместо спиннера
  крутится кот. Время и логика покрыты JVM-тестами.
- **Настройки сайта**: видимость истории, чарта, новинок, теста, доната и
  гостевого баннера, а также комментарии и тексты «О проекте» учитываются из
  `/api/settings`.
- **Интерфейс и доступность**: портрет и ландшафт, системный масштаб шрифта,
  контраст ≥ 4.5:1, цели ≥ 48 dp, TalkBack-семантика (чипы, ползунки
  эквалайзера, прогресс, live-region), состояния загрузки/ошибки с повтором/
  пустоты, единый формальный русский текст и склонения.
- **Планшеты и складные устройства**: `ui/Adaptive.kt` определяет режим
  `PHONE / TABLET / TV`; на планшетах появляется левая `NavigationRail`,
  контент центрируется с максимальной шириной 1040 dp, плитки «Разделы»
  раскладываются в 3–4 колонки, обложка и карточки крупнее, а плеер
  перестраивается в две колонки. Поддерживаются портрет, ландшафт и
  multi-window (`resizeableActivity=true`).
- **Android TV / Google TV**: в манифесте добавлены `LEANBACK_LAUNCHER`,
  необязательные `android.software.leanback` и `android.hardware.touchscreen`,
  баннер `drawable-xhdpi/tv_banner.png` и `resizeableActivity`. На TV
  используется собственное боковое меню с крупными пунктами, overscan-поля,
  увеличенный масштаб шрифта (от 1.15×) и заметная D-pad-рамка фокуса
  (`Modifier.rmFocusRing`). Ползунки эквалайзера и громкости управляются
  пультом (`↑/↓/←/→`, шаг 0.5 дБ / 5%), фокус стартует с главного пункта меню,
  все основные действия доступны без касаний; медиасессия работает с Google
  Assistant / Google TV.
- **Системные фишки Android**: медиа-уведомление Media3 (`MediaStyle`) с
  обложкой, метаданными, live-конфигурацией потока и управлением из шторки,
  экрана блокировки и системного «медиа-островка»; плитка быстрых настроек
  **«Радио»** (`RadioTileService`) с живым статусом, подзаголовком текущего
  трека и переключением эфира прямо из трея Android; foreground service
  `mediaPlayback`; запрос `POST_NOTIFICATIONS` только на телефонах/планшетах
  (на TV системный запрос не показывается), фокус аудио и
  автопереподключение живого потока.
- **Локальная сеть (LAN Sync v2, активное устройство воспроизведения)**:
  автоматическая двусторонняя синхронизация с приложениями Radio Medved в
  одной сети по протоколу [`../docs/LAN_SYNC.md`](../docs/LAN_SYNC.md) —
  станция/качество, play/pause/stop, громкость, mute, 10-полосный эквалайзер
  (полосы, предусилитель, пресет, включение) и общее поле `activeDeviceId`.
  Звук прямого эфира играет только на активном устройстве: остальные работают
  пультом/зеркалом, не запуская локальный аудиопоток, а команды с них уходят
  владельцу. В плеере (`PlayerScreen`) и в пустом состоянии доступен
  Spotify-Connect-подобный выбор **«Устройство воспроизведения»** (иконка
  Cast у транспорта и карточка): «Это устройство» + онлайн-peer'ы с именем,
  платформой и отметкой активного; подпись «Играет здесь» / «Играет на: …» /
  «Устройство недоступно». Выбор устройства переносит поток: старый владелец
  останавливает звук, новый запускает/переподключает его, повторный state не
  перезапускает поток. При `activeDeviceId == null` или оффлайн-владельце
  первая локальная команда эфира автоматически назначает активным это
  устройство; после `bye`/таймаута 6 с никто не запускает звук сам. Подкасты и
  превью остаются локальными (`playback: null`) и не перебивают чужой эфир,
  но громкость/mute/эквалайзер синхронизируются всегда. Транспорт: UDP 47820
  multicast `239.255.77.77` + broadcast `255.255.255.255` + направленные
  broadcast-адреса подсети через `MulticastSocket` с
  `WifiManager.MulticastLock` (разрешение `CHANGE_WIFI_MULTICAST_STATE`), плюс
  `NsdManager` (`_radiomedved._udp`, TXT `v=2/id/name/platform`) для
  Bonjour-совместимости с Apple и unicast-ответов. Для работы при активном VPN
  Android выбирает физическую сеть Wi‑Fi/Ethernet через `ConnectivityManager`
  (без `TRANSPORT_VPN`), привязывает к ней сокет через `Network.bindSocket`
  (с безопасным fallback), вступает в multicast на физических интерфейсах и
  собирает локальные IPv4 и directed broadcast из `LinkProperties` /
  `NetworkInterface`. State-пакет `v: 2` дополнен необязательными transport-
  полями `addresses` (до 8 валидных IPv4 без loopback/unspecified/multicast/
  broadcast) и `listenPort` (1…65535, по умолчанию 47820); старые v2-пакеты
  без них декодируются как `addresses: []`, `listenPort: 47820`, а сами поля не
  входят в сравниваемый sync-payload и не поднимают Lamport `rev`. State
  отправляется на multicast/broadcast/directed broadcast, unicast по
  advertised-адресам и `listenPort` peer'ов, на выученный из `DatagramPacket`
  source endpoint и на сохранённых peer'ов (SharedPreferences/JSON, до 16
  записей, pruning старых/по возрасту, удаление при `bye`, немедленный unicast
  hello при старте). Пакеты `v: 1` и TXT `v=1` игнорируются. Lamport `rev` +
  tie-break по `deviceId`, heartbeat 2 с, троттлинг ползунков ~40 мс, таймаут
  peer 6 с и `bye`. Применение удалённого состояния и смена владельца идут
  «тихим» путём без эхо-петель и лишних `rev`. В «О проекте» — карточка
  **«Локальная сеть · без шифрования»** со статусом, именем устройства,
  активным устройством и списком найденных устройств. Синхронизация
  запускается автоматически и работает, пока жив процесс приложения (включая
  фоновое воспроизведение).
- **Chromecast (Google Cast SDK 21.5.0, default media receiver `CC1AD845`)**:
  `CastOptionsProvider` зарегистрирован в манифесте через
  `com.google.android.gms.cast.framework.OPTIONS_PROVIDER_CLASS_NAME`;
  `CastOutputManager` лениво и безопасно инициализирует `CastContext`
  (отсутствие Google Play Services или ошибка инициализации переводят статус в
  `UNAVAILABLE`/`ERROR` с объяснением, без падения), ищет Cast-устройства
  через `MediaRouter`/`MediaRouteSelector` и слушает `SessionManagerListener`.
  При подключённом Cast прямой эфир уходит на приёмник (`MediaInfo` с
  `STREAM_TYPE_LIVE`, `contentType = audio/aac`, метаданными станции/трека и
  http(s)-обложкой), локальный ExoPlayer-поток эфира тихо останавливается, а
  UI остаётся зеркалом (play/pause/stop/смена станции/качества уходят в Cast).
  Подкасты и превью остаются локальными и завершают Cast-сессию перед
  запуском. Громкость/mute по возможности транслируются в
  `CastSession.setVolume`/`setMute`. LAN Sync сохраняет корректный payload:
  если эфиром владеет удалённый LAN-peer, Cast не запускается; при переходе
  владения от этого устройства Cast-сессия завершается; при обрыве Cast звук
  восстанавливается локально, если это устройство всё ещё владелец и эфир
  играл, иначе UI остаётся зеркалом/остановлен. В диалоге «Подключиться к
  устройству» появилась секция **«Chromecast»** (список устройств, статус
  подключения/отключения, понятное объяснение при отсутствии Play Services
  или устройств), а в карточке устройства/плеере — строка **«Трансляция:
  <имя>»**.
- **Bluetooth и системный вывод**: секция **«Bluetooth и системный вывод»** в
  диалоге выбора устройства при открытии опрашивает
  `AudioManager.getDevices(GET_DEVICES_OUTPUTS)` и показывает подключённые
  Bluetooth A2DP/SCO/LE, USB, проводные/гарнитуры, HDMI и встроенные выводы с
  именами и типами. Приложение не подменяет системную маршрутизацию и честно
  поясняет, что выбор Bluetooth-маршрута выполняется в системных настройках
  или переключателе медиа-вывода; при подключённом Bluetooth звук приложения
  идёт туда автоматически. Кнопки **«Настройки Bluetooth»** и **«Настройки
  звука»** безопасно открывают `Settings.ACTION_BLUETOOTH_SETTINGS` /
  `Settings.ACTION_SOUND_SETTINGS` (с try/catch и сообщением при
  недоступности). Если активен Chromecast, в секции отображается примечание,
  что для прямого эфира трансляция имеет приоритет.

<p align="center">
  <img src="../docs/images/android-home.png" width="230" alt="Android: главная, тёмная тема">
  &nbsp;
  <img src="../docs/images/android-home-light.png" width="230" alt="Android: главная, светлая тема">
  &nbsp;
  <img src="../docs/images/android-equalizer.png" width="230" alt="Android: эквалайзер">
</p>

Админ-панель сайта в приложение не входит.

## Архитектура

```
app/src/main/java/ru/radiomedved/app/
  MainActivity.kt          Compose-точка входа, edge-to-edge
  RadioApp.kt              Application + AppContainer
  AppContainer.kt          общие репозитории (API, auth, настройки, плеер, EQ)
  data/
    Models.kt              модели и терпимые JSON-парсеры API сайта
    RadioApi.kt            OkHttp-клиент всех эндпоинтов сайта
    PersistentCookieJar.kt сохранение сессии в SharedPreferences
    AuthRepository.kt      пользователь, избранное, лайки, громкость
    SiteRepository.kt      настройки и каналы сайта
  audio/
    Equalizer.kt           AudioProcessor + biquad DSP + пресеты
    SystemAudioOutputs.kt  AudioManager output query, pure type/name helpers,
                           системные настройки Bluetooth/звука
  cast/
    CastOptionsProvider.kt OptionsProvider для Cast SDK (CC1AD845)
    CastModels.kt          CastUiState, CastOutput, pure CastPolicy-правила
    CastOutputManager.kt   CastContext/MediaRouter/SessionManager/RemoteMediaClient
  update/
    UpdateModels.kt        AppVersion, модели релиза/состояния, UpdateController
    UpdatePolicy.kt        версии, SHA256SUMS/чексуммы, выбор asset'ов, тексты
    ApkVerifier.kt         packageName/versionCode/подпись APK vs установленное
    UpdateInstallReceiver.kt manifest receiver PackageInstaller (exported=false)
    UpdateManager.kt       GitHub API/OkHttp, загрузка, проверка, PackageInstaller
  playback/
    PlaybackService.kt     MediaSessionService, ExoPlayer, метаданные, reconnect,
                           медиа-уведомление
    PlaybackController.kt  MediaController для UI/Compose, live-конфигурация,
                           маршрутизация эфира на Cast и восстановление локально
    RadioTileService.kt    плитка быстрых настроек Android «Радио»
  sync/
    LanModels.kt           модели пакетов LAN Sync v2 (activeDeviceId, addresses,
                           listenPort)
    LanProtocol.kt         JSON-кодек, нормализация, Lamport, peers, payload
    LanOwnership.kt        правила владельца эфира, выбора устройства, transfer
    LanEnvironment.kt      чистые IPv4/endpoint/сеть/интерфейсы, known-peers
                           store + JSON-кодек, directed broadcast
    AndroidLanEnvironment.kt ConnectivityManager/Network.bindSocket/LinkProperties/
                           NetworkInterface сбор физической сети и адресов
    LanSyncManager.kt      MulticastSocket/MulticastLock/NSD, activeDeviceId,
                           devices, heartbeat/throttle/тихие remote-пути,
                           unicast/directed broadcast/persisted peers
  ui/
    Adaptive.kt            режимы PHONE/TABLET/TV, D-pad-фокус, breakpoints
    theme/Theme.kt         адаптивная палитра, контраст, Figtree, Material3
    theme/SeasonalLogo.kt  окно новогоднего логотипа 25.12–08.01 (МСК)
    Components.kt          карточки, кнопки, загрузка с пасхалкой, мини-плеер
    HomeScreen.kt          эфир, быстрое меню, секции главной
    HistoryScreen.kt       история эфира
    DiscoverScreens.kt     чарт, новинки, подкасты
    TrackScreens.kt        поиск, трек, избранное, комментарии
    ProfileScreen.kt       профиль, безопасность, оценки, комментарии
    TestScreen.kt          тест треков
    EqualizerScreen.kt     эквалайзер в стиле сайта
    MiscScreens.kt         полноэкранный плеер, «О проекте», карточка обновления
    UpdateSection.kt       UI обновлений: проверка, прогресс, установка, ошибки
    AuthUi.kt              модальный вход и VK WebView
    App.kt                 навигация, нижняя панель, мини-плеер
  src/test/java/.../
    EqualizerAudioProcessorTest.kt  тесты DSP эквалайзера
    sync/LanProtocolTest.kt         кодек v2, activeDeviceId, нормализация, v1 reject
    sync/LanSyncCoreTest.kt         Lamport, payload/active, playback:null, peers
    sync/LanOwnershipTest.kt        владение/автовыбор/transfer/bye/недоступность
    sync/LanSyncLoopbackTest.kt     2-3 узла loopback UDP: перенос звука, пинг-понг
    sync/LanTransportTest.kt        addresses/listenPort, старые v2, metadata вне
                                    payload, endpoints/known peers, сеть/VPN,
                                    directed broadcast, loopback direct unicast
    cast/CastPolicyTest.kt          Cast-лейблы/обложки/решения блокировки и
                                    восстановления после отключения
    update/UpdatePolicyTest.kt      версии/суффиксы, SHA-256, SHA256SUMS, asset'ы,
                                    статусы релиза, названия и тексты ошибок
    audio/SystemAudioOutputsTest.kt типы/подписи/сортировка системных выводов
    ui/UiFormattingTest.kt          склонения, форматирование, сезон, пасхалка
```

## Сборка

Требования: полный JDK 17 (с `jlink`, например Temurin), Android SDK
platform 35 и build-tools 35.0.0.

```sh
cd android
./gradlew testDebugUnitTest lintDebug assembleDebug
./gradlew assembleRelease
cd ..
./scripts/verify-android-apk.sh android/app/build/outputs/apk/release/app-release.apk
```

APK:

- debug: `android/app/build/outputs/apk/debug/app-debug.apk`
- release: `android/app/build/outputs/apk/release/app-release.apk`

Один и тот же release APK устанавливается на телефоны, планшеты и Android TV /
Google TV. Скрипт `scripts/verify-android-apk.sh` проверяет через `aapt2`, что в
APK есть Leanback-launcher, баннер, необязательные touchscreen/leanback-фичи,
`resizeableActivity`, разрешение `CHANGE_WIFI_MULTICAST_STATE` для LAN Sync,
разрешение `REQUEST_INSTALL_PACKAGES` для встроенного обновления, плитка
быстрых настроек и MediaSessionService.

### Подпись release-сборки

Release подписывается постоянным ключом, если заданы переменные окружения
`ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD`; иначе используется debug-ключ (APK пригоден для
локальной установки и тестирования, но не для обновлений поверх релизов).

Для GitHub Actions добавьте Repository secrets:

- `ANDROID_KEYSTORE_BASE64` — содержимое release-keystore в base64 без
  переносов строк (`base64 -w0 release.keystore` в Linux или
  `base64 -i release.keystore` в macOS);
- `ANDROID_KEYSTORE_PASSWORD` — пароль хранилища;
- `ANDROID_KEY_ALIAS` — alias ключа;
- `ANDROID_KEY_PASSWORD` — пароль ключа.

`.github/workflows/release.yml` при пуше тега `v*` декодирует keystore в
`$RUNNER_TEMP/android-release.keystore`, передаёт переменные в Gradle и
**падает с понятной ошибкой**, если `ANDROID_KEYSTORE_BASE64` или остальные
секреты не заданы: релизный APK нельзя собирать с эфемерным debug-ключом.
`.github/workflows/android.yml` использует те же секреты, если они настроены,
а без них собирает debug-подписанный APK, поэтому форки и PR продолжают
работать. Значения секретов не выводятся в логи; декодированный keystore
удаляется после сборки. Храните release-ключ и пароли: смена ключа делает
обновление поверх невозможным (потребуется переустановка приложения).

### GitHub Actions

- `.github/workflows/android.yml` (**Android APK**) — запускается вручную
  (`workflow_dispatch`), а также на push/PR с изменениями в `android/`,
  `docs/LAN_SYNC.md` или `scripts/verify-android-apk.sh`; запускает
  `testDebugUnitTest lintDebug assembleRelease`, проверяет APK скриптом
  `scripts/verify-android-apk.sh` и кладёт универсальный
  `radio-medved-android.apk` в artifacts. При наличии секретов подписи
  собирает APK постоянным release-ключом, иначе — debug-ключом.
- `.github/workflows/release.yml` — при пуше тега `v*` дополнительно собирает
  Android APK (с теми же тестами, lint и проверкой TV/планшетного манифеста)
  постоянным release-ключом и прикладывает его к релизу вместе с
  Windows/Linux/iOS сборками и `SHA256SUMS`.

## Скриншоты

Скриншоты реального приложения в тёмной и светлой теме (эмулятор Android 15,
1080×2400) и все остальные экраны — в общей галерее
[`../docs/GALLERY.md`](../docs/GALLERY.md).

## Ограничения

- Поток живой, без перемотки; пауза останавливает соединение, продолжение
  переподключается к актуальному эфиру.
- Эквалайзер работает для всего аудио приложения (эфир, подкасты, превью),
  системный звук других приложений не затрагивается.
- Приватные функции (избранное, комментарии, тест, профиль) требуют входа в
  аккаунт сайта и наличия сети.
- Визуальная приёмка телефона выполнена на эмуляторе Android 15; TalkBack,
  планшетные раскладки и Android TV (пульт D-pad, Leanback-лаунчер, плитка
  быстрых настроек) стоит дополнительно проверить на реальных устройствах.
  Манифест, сборка, lint и JVM-тесты для всех режимов проверяются в CI.
- LAN Sync v2 не проверялся между реальными устройствами в этом
  Linux-окружении (есть loopback- и JVM-тесты протокола, владения, транспорта
  и менеджера): нужен ручной smoke-тест Android + desktop/Android/Apple в одной
  Wi-Fi сети, проверка переноса активного устройства и выбора в плеере,
  запроса локальной сети и `MulticastLock` на реальном устройстве, а также
  сценария с активным VPN (физическая сеть + `Network.bindSocket`, unicast по
  advertised-адресам/сохранённым peer'ам). Протокол без шифрования и рассчитан
  на доверенную домашнюю сеть; все устройства должны быть обновлены до v2
  (пакеты v1 игнорируются), при этом старые v2-пакеты без `addresses`/
  `listenPort` продолжают работать.
- Встроенное обновление не устанавливает APK молча — Android показывает
  системное подтверждение `PackageInstaller`; для установки нужно разрешение
  «Установка неизвестных приложений» (карточка открывает системные настройки).
  Логика версий, чексумм, asset'ов, текстов и проверок покрыта JVM-тестами,
  сборка/lint/манифест проверяются в CI, но реальное окно подтверждения,
  перезапуск и настройки на Android TV требуют ручной проверки на устройстве.
  APK `v0.5.0` подписан эфемерным debug-ключом CI (восстановить его нельзя),
  поэтому для перехода на `v0.5.1` один раз удалите старую версию и
  установите APK вручную; начиная с `v0.5.1` постоянный release-ключ позволяет
  обновляться поверх с сохранением данных. При несовпадении подписи установка
  не запускается, показывается понятная ошибка с предложением удалить старую
  версию и установить APK вручную со страницы релиза.
- Chromecast и Bluetooth-вывод не проверялись на реальных устройствах/приёмнике
  в этом окружении: JVM-тесты покрывают чистые правила `CastPolicy` и
  `SystemAudioOutputs`, сборка/lint/манифест проверяются в CI. Для ручного
  теста нужны телефон с Google Play Services, Chromecast/Google TV в той же
  Wi-Fi сети (проверить обнаружение, подключение, эфир AAC, паузу/стоп/смену
  станции, громкость/mute, отключение/восстановление локального звука,
  взаимодействие с LAN-владельцем и отсутствие Play Services на устройстве
  без сервисов) и Bluetooth-наушники/колонка (проверить список выводов,
  открытие системных настроек и автоматическую маршрутизацию звука). Android
  не позволяет приложению программно переключать A2DP-маршрут — это делает
  система; приложение только показывает подключённые выводы и открывает
  настройки. При активном Chromecast громкость/mute эфира передаются в
  `CastSession` (насколько поддерживает приёмник).

## Лицензии

Код приложения — MIT (как и корневой проект). Шрифт Figtree — SIL OFL 1.1
(`Figtree-OFL.txt`). Названия, логотипы, контент, API и аудиопотоки Radio
Medved / Zoomer Radio принадлежат их правообладателям.
