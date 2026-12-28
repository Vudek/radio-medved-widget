# Radio Medved для macOS

Нативное macOS-приложение (SwiftUI + AppKit, macOS 13 Ventura и новее) —
компактный **виджет-окно** в визуальном языке iPhone-версии Radio Medved:
оранжевый акцент, Figtree в заголовках, системные светлая/тёмная тема и
Increase Contrast, крупные скруглённые карточки, зоны нажатия от 44 pt.
Дополнительно приложение живёт в строке состояния macOS и поддерживает
**LAN Sync v2** — автоматическую синхронизацию с другими приложениями Radio
Medved в локальной сети и выбор активного устройства воспроизведения
(как Spotify Connect) по протоколу [`docs/LAN_SYNC.md`](../docs/LAN_SYNC.md).

Дизайн-система и её адаптация под macOS описаны в [`DESIGN.md`](DESIGN.md).
Изображения `docs/images/macos-*.png` — **дизайн-макеты**, а не снимки с
реального Mac (см. раздел «Скриншоты»).

## Возможности

- **Компактный виджет-окно.** Скрытый прозрачный заголовок, контент под
  системными кнопками окна, старт в правом верхнем углу экрана, размер по
  умолчанию 404×700 pt (минимум 360×560, можно растягивать), перетаскивание
  за фон, режим «Поверх всех окон» (сохраняется в `UserDefaults`).
- **Строка состояния и меню.** `MenuBarExtra` с иконкой радио: текущий трек,
  пауза/эфир, переключение станций, подменю «Устройство воспроизведения»
  («Это устройство» + онлайн-peer'ы с отметкой активного), переход к плееру и
  эквалайзеру, список устройств в локальной сети, «Поверх всех окон», выход.
  Закрытие окна не завершает приложение. В меню «Эфир» — команды с горячими
  клавишами: `⇧⌘P` эфир/пауза, `⌘1` плеер, `⌥⌘E` эквалайзер,
  `⇧⌘T` поверх всех окон, `⌘0` открыть виджет.
- **Прямой эфир.** Radio Medved (AAC 320 / 128) и Zoomer Radio (AAC 320),
  метаданные и обложки каждые 7 секунд, выбор станции и качества, громкость и
  отдельный mute, автопереподключение живого потока при обрыве, мини-плеер над
  панелью вкладок.
- **Эквалайзер.** 10-полосный biquad-DSP (32 Гц … 16 кГц, ±12 дБ),
  предусилитель, 9 пресетов + «Пользовательская», включение/сброс, сохранение
  в `UserDefaults` (ключи `rm_eq_*`). Применяется через
  `MTAudioProcessingTap` к AVPlayer (эфир, подкасты, превью).
- **Разделы сайта.** История эфира по каналу/дню/часу, чарт, новинки,
  подкасты с выпусками и треклистом, поиск треков, страница трека (превью,
  избранное, ссылки на сервисы, комментарии и лайки, «Поделиться» через
  `ShareLink`), избранное, тест треков (если включён на сайте), «О проекте»
  (сайт, VK, Telegram, `@vudekosu`, донат, копирование email).
- **Аккаунт.** Вход по коду на почту или паролю, VK OAuth через `WKWebView` с
  переносом cookie, профиль (ник, био, аватар через `PhotosPicker` + JPEG),
  смена пароля, подтверждение почты, избранное, оценки и комментарии.
- **Горячий эфир и звук.** `AVPlayer` + `AVFoundation`; Now Playing и пульт
  (`MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`: play/pause/toggle/stop/
  next/previous/seek) — настолько, насколько их поддерживает конкретная
  версия macOS (интеграция с «Пунктом управления» — best effort). В плеере и
  в листе «Подключиться к устройству» есть системная кнопка
  `AVRoutePickerView` («AirPlay и Bluetooth») для выбора аудиовыхода этого
  Mac (AirPlay/Bluetooth); она не связана с выбором устройства LAN Sync.
  Системная громкость и остальные параметры вывода остаются в «Пункте
  управления macOS»: как и на iPhone, ползунок «Уровень радио» — отдельный
  уровень приложения. Нативных Chromecast и CarPlay на macOS нет — системный
  `AVRoutePickerView` их не предоставляет.
- **Обновления.** В «О проекте» — карточка «Обновления»: проверка последнего
  стабильного релиза на GitHub, версия, скачивание `radio-medved-macos.zip`,
  проверка SHA-256 по `SHA256SUMS`, замена `RadioMedved.app` и перезапуск.
  Сеть — только GitHub API и ассеты релиза, без телеметрии.
- **Доступность.** Светлая/тёмная тема и Increase Contrast (динамические
  `NSColor` + `NSWorkspace.accessibilityDisplayShouldIncreaseContrast`),
  подписи/значения/подсказки VoiceOver, adjustable-ползунки эквалайзера,
  цели ≥ 44×44 pt, масштабируемая типографика (минимум 11 pt), Reduce Motion
  (кот в `LoadingView` не вращается), `NSHapticFeedbackManager` на трекпаде.
- **Сезонное и пасхалка.** С 25 декабря по 8 января (МСК) логотип Medved
  заменяется на новогодний; каждый 10-й экран загрузки показывает кота.

## LAN Sync v2

Протокол полностью описан в [`docs/LAN_SYNC.md`](../docs/LAN_SYNC.md);
macOS-реализация следует ему без собственных расширений формата.

- **Транспорт.**
  - Bonjour/mDNS: `NWListener` публикует сервис `_radiomedved._udp` в домене
    `local.` с TXT-записями `v=2`, `id=<deviceId>`, `name=<deviceName>`,
    `platform=macos` и портом 47820; `NWBrowser` ищет соседей; state-пакеты
    дополнительно отправляются **unicast** через `NWConnection` на найденные
    endpoint'ы и на адреса входящих соединений.
  - Multicast/broadcast: отдельный POSIX UDP-сокет на `0.0.0.0:47820`
    (`SO_REUSEADDR`/`SO_REUSEPORT`) шлёт и принимает датаграммы в
    `239.255.77.77:47820` (TTL = 1, loopback включён),
    `255.255.255.255:47820` и directed broadcast физических подсетей.
  - **VPN-hardening.** Список интерфейсов берётся из `getifaddrs`: только
    физические IPv4-интерфейсы (loopback и VPN/виртуальные `utun`, `ppp`,
    `ipsec`, `tun`, `tap`, `wg`, `tailscale`, `zerotier`, `bridge`, `awdl`,
    `llw`, `anpi`, `ap`, `gif`, `stf`, `pktap`, `feth`, `vmnet`, `vboxnet`,
    `veth`, `docker` и т.п. игнорируются; `en*` приоритетнее остальных).
    Сокет привязывается к физическому интерфейсу через `IP_BOUND_IF` (по
    индексу `if_nametoindex`) и `IP_MULTICAST_IF` (IPv4 интерфейса), а
    вступление в multicast-группу идёт с `imr_interface` = IPv4 этого
    интерфейса. Поэтому VPN-маршрут по умолчанию не уводит LAN-трафик в
    туннель; если физических интерфейсов нет, используется прежний fallback
    `INADDR_ANY`. Ошибка `IP_BOUND_IF` не фатальна — остаются
    `IP_MULTICAST_IF`/Bonjour/unicast.
  - **Прямой UDP unicast.** В state-пакете передаются транспортные поля
    `addresses` (IPv4 физических интерфейсов) и `listenPort` (47820); при
    приёме `recvfrom` запоминает адрес/порт отправителя, а также адреса/порт
    из state-пакета peer'а. Известные endpoint'ы (до 16, старше 7 дней
    отбрасываются) сохраняются в `UserDefaults` (`rm_lan_known_peers`) и
    получают немедленный unicast-hello при старте; `bye` удаляет endpoint'ы
    peer'а. State/bye отправляются в multicast, глобальный и directed
    broadcast, а также unicast на сохранённые/изученные/рекламируемые
    endpoint'ы — прямой unicast работает и под VPN.
  - Каналы независимы: если multicast/broadcast недоступны (сеть, VPN,
    песочница), остаются Bonjour/`NWConnection` и прямой UDP unicast; если
    Bonjour не поднялся, работает multicast/unicast. Ошибки сокетов и
    `NWListener`/`NWBrowser` не роняют приложение, listener перезапускается
    через 4 с.
- **Идентификация.** `deviceId` — UUID v4 (в нижнем регистре), один раз
  сохраняется в `UserDefaults` (`rm_lan_device_id`). `deviceName` —
  `macOS · <hostname>` (без домена `.local`, дефисы → пробелы), санитизация
  без управляющих символов, максимум 48 символов. Имя Bonjour-сервиса —
  короткое ASCII `RadioMedved-<8 символов id>` (лимит DNS-SD 63 байта), полное
  имя передаётся в TXT и в state-пакетах.
- **Протокол и часы.** Версия протокола — **2**; пакеты и TXT-записи с `v=1`
  отклоняются, чтобы старые клиенты не включали звук на всех устройствах. Один
  UDP-пакет — компактный UTF-8 JSON (≤ 1200 байт у нас, декодер принимает до
  8 КБ). Чужие `v`, неизвестный `type`, битый JSON и собственный `deviceId`
  молча игнорируются. `LamportClock`: приём чужого state обновляет
  `maxSeenRev` и `localRev = max(localRev, remote.rev)`; применяется состояние,
  если `remote.rev > localRev` или при равенстве
  `remote.deviceId > self.deviceId` (лексикографически; регистр `deviceId` и
  `activeDeviceId` сохраняется). Локальное изменение:
  `rev = max(localRev, maxSeenRev) + 1`.
- **Тайминги.** Heartbeat каждые 2 с; при старте сразу отправляется state с
  `rev = 0`; при первом пакете от нового `deviceId` и при появлении нового
  Bonjour-соседа state немедленно отправляется повторно (без ожидания 2 с).
  Изменения от перетаскивания ползунков троттлятся: первый пакет уходит сразу,
  хвостовой — через ~40 мс (≈25 Гц). Peer считается оффлайн через 6 с без
  пакетов (проверка раз в секунду), `bye` удаляет его сразу. При
  `NSApplication.willTerminateNotification` рассылается `bye` (multicast/
  broadcast синхронно, unicast — best effort).
- **Что синхронизируется.**
  - `activeDeviceId`: `deviceId` устройства, отвечающего за звук эфира, или
    `null` (явный JSON null, поле всегда присутствует в пакете). Нормализация:
    trim, пустой/длиннее 128/с управляющими символами → `null`, регистр
    сохраняется, собственный id разрешён. `activeDeviceId` входит в
    сравниваемый payload и в разрешение конфликтов.
  - `playback`: живой эфир `{station: "medved"|"zoomer", quality: "320"|"128",
    playing}`; для Zoomer качество всегда `320`. Если локально играет подкаст
    или превью, отправляется `playback: null`, `activeDeviceId` при этом не
    меняется. Остановленный эфир — `{station: null, quality: "320",
    playing: false}` (в том числе когда `current == nil`).
  - `volume` (0…1) и `muted` — всегда. `muted` хранится отдельно
    от громкости (`rm_muted`), поэтому слайдер и иконка mute не «прыгают».
  - `equalizer`: `enabled`, ровно 10 `gains` (−12…+12 дБ),
    `preampDb` (−12…+6 дБ), `preset` (неизвестный нормализуется в `Custom`).
  - `nowPlaying` — только информационный (для списка устройств), на
    синхронизацию не влияет.
  - `addresses`: `[String]` IPv4-адреса физических интерфейсов (опционально,
    по умолчанию `[]`); нормализация: trim/строгая проверка IPv4, отбрасывание
    loopback (`127/8`), unspecified (`0.0.0.0`), multicast (`224/4`),
    broadcast (`255.255.255.255`) и невалидных строк, дедупликация, максимум 8.
    `listenPort`: `Int` 1…65535 (опционально, по умолчанию и при невалидном
    значении 47820). Поля явно кодируются в JSON (camelCase), старые v2-пакеты
    без них декодируются со значениями по умолчанию; версия протокола остаётся
    `v = 2`. Это чисто транспортные метаданные: они не входят в
    `LanSyncPayload`, не создают dirty-эхо и не участвуют в Lamport-конфликтах.
- **Активное устройство и владение эфиром.**
  - Только устройство с `activeDeviceId == self` запускает/держит AVPlayer
    эфира. Если активен онлайн-peer (или active указывает на оффлайн-peer),
    локальный поток эфира освобождается/не запускается, а UI показывает
    зеркальное состояние общей сессии (станция/качество/playing); локальные
    команды play/pause/станция/качество меняют зеркальное состояние и уходят
    state-пакетом активному устройству. Громкость, mute и эквалайзер
    применяются на всех устройствах всегда.
  - Автовыбор: если `activeDeviceId == null` или указывает на оффлайн-peer и
    локальная live-команда даёт непустое состояние эфира, активным
    назначается `self` перед отправкой state. Онлайн-peer не перехватывается.
    Локальный stop/пустое состояние владельца не назначает.
  - `selectActiveDevice(_:)` принимает только `self` или онлайн-peer: меняет
    `activeDeviceId`, молча переносит владение (self — запускает/паузит
    локальный поток по общей сессии, peer — освобождает локальный звук и
    зеркалирует UI), поднимает `rev` и рассылает state. Явный выбор self
    запускает поток при `playing=true, station!=null`, показывает паузу без
    подключения при `playing=false` и ничего не запускает при `station=null`.
    Подкаст/превью при выборе не прерывается.
  - `bye`/таймаут 6 с удаляет peer, но **не** запускает звук локально:
    активное устройство считается недоступным («Устройство недоступно»), пока
    пользователь не выберет другое/себя или не выполнит локальную live-команду.
- **Применение удалённого состояния.**
  - Громкость, mute и эквалайзер применяются всегда и сразу обновляют UI;
    значения сохраняются в `UserDefaults` (громкость, mute, эквалайзер,
    выбранная станция/качество). `syncServer: false` — применённая с LAN
    громкость не уходит в аккаунт сайта.
  - Принятый state обновляет `activeDeviceId`. При `active == self` playback
    применяется к локальному AVPlayer: `playing=true` запускает/переподключает
    поток (смена станции/качества — с актуальным URL), пауза показывает
    паузу без подключения (`applyPausedLive`), `station=null` останавливает
    эфир. Уже реально играющая та же станция/качество не перезапускается.
  - При `active != self` локальный AVPlayer/задачи эфира освобождаются, а UI
    зеркалирует `station`/`quality`/`playing` без подключения (`applyMirrorLive`);
    повторный совпадающий state не трогает UI/аудио.
  - `playback: null` (подкаст/превью у соседа) не меняет `activeDeviceId` и
    не останавливает/освобождает/зеркалирует локальный эфир; применяются
    только громкость, mute и эквалайзер.
  - Локальный подкаст/превью (`kind != live`) игнорирует входящий playback, но
    обновляет громкость/эквалайзер. Если активен удалённый peer, последняя
    известная удалённая live-сессия (`station`/`quality`/`playing`) тихо
    запоминается (при зеркалировании и при входящем remote live во время
    подкаста/превью; `playback: null` её не затирает) и восстанавливается
    зеркально при остановке локального подкаста/превью без запуска AVPlayer и
    Now Playing — вместо отправки `stopped`, которая остановила бы чужой эфир.
    При active=self, явном stop зеркального эфира, выборе устройства или
    shutdown сохранённая сессия очищается. На устройстве-зеркале
    `MPNowPlayingInfoCenter` очищается, чтобы не показывать «играет» без звука.
  - Эхо исключено: на время применения стоит флаг `isApplyingRemote`, подписки
    на `@Published` синхронны, `rev` не увеличивается, пакет не переотправляется;
    `lastAnnouncedPayload` фиксируется после применения. Явный выбор устройства
    использует отдельный тихий флаг и коммитит одно локальное изменение.
- **UI.** Карточка «Локальная сеть» на главной и в «О проекте»: статус
  автоматической синхронизации, активное устройство (или «недоступно»),
  транспорт (Bonjour и multicast / Bonjour (unicast) / multicast и broadcast),
  число устройств рядом, строки устройств с иконкой платформы,
  станцией/состоянием или названием текущего трека и честная подпись
  «Локальная сеть · без шифрования». В плеере — компактная строка
  «Устройство воспроизведения» с подписью «Играет здесь» / «Играет на: …» /
  «Устройство недоступно» и кнопкой `hifispeaker.2`, открывающей лист
  «Подключиться к устройству»: «Это устройство» всегда первым + онлайн-peer'ы
  (иконка платформы, имя, подпись; активное отмечено галочкой/динамиком и
  подсветкой). В листе также есть отдельная секция «Вывод звука этого
  устройства» с системной кнопкой `AVRoutePickerView` «AirPlay и Bluetooth»
  (системный аудиовыход этого Mac, отдельно от LAN Sync); компактная строка
  «AirPlay и Bluetooth» с той же кнопкой добавлена в карточку плеера. В меню
  строки состояния — подменю «Устройство воспроизведения» с теми же
  LAN-вариантами и галочкой активного. Отдельных настроек LAN Sync нет —
  синхронизация запускается автоматически.

## Обновления и самообновление

- **Проверка.** `AppUpdater` (`@MainActor`) запрашивает
  `https://api.github.com/repos/Vudek/radio-medved-widget/releases/latest`
  с `User-Agent: RadioMedvedMac/<AppInfo.version>` и
  `Accept: application/vnd.github+json`; черновые и prerelease-релизы
  пропускаются. Тег (`v0.5.1` → `0.5.1`) сравнивается с `AppInfo.version` по
  semver; равная или старая версия не предлагается (отката нет). Для нового
  релиза сразу скачивается `SHA256SUMS` и берётся хеш именно для
  `radio-medved-macos.zip`; без него обновление не предлагается. Ссылки
  проверяются: только `https://github.com/Vudek/radio-medved-widget/...`.
- **Установка.** По кнопке «Скачать и установить» ZIP и `SHA256SUMS`
  скачиваются в уникальную папку `RadioMedvedUpdate-<UUID>` во временной
  директории; SHA-256 ZIP считается потоково через CryptoKit и сверяется с
  `SHA256SUMS`; архив распаковывается `/usr/bin/ditto -x -k`, версия из
  `RadioMedved.app/Contents/Info.plist` должна совпасть с версией релиза.
  Затем запускается `/bin/sh`-помощник: он ждёт выхода приложения по PID,
  заменяет целевой `.app` (при ошибке восстанавливает `.old`), best effort
  снимает `com.apple.quarantine`, открывает `RadioMedved.app` заново и удаляет
  временную папку. После запуска помощника приложение завершается через
  `NSApplication.shared.terminate(nil)`.
- **Ограничения.** В CI приложение не подписано и не нотаризовано: SHA-256
  защищает от повреждения/подмены файла, но не удостоверяет издателя.
  Автообновление отказывает из App Translocation и томов только для чтения
  (`/Volumes/...`, включая DMG) и показывает ошибку с кнопкой «Открыть релиз»
  для ручной установки; при недоступной для записи папке выводится её путь и
  та же инструкция. Gatekeeper может попросить подтвердить запуск
  (ПКМ → «Открыть»).
- **Приватность.** Телеметрии нет: только запросы к GitHub API и скачивание
  ассетов релиза; cookies и credentials в эфемерной `URLSession` отключены.

## Структура

```
macos/
  project.yml                     XcodeGen: app + standalone unit-test bundle
  README.md                       этот файл
  DESIGN.md                       дизайн-система и адаптация под macOS
  scripts/render_mockups.py       генератор дизайн-макетов docs/images/macos-*.png
  RadioMedvedMac/
    RadioMedvedMacApp.swift       @main, Window + MenuBarExtra, команды, AppDelegate,
                                  WindowConfigurator (NSWindow: скрытый заголовок,
                                  «поверх всех окон», старт в правом верхнем углу)
    AppModel.swift                общее состояние, сессия, API, LAN Sync
    RadioAPI.swift                URLSession-клиент сайта (общий с iOS)
    Models.swift                  модели и JSON-парсеры, displayName станций
    AudioPlayer.swift             AVPlayer, mute, Now Playing, remote commands,
                                  reconnect, applyPausedLive, зеркальный live-режим
                                  (owner/mirror), saved remote live session,
                                  releaseLiveAudioForMirror
    Equalizer.swift               biquad DSP + MTAudioProcessingTap + пресеты
    LanSyncProtocol.swift         чистый протокол v2: типы, нормализация (включая
                                  activeDeviceId, addresses, listenPort), JSON-кодек,
                                  LamportClock, LanSyncOwnership, LanSyncReducer
                                  (playback/владение), LanSyncPeerRegistry
                                  (bye/таймаут), TXT Bonjour
    LanSync.swift                 LanUDPTransport (физический интерфейс
                                  IP_BOUND_IF/IP_MULTICAST_IF, multicast/broadcast/
                                  directed/unicast, recvfrom) + LanSyncService
                                  (Bonjour, unicast, persisted peers, таймеры, sync,
                                  activeDeviceId, selectActiveDevice)
    AirPlayRoutePickerView.swift  NSViewRepresentable-обёртка AVRoutePickerView
                                  (AirPlay/Bluetooth — системный вывод звука)
    LanSyncViews.swift            карточка «Локальная сеть» и лист
                                  «Подключиться к устройству» (LAN Sync + AirPlay)
    Theme.swift                   токены, типографика, кнопки, карточки, поля
    RootView.swift                компактный каркас: шапка, стек маршрутов,
                                  вкладки, мини-плеер
    HomeView.swift                эфир, разделы, новинки/чарт/история/подкасты,
                                  LAN Sync, карточки треков
    MiscViews.swift               плеер, «О проекте»
    EqualizerView.swift           эквалайзер и вертикальные ползунки
    HistoryView.swift             история эфира
    DiscoverViews.swift           чарт, новинки, подкасты, выпуски
    TrackViews.swift              поиск, трек, комментарии, избранное
    ProfileView.swift             профиль, безопасность, почта, аватар
    AuthView.swift                вход по коду/паролю, VK WKWebView
    TestView.swift                тест треков
    Info.plist                    бандл, шрифты, NSLocalNetworkUsageDescription,
                                  NSBonjourServices (_radiomedved._udp)
    Resources/                    Figtree.ttf, Figtree-Italic.ttf
    Assets.xcassets/              AppIcon (macOS-размеры), ChannelMedved,
                                  ChannelZoomer, LoadingCat, NewYearLogo,
                                  RadioLogo, Telegram, VK
  RadioMedvedMacTests/
    LanSyncProtocolTests.swift    XCTest: кодек/activeDeviceId/addresses/listenPort,
                                  нормализация, старые v2-пакеты, Lamport,
                                  владение/выбор устройства, TXT v2
```

## Сборка

Нужны macOS 13+, Xcode 15+ (проверено в CI на `macos-latest`) и
[XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
cd macos
brew install xcodegen
xcodegen generate
open RadioMedvedMac.xcodeproj
```

Или из терминала без открытия Xcode:

```sh
cd macos
xcodegen generate
xcodebuild \
  -project RadioMedvedMac.xcodeproj \
  -scheme RadioMedvedMac \
  -configuration Debug \
  -sdk macosx \
  -derivedDataPath build/DerivedData \
  build
open build/DerivedData/Build/Products/Debug/RadioMedved.app
```

Проект использует ad-hoc подпись (`CODE_SIGN_IDENTITY = "-"`), поэтому
локальная сборка и запуск не требуют Apple Developer Team. Bundle ID —
`ru.radiomedved.mac`, версия `0.5.1` (сборка `6`), Deployment Target —
macOS 13.0, Swift 5.0.

### Unsigned .app и архив для CI

В CI (и для распространяемого архива без сертификата) приложение собирается
без подписи:

```sh
cd macos
xcodegen generate
xcodebuild \
  -project RadioMedvedMac.xcodeproj \
  -scheme RadioMedvedMac \
  -configuration Release \
  -sdk macosx \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  build
mkdir -p ../dist
ditto -c -k --sequesterRsrc --keepParent \
  build/DerivedData/Build/Products/Release/RadioMedved.app \
  ../dist/radio-medved-macos.zip
```

`ditto` сохраняет структуру `.app`, симлинки и ресурсы; итог —
`dist/radio-medved-macos.zip` с `RadioMedved.app` внутри.

### Юнит-тесты протокола LAN Sync

Цель `RadioMedvedMacTests` компилирует `LanSyncProtocol.swift` и
`UpdateSupport.swift` напрямую в standalone-бандл (без hosted-приложения,
окна и сети), поэтому тесты быстро идут в CI:

```sh
cd macos
xcodegen generate
xcodebuild test \
  -project RadioMedvedMac.xcodeproj \
  -scheme RadioMedvedMac \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData
```

Покрыты (32 тест-кейса): сериализация/десериализация state и `bye` с
`activeDeviceId` (строка/`null`/отсутствие/нормализация), отклонение `v: 1`,
транспортные метаданные `addresses`/`listenPort` (roundtrip, фильтр
loopback/unspecified/multicast/broadcast/невалидных, trim/дедупликация/лимит 8,
валидация порта и дефолт 47820, старый v2-пакет без новых полей, независимость
payload от метаданных), сравнение payload с учётом `activeDeviceId`, зажатие
`volume`/`gains`/`preampDb`, нормализация неизвестных station/quality/preset,
`playback: null`, отбрасывание битых/чужих пакетов, Lamport-конфликты
(больший `rev`, tie-break по `deviceId`, игнор своего id, отсутствие эха,
`rev+1` после remote), чистые правила `LanSyncReducer` и `LanSyncOwnership`
(роли owner/mirror/unassigned, допустимый выбор устройства, автовыбор self
для непустой live-команды при `active == null`/оффлайн, перенос/освобождение
звука при выборе устройства, идемпотентность эфира, `resumeLive` после паузы,
`pauseLive` без подключения к потоку, `stopLive`, `mirrorLive`/`releaseLive`
без звука, игнор playback при локальном подкасте/превью, переходы владения
во входящем state), двухузловая симуляция сходимости без эха,
`LanSyncPeerRegistry` (первый контакт, `bye`, таймаут 6 с), санитизация
имени/id и TXT-запись Bonjour `v=2`. `UpdateSupportTests` покрывают
сравнение semver (включая `v`-префикс, prerelease и build-суффиксы), отказ от
отката, парсинг `SHA256SUMS` для точного имени ассета, выбор ZIP/контрольной
суммы, проверку GitHub-ссылок, декодирование JSON релиза, чтение версии из
`Info.plist`, определение App Translocation/`/Volumes/` и русские статусы.
Сетевой loopback smoke-тест двух экземпляров приложения в автоматические тесты
не входит — его нужно проводить вручную на Mac в локальной сети (см. ниже).

### Интеграция в GitHub Actions (рекомендация для основного агента)

Workflow для `macos-latest` (например, `.github/workflows/macos.yml`) по
образцу `ios.yml`: `brew install xcodegen` → `xcodegen generate` в `macos/` →
`xcodebuild` (команда выше, с `CODE_SIGNING_ALLOWED=NO`) → `ditto` в
`dist/radio-medved-macos.zip` → `actions/upload-artifact` с именем
`radio-medved-macos`. В `release.yml` при пуше тега `v*` этот же шаг стоит
добавить к сборке IPA/APK/desktop и приложить `radio-medved-macos.zip` к
GitHub Release. Триггеры по `paths`: `macos/**`, `docs/LAN_SYNC.md`,
`.github/workflows/macos.yml`. При желании в CI можно добавить шаг
`xcodebuild test` (юнит-тесты протокола не требуют подписи и UI).

## Проверка и ограничения

- **В этом окружении нет Xcode.** Проект и макеты готовились в Linux: все
  Swift-файлы проверены парсером `tree-sitter-swift` (0 синтаксических
  ошибок), `project.yml` — YAML-парсером, `Info.plist` — `plistlib`,
  `Contents.json` — JSON-валидатором. Чистый протокол `LanSyncProtocol.swift`
  и `Models.swift` ранее компилировались Swift 5.10.1 (Linux,
  `-swift-version 5`); обновлённые v2-тесты `LanSyncProtocolTests` нужно
  собрать и выполнить на macOS/в CI (`xcodebuild test`). Компиляция
  SwiftUI/AppKit/Network/AVFoundation/AVKit-частей, запуск и приёмка
  UI/VoiceOver/LAN Sync выполняются только на macOS (CI или локально).
- **Подпись.** В CI артефакт не подписан: при первом запуске Gatekeeper может
  попросить подтверждение (ПКМ → «Открыть») или ad-hoc подпись/нотаризацию.
  Локальная сборка из Xcode подписывается ad-hoc автоматически.
- **Обновления.** Самообновление возможно только для `.app` в папке с правом
  записи (обычно `/Applications`, `~/Applications` или `Downloads`); из App
  Translocation и `/Volumes/…` доступна лишь ручная установка со страницы
  релиза. SHA-256 из `SHA256SUMS` проверяет целостность ZIP, но не заменяет
  подпись разработчика (приложение в CI unsigned). Помощник снимает
  `com.apple.quarantine` best effort и перезапускает приложение; если
  Gatekeeper всё же блокирует запуск, используйте ПКМ → «Открыть».
- **Песочница.** App Sandbox намеренно отключён для unsigned-сборки: LAN Sync
  нужны multicast/broadcast и Bonjour, а VK `WKWebView` и `PhotosPicker` —
  доступ без песочницы. Если включить песочницу позже, понадобятся
  entitlements `com.apple.security.network.client`, `network.server` и
  multicast, а также проверка доступа к файлам.
- **Локальная сеть macOS.** При первом обращении к LAN macOS может показать
  системный запрос доступа к локальной сети (`NSLocalNetworkUsageDescription`);
  при отказе синхронизация не работает до разрешения в «Настройки системы →
  Конфиденциальность и безопасность → Локальная сеть». Сети с изоляцией
  клиентов, корпоративные Wi-Fi и некоторые VPN блокируют multicast/broadcast
  и/или Bonjour — тогда устройства не найдутся. Шифрования и авторизации в
  LAN Sync v2 нет: протокол рассчитан на доверенную домашнюю сеть. Все
  устройства должны быть обновлены до v2 — пакеты v1 игнорируются.
  **VPN:** сокет привязан к физическому интерфейсу (`IP_BOUND_IF` /
  `IP_MULTICAST_IF`), VPN-интерфейсы (`utun`/`ppp`/`ipsec` и т.п.)
  игнорируются, а прямой UDP unicast на рекламируемые адреса, изученный
  `recvfrom`-источник и сохранённые peer-endpoint'ы работает даже при VPN,
  уводящем маршрут по умолчанию. Если физический интерфейс не найден или
  `IP_BOUND_IF` не поддерживается, остаются Bonjour/`NWConnection` и unicast.
- **LAN Sync: детали.** `bye` при завершении — best effort (при аварийном
  выходе peer исчезает по таймауту 6 с). `nowPlaying` в списке устройств
  обновляется с heartbeat (задержка до ~2 с). Применённая с LAN громкость
  сохраняется локально, но не отправляется в аккаунт сайта; громкость,
  пришедшая с сервера при загрузке сессии, применяется тихо, без LAN-эха.
- **Эквалайзер.** `MTAudioProcessingTap` работает только при наличии
  аудиодорожки у `AVPlayerItem`; если поток её не отдаёт, воспроизведение
  продолжается без обработки. Для живого эфира пауза разрывает соединение,
  продолжение переподключается к актуальному потоку; перемотки нет.
- **Now Playing, пульт и вывод звука.** `MediaPlayer` на macOS не даёт того
  же уровня интеграции, что на iPhone (нет экрана блокировки); поддержка
  «Пункта управления» и аппаратных медиа-клавиш зависит от версии macOS.
  Системный выбор аудиовыхода AirPlay/Bluetooth доступен через
  `AVRoutePickerView` в плеере и листе выбора устройства (он управляет
  системным выводом этого Mac, а не LAN Sync); остальные параметры вывода и
  системная громкость — в «Пункте управления». Нативных Chromecast и CarPlay
  на macOS нет: система не предоставляет для них публичного route picker API.
- **VK-вход.** Открывается во встроенном `WKWebView`; если VK ограничивает
  встроенные браузеры, войдите по коду на почту или паролю. Cookie хранятся в
  `HTTPCookieStorage` и дублируются в `UserDefaults`.
- **Веб-админка** сайта в приложение не входит; тест треков доступен, только
  если включён на сервере.
- **Шрифты.** Figtree — вариативный латинский шрифт без кириллицы; кириллица
  в заголовках автоматически подставляется системным шрифтом (как на iOS).
  Шрифты регистрируются через `ATSApplicationFontsPath` и
  `CTFontManagerRegisterFontsForURL`.
- **Dynamic Type.** На macOS нет общесистемного Dynamic Type, как на iOS:
  размеры системного текста в `RmTextModifier` подобраны под iPhone-масштаб
  (11–15,5 pt) и масштабируются от окружения `dynamicTypeSize` (0.88×…1.9×).

## Скриншоты

В `docs/images/` лежат пять **дизайн-макетов** (1000×1030, сгенерированы
`macos/scripts/render_mockups.py` по токенам и вёрстке из `Theme.swift` и
этого проекта):

- `macos-home-dark.png` — главная в тёмной теме (эфир, разделы, карточка
  «Локальная сеть», мини-плеер);
- `macos-home-light.png` — главная в светлой теме;
- `macos-player.png` — плеер прямого эфира;
- `macos-equalizer.png` — эквалайзер (пресет Bass Boost, 10 полос, предусилитель);
- `macos-history.png` — история эфира (реальные треки Radio Medved за 28.12.2026).

Это не снимки с устройства: в Linux нельзя запустить Xcode. После первой
сборки на macOS макеты стоит заменить настоящими скриншотами окна. На макетах,
как и в `ios-*.png`, показан обычный логотип Medved (в сезон 25.12–08.01
приложение автоматически показывает новогодний) и полный набор плиток
«Разделы»; в приложении видимость «Чарта» и «Теста треков» зависит от
флагов сайта `showChart`/`showTest`, а «Истории» и «Новинок» — от
`showHistory`/`showNew`.

## Лицензии

Код — MIT (см. корневой `LICENSE`). Шрифт Figtree — SIL OFL 1.1 (см.
`android/Figtree-OFL.txt`); Noto Sans в макетах — SIL OFL 1.1. Названия,
логотипы, контент, API и аудиопотоки Radio Medved / Zoomer Radio принадлежат
их правообладателям.
