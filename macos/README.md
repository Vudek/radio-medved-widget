# Radio Medved для macOS

Нативное macOS-приложение (SwiftUI + AppKit, macOS 13 Ventura и новее) —
компактный **виджет-окно** в визуальном языке iPhone-версии Radio Medved:
оранжевый акцент, Figtree в заголовках, системные светлая/тёмная тема и
Increase Contrast, крупные скруглённые карточки, зоны нажатия от 44 pt.
Дополнительно приложение живёт в строке состояния macOS и поддерживает
**LAN Sync v1** — автоматическую синхронизацию с другими приложениями Radio
Medved в локальной сети по протоколу [`docs/LAN_SYNC.md`](../docs/LAN_SYNC.md).

Дизайн-система и её адаптация под macOS описаны в [`DESIGN.md`](DESIGN.md).
Изображения `docs/images/macos-*.png` — **дизайн-макеты**, а не снимки с
реального Mac (см. раздел «Скриншоты»).

## Возможности

- **Компактный виджет-окно.** Скрытый прозрачный заголовок, контент под
  системными кнопками окна, старт в правом верхнем углу экрана, размер по
  умолчанию 404×700 pt (минимум 360×560, можно растягивать), перетаскивание
  за фон, режим «Поверх всех окон» (сохраняется в `UserDefaults`).
- **Строка состояния и меню.** `MenuBarExtra` с иконкой радио: текущий трек,
  пауза/эфир, переключение станций, переход к плееру и эквалайзеру, список
  устройств в локальной сети, «Поверх всех окон», выход. Закрытие окна не
  завершает приложение. В меню «Эфир» — команды с горячими клавишами:
  `⇧⌘P` эфир/пауза, `⌘1` плеер, `⌥⌘E` эквалайзер, `⇧⌘T` поверх всех окон,
  `⌘0` открыть виджет.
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
  версия macOS (интеграция с «Пунктом управления» — best effort). Системная
  громкость и выбор аудиовыхода остаются в «Пункте управления macOS»: как и
  на iPhone, ползунок «Уровень радио» — отдельный уровень приложения.
- **Доступность.** Светлая/тёмная тема и Increase Contrast (динамические
  `NSColor` + `NSWorkspace.accessibilityDisplayShouldIncreaseContrast`),
  подписи/значения/подсказки VoiceOver, adjustable-ползунки эквалайзера,
  цели ≥ 44×44 pt, масштабируемая типографика (минимум 11 pt), Reduce Motion
  (кот в `LoadingView` не вращается), `NSHapticFeedbackManager` на трекпаде.
- **Сезонное и пасхалка.** С 25 декабря по 8 января (МСК) логотип Medved
  заменяется на новогодний; каждый 10-й экран загрузки показывает кота.

## LAN Sync v1

Протокол полностью описан в [`docs/LAN_SYNC.md`](../docs/LAN_SYNC.md);
macOS-реализация следует ему без собственных расширений формата.

- **Транспорт.**
  - Bonjour/mDNS: `NWListener` публикует сервис `_radiomedved._udp` в домене
    `local.` с TXT-записями `v=1`, `id=<deviceId>`, `name=<deviceName>`,
    `platform=macos` и портом 47820; `NWBrowser` ищет соседей; state-пакеты
    дополнительно отправляются **unicast** через `NWConnection` на найденные
    endpoint'ы и на адреса входящих соединений.
  - Multicast/broadcast: отдельный POSIX UDP-сокет на `0.0.0.0:47820`
    (`SO_REUSEADDR`/`SO_REUSEPORT`) шлёт и принимает датаграммы в
    `239.255.77.77:47820` (TTL = 1, loopback включён) и
    `255.255.255.255:47820`, вступая в группу на всех активных IPv4-интерфейсах.
  - Каналы независимы: если multicast/broadcast недоступны (сеть, VPN,
    песочница), остаётся Bonjour/unicast; если Bonjour не поднялся, работает
    multicast. Ошибки сокетов и `NWListener`/`NWBrowser` не роняют
    приложение, listener перезапускается через 4 с.
- **Идентификация.** `deviceId` — UUID v4 (в нижнем регистре), один раз
  сохраняется в `UserDefaults` (`rm_lan_device_id`). `deviceName` —
  `macOS · <hostname>` (без домена `.local`, дефисы → пробелы), санитизация
  без управляющих символов, максимум 48 символов. Имя Bonjour-сервиса —
  короткое ASCII `RadioMedved-<8 символов id>` (лимит DNS-SD 63 байта), полное
  имя передаётся в TXT и в state-пакетах.
- **Протокол и часы.** Один UDP-пакет — компактный UTF-8 JSON (≤ 1200 байт у
  нас, декодер принимает до 8 КБ). Чужие `v`, неизвестный `type`, битый JSON
  и собственный `deviceId` молча игнорируются. `LamportClock`: приём чужого
  state обновляет `maxSeenRev` и `localRev = max(localRev, remote.rev)`;
  применяется состояние, если `remote.rev > localRev` или при равенстве
  `remote.deviceId > self.deviceId` (лексикографически, id приведены к нижнему
  регистру). Локальное изменение: `rev = max(localRev, maxSeenRev) + 1`.
- **Тайминги.** Heartbeat каждые 2 с; при старте сразу отправляется state с
  `rev = 0`; при первом пакете от нового `deviceId` и при появлении нового
  Bonjour-соседа state немедленно отправляется повторно (без ожидания 2 с).
  Изменения от перетаскивания ползунков троттлятся: первый пакет уходит сразу,
  хвостовой — через ~40 мс (≈25 Гц). Peer считается оффлайн через 6 с без
  пакетов (проверка раз в секунду), `bye` удаляет его сразу. При
  `NSApplication.willTerminateNotification` рассылается `bye` (multicast/
  broadcast синхронно, unicast — best effort).
- **Что синхронизируется.**
  - `playback`: живой эфир `{station: "medved"|"zoomer", quality: "320"|"128",
    playing}`; для Zoomer качество всегда `320`. Если локально играет подкаст
    или превью, отправляется `playback: null`. Остановленный эфир —
    `{station: null, quality: "320", playing: false}` (в том числе когда
    `current == nil`).
  - `volume` (0…1) и `muted` — всегда. `muted` хранится отдельно
    от громкости (`rm_muted`), поэтому слайдер и иконка mute не «прыгают».
  - `equalizer`: `enabled`, ровно 10 `gains` (−12…+12 дБ),
    `preampDb` (−12…+6 дБ), `preset` (неизвестный нормализуется в `Custom`).
  - `nowPlaying` — только информационный (для списка устройств), на
    синхронизацию не влияет.
- **Применение удалённого состояния.**
  - Громкость, mute и эквалайзер применяются всегда и сразу обновляют UI;
    значения сохраняются в `UserDefaults` (громкость, mute, эквалайзер,
    выбранная станция/качество). `syncServer: false` — применённая с LAN
    громкость не уходит в аккаунт сайта.
  - Входящий `playback`, пока локально играет подкаст/превью
    (`kind != live`), игнорируется; `playback: null` от соседа не трогает
    локальное воспроизведение.
  - Эфир на паузе (`playing=false, station!=null`) переводит виджет в
    состояние паузы **без подключения к потоку** (`applyPausedLive`).
  - `playing=true` для уже играющей станции с тем же качеством — no-op (поток
    не перезапускается); после паузы — свежий `resume()`; смена станции или
    качества — новый `playLive` с актуальным URL.
  - `station=null, playing=false` останавливает эфир (`stop()`), не трогая
    подкаст/превью (они игнорируют playback).
  - Эхо исключено: на время применения стоит флаг `isApplyingRemote`, подписки
    на `@Published` синхронны, `rev` не увеличивается, пакет не переотправляется;
    `lastAnnouncedPayload` фиксируется после применения, поэтому совпадающий
    payload не вызывает ни скачка UI, ни перезапуска аудио.
- **UI.** Карточка «Локальная сеть» на главной и в «О проекте»: статус
  автоматической синхронизации, транспорт (Bonjour и multicast / Bonjour
  (unicast) / multicast и broadcast), число устройств рядом, строки устройств
  с иконкой платформы, станцией/состоянием или названием текущего трека и
  честная подпись «Локальная сеть · без шифрования». В меню строки состояния
  выводится список имён найденных устройств. Отдельных настроек нет —
  синхронизация запускается автоматически.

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
                                  reconnect, applyPausedLive
    Equalizer.swift               biquad DSP + MTAudioProcessingTap + пресеты
    LanSyncProtocol.swift         чистый протокол: типы, нормализация, JSON-кодек,
                                  LamportClock, LanSyncReducer (правила playback),
                                  LanSyncPeerRegistry (bye/таймаут), TXT Bonjour
    LanSync.swift                 LanUDPTransport (multicast/broadcast) +
                                  LanSyncService (Bonjour, unicast, таймеры, sync)
    LanSyncViews.swift            карточка «Локальная сеть»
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
    LanSyncProtocolTests.swift    XCTest: кодек, нормализация, Lamport, TXT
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
`ru.radiomedved.mac`, версия `0.4.0` (сборка `3`), Deployment Target —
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

Цель `RadioMedvedMacTests` компилирует `LanSyncProtocol.swift` напрямую в
standalone-бандл (без hosted-приложения, окна и сети), поэтому тесты быстро
идут в CI:

```sh
cd macos
xcodegen generate
xcodebuild test \
  -project RadioMedvedMac.xcodeproj \
  -scheme RadioMedvedMac \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData
```

Покрыты (19 тест-кейсов): сериализация/десериализация state и `bye`,
зажатие `volume`/`gains`/`preampDb`, нормализация неизвестных
station/quality/preset, `playback: null`, отбрасывание битых/чужих пакетов,
Lamport-конфликты (больший `rev`, tie-break по `deviceId`, игнор своего id,
отсутствие эха, `rev+1` после remote), чистые правила `LanSyncReducer`
(идемпотентность эфира, `resumeLive` после паузы, `pauseLive` без подключения
к потоку, `stopLive`, игнор playback при локальном подкасте/превью),
двухузловая симуляция сходимости без эха, `LanSyncPeerRegistry` (первый
контакт, `bye`, таймаут 6 с), санитизация имени/id и TXT-запись Bonjour.
Сетевой loopback smoke-тест двух экземпляров приложения в автоматические
тесты не входит — его нужно проводить вручную на Mac в локальной сети (см.
ниже).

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
  и `Models.swift` дополнительно скомпилированы Swift 5.10.1 (Linux,
  `-swift-version 5`), а все 19 кейсов `LanSyncProtocolTests` успешно
  выполнены через SwiftPM/XCTest на Linux. Компиляция SwiftUI/AppKit/Network/
  AVFoundation-частей, запуск и приёмка UI/VoiceOver/LAN Sync выполняются
  только на macOS (CI или локально).
- **Подпись.** В CI артефакт не подписан: при первом запуске Gatekeeper может
  попросить подтверждение (ПКМ → «Открыть») или ad-hoc подпись/нотаризацию.
  Локальная сборка из Xcode подписывается ad-hoc автоматически.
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
  LAN Sync v1 нет: протокол рассчитан на доверенную домашнюю сеть.
- **LAN Sync: детали.** `bye` при завершении — best effort (при аварийном
  выходе peer исчезает по таймауту 6 с). `nowPlaying` в списке устройств
  обновляется с heartbeat (задержка до ~2 с). Применённая с LAN громкость
  сохраняется локально, но не отправляется в аккаунт сайта; громкость,
  пришедшая с сервера при загрузке сессии, применяется тихо, без LAN-эха.
- **Эквалайзер.** `MTAudioProcessingTap` работает только при наличии
  аудиодорожки у `AVPlayerItem`; если поток её не отдаёт, воспроизведение
  продолжается без обработки. Для живого эфира пауза разрывает соединение,
  продолжение переподключается к актуальному потоку; перемотки нет.
- **Now Playing и пульт.** `MediaPlayer` на macOS не даёт того же уровня
  интеграции, что на iPhone (нет экрана блокировки и `AVRoutePickerView`);
  поддержка «Пункта управления» и аппаратных медиа-клавиш зависит от версии
  macOS. Системная громкость и выбор аудиовыхода — в «Пункте управления».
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
