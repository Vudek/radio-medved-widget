# Radio Medved для iOS

Нативное универсальное приложение для iPhone и iPad (SwiftUI, AVFoundation,
MediaPlayer) — зеркало Android-версии, оформленное по Apple Human Interface
Guidelines с сохранением бренда Radio Medved (оранжевый акцент, Figtree в
заголовках, тёмная и светлая тема). Дизайн-токены, контрастность, результаты
аудита и iPad-адаптация собраны в [`DESIGN.md`](DESIGN.md).
Скриншоты-макеты (включая iPad) и общая галерея всех приложений — в
[`../docs/GALLERY.md`](../docs/GALLERY.md) (изображения iOS/iPad честно
помечены как дизайн-макеты до сборки на macOS).

## Возможности

- **Прямой эфир**: Radio Medved (AAC 320 / 128) и Zoomer Radio (AAC 320),
  метаданные и обложки каждые 7 секунд, выбор качества и уровня радио.
- **Нативный интерфейс**: на iPhone — `TabView` с пятью вкладками; на iPad в
  regular width — постоянная левая панель с теми же пятью вкладками (подписи в
  широком окне, иконочная рейка в портрете и узком Split View) и мини-плеер в
  нижней части контента. В каждой вкладке свой `NavigationStack`, системные
  заголовки/тулбары, свайп назад, лист входа с VK-переходом внутри,
  `.searchable`-поиск, `Form`/`List` в профиле и списках.
- **iPad (универсальная сборка)**: `TARGETED_DEVICE_FAMILY = 1,2`, все
  ориентации iPad (включая вверх ногами), поддержка Split View, Slide Over и
  Stage Manager (`UIRequiresFullScreen = false`). В широком окне главная
  показывает двухколоночную шапку (эфир + разделы) и многоколоночные сетки;
  история, чарт, новинки, подкасты, поиск и избранное переходят на
  адаптивные `LazyVGrid`-карточки; плеер становится двухпанельным
  (обложка/трек слева, управление/громкость/качество справа); эквалайзер —
  две колонки (управление и широкие полосы); «О проекте» — широкие карточки
  и сетка ссылок. В compact width iPad автоматически возвращается к
  iPhone-раскладке без потери функций.
- **Доступность**: Dynamic Type, светлая/тёмная тема и Increase Contrast,
  контраст текста ≥ 4.5:1, зоны нажатия ≥ 44×44 pt, подписи VoiceOver,
  adjustable-ползунки эквалайзера, тактильная обратная связь, отсутствие
  автовоспроизведения в тесте.
- **Фон и системное управление**: AVAudioSession `.playback`,
  `UIBackgroundModes: audio`, Now Playing (`MPNowPlayingInfoCenter`) с
  обложкой, экран блокировки, пульт и гарнитура (`MPRemoteCommandCenter`:
  play/pause/toggle/stop/next/previous/seek), выбор аудиовыхода
  (`AVRoutePickerView`), пауза при прерывании/отключении наушников,
  автопереподключение живого потока при обрыве.
- **10-полосный эквалайзер**: собственный biquad-DSP (32 Гц…16 кГц, ±12 дБ),
  предусилитель, пресеты (Flat, Bass Boost, Club, Electronic, Pop, Rock,
  Vocal, Acoustic, Lo-fi), включение/выключение и сохранение настроек.
  Применяется через `MTAudioProcessingTap` к аудио AVPlayer (эфир, подкасты,
  превью) и дублирует логику Android-версии.
- **Функции сайта**: история эфира по дням/часам, чарт, новинки, подкасты с
  выпусками, поиск треков, страница трека (превью, ссылки на музыкальные
  сервисы, избранное, комментарии и лайки), «О проекте», донат и контакты.
- **Аккаунт**: вход по коду на почту и паролю, VK OAuth через WKWebView с
  переносом cookie, профиль (ник, био, аватар через PhotosPicker), смена
  пароля, подтверждение почты, избранное, мои оценки и комментарии. Сессия
  хранится в `HTTPCookieStorage`.
- **Тест треков**: оценки 1–5, реакции, история оценок (если раздел включён);
  при пустой сессии есть повторный запуск, при ожидании/кулдауне показывается
  понятное сообщение.
- **Надёжность аудио**: пауза во время загрузки отменяет отложенный запуск;
  превью/выпуски корректно перезапускаются после окончания или ошибки; смена
  качества на паузе применяется при следующем воспроизведении; обложка и
  локальный логотип не перетираются устаревшими ответами.
- **Настройки сайта**: видимость истории, чарта, новинок и теста на главной
  учитывает `showHistory`/`showChart`/`showNew`/`showTest`.
- **Локальная сеть (LAN Sync v2)**: автоматическая синхронизация между
  приложениями Radio Medved в одной LAN по протоколу `docs/LAN_SYNC.md` —
  станция (`medved`/`zoomer`), качество, play/pause/stop эфира, громкость,
  mute, 10-полосный эквалайзер (полосы, предусилитель, пресет, включение) и
  **активное устройство воспроизведения** (`activeDeviceId`, `v: 2`).
  Звук эфира идёт только на выбранном устройстве: в плеере есть
  Spotify-Connect-подобная кнопка и карточка «Устройство воспроизведения» с
  подписью «Играет здесь» / «Играет на: …», открывающая лист
  «Подключиться к устройству» со списком «Это устройство» + онлайн-peer'ов
  (активная строка выделена зелёным, для оффлайн-активного показывается
  «Устройство недоступно»). Остальные устройства работают как пульт: меняют
  общую станцию/качество/play-pause без запуска AVPlayer и без активной
  AVAudioSession, не перебивают системный Now Playing; при потере владения
  локальный поток немедленно освобождается. Если `activeDeviceId == null` или
  указывает на оффлайн-peer, первая локальная команда эфира сама назначает
  активным это устройство. Подкасты и превью остаются локальными
  (`playback: null`) и не перебивают чужой эфир; последняя зеркальная
  live-сессия запоминается, и после остановки локального подкаста/превью на
  не-активном устройстве она тихо восстанавливается в UI без запуска звука и
  без отправки stop владельцу (явный stop на зеркальном эфире по-прежнему
  останавливает общий эфир). Транспорт: Bonjour
  `_radiomedved._udp` (TXT `v=2`; `NetService` + `NWBrowser` + unicast UDP
  через `NWConnection`/`NWListener`; пакеты и TXT с `v=1` игнорируются) и
  дополнительный multicast/broadcast UDP 47820 (при недоступности multicast на
  iOS ошибки игнорируются, Bonjour продолжает работать). Lamport `rev`,
  tie-break по `deviceId`, heartbeat 2 с, троттлинг ~40 мс, таймаут peer 6 с,
  `bye` при корректном завершении; удалённые изменения применяются без эха и
  без лишнего перезапуска потока. В «О проекте» есть карточка «Локальная
  сеть · без шифрования» с активным устройством, списком найденных устройств и
  текущим треком. `NSLocalNetworkUsageDescription` и `NSBonjourServices`
  добавлены в `Info.plist`; `deviceId` хранится в `UserDefaults`.
- **Сезонное и пасхалка**: с 25 декабря по 8 января (МСК) показывается
  новогодний логотип Medved; в каждом 10-м `LoadingView` вместо спиннера
  крутится кот (при Reduce Motion — статичный). В «О проекте» —
  фирменные иконки VK/Telegram и строка «Связь с разработчиком» со ссылкой
  [@vudekosu](https://t.me/vudekosu).
- **Доступность**: VoiceOver-подписи мини-плеера с исполнителем и состоянием,
  скрытые комментарии озвучиваются, позиция/лайки чарта, целевые зоны 44×44 pt.

## Структура

```
ios/
  project.yml                 конфиг XcodeGen
  RadioMedved/
    RadioMedvedApp.swift      точка входа SwiftUI
    AppModel.swift            общее состояние, API, авторизация
    RadioAPI.swift            URLSession-клиент всех эндпоинтов сайта
    Models.swift              модели и JSON-парсеры
    AudioPlayer.swift         AVPlayer, Now Playing, remote commands, reconnect
    Equalizer.swift           biquad DSP + MTAudioProcessingTap + пресеты
    LanSync.swift             LAN Sync v2: протокол, activeDeviceId, Lamport, Bonjour/UDP, UI-пиры
    Theme.swift               цвета, Figtree, общие компоненты и adaptive-хелперы
    RootView.swift            навигация, вкладки/панель iPad, мини-плеер
    HomeView.swift            эфир и главная
    HistoryView.swift         история эфира
    DiscoverViews.swift       чарт, новинки, подкасты
    TrackViews.swift          поиск, трек, избранное
    ProfileView.swift         профиль и безопасность
    AuthView.swift            вход и VK WebView
    TestView.swift            тест треков
    EqualizerView.swift       эквалайзер
    MiscViews.swift           плеер и «О проекте»
    Info.plist                фоновая аудиосессия, шрифты, ориентации iPad
    Resources/                Figtree.ttf / Figtree-Italic.ttf
    Assets.xcassets           иконка, логотипы, NewYearLogo, LoadingCat, VK/Telegram
  DESIGN.md                   дизайн-система, токены и аудит по Apple HIG
  README.md
```

## Сборка

Локально нужен macOS с Xcode и [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
cd ios
brew install xcodegen
xcodegen generate
open RadioMedved.xcodeproj
```

### GitHub Actions (IPA)

Workflow `.github/workflows/ios.yml` (**iOS IPA**) запускается вручную
(`workflow_dispatch`), на push в `main` с изменениями в `ios/` и в PR. Он
собирает **unsigned IPA** на `macos-latest`:

```sh
xcodebuild -project RadioMedved.xcodeproj -scheme RadioMedved \
  -configuration Release -sdk iphoneos -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" build
```

Результат — artifact **radio-medved-ios** (`radio-medved-ios.ipa`). Workflow
`.github/workflows/release.yml` при пуше тега `v*` также собирает IPA и
прикладывает `radio-medved-ios.ipa` к GitHub Release вместе с Windows, Linux,
Android и `SHA256SUMS`.

### Подпись и установка

IPA в CI не подписан (нет сертификата/профиля Apple). Установить его можно
через AltStore / SideStore / Sideloadly / TrollStore с переподписью своим
Apple ID, либо собрать подписанную версию в Xcode, выбрав свою команду
(Development Team) в настройках таргета. Bundle ID — `ru.radiomedved.app`.

## Скриншоты

Дизайн-макеты iPhone (тёмная/светлая главная, плеер, эквалайзер, тест треков)
и iPad (`ipad-home-dark.png`, `ipad-home-light.png`, `ipad-player.png`,
`ipad-equalizer.png`, `ipad-discover.png` — альбомная и портретная раскладки,
тёмная и светлая темы) лежат в `../docs/images/`, реальные скриншоты
Android/desktop и общая галерея — в
[`../docs/GALLERY.md`](../docs/GALLERY.md). Все изображения iOS/iPad — это
дизайн-макеты (HTML/CSS → PNG), а не снимки с устройства; после сборки в
Xcode их стоит заменить настоящими скриншотами симулятора iPad и iPhone.

## Ограничения

- MTAudioProcessingTap работает с аудиодорожкой AVPlayer; если поток не отдаёт
  дорожку для обработки, воспроизведение продолжается без эквалайзера.
  В `Equalizer.swift` учтены обе сигнатуры `MTAudioProcessingTapCreate`:
  старая (`Unmanaged`) и новая из Xcode 26 / Swift 6.2 (`MTAudioProcessingTap?`).
- Поток живой, без перемотки; пауза эфира останавливает соединение, продолжение
  переподключается к актуальному эфиру.
- Админ-панель сайта в приложение не входит.
- В Linux-окружении нет Xcode/симулятора: Swift-файлы проверены парсером,
  ресурсы — валидатором, но полная компиляция и приёмка VoiceOver/Dynamic
  Type/ландшафта выполняются в GitHub Actions macOS и на устройстве.
- iPad-раскладка не проверялась в симуляторе на Linux: портрет/ландшафт,
  переворот вверх ногами, Split View (1/2, 1/3, 2/3), Slide Over, Stage
  Manager, переход regular ↔ compact при изменении окна, внешняя клавиатура и
  VoiceOver на iPad требуют ручной приёмки после сборки на macOS.
- iPad-макеты в `docs/images/ipad-*.png` — дизайн-макеты по текущей вёрстке
  SwiftUI, а не реальные скриншоты устройства.
- LAN Sync v2 не проверялся в работе на двух устройствах/в симуляторе в
  Linux-окружении: при первом запуске iOS/iPadOS запросит разрешение на
  локальную сеть, multicast/broadcast на Apple-платформах может требовать
  отдельный entitlement (поэтому основной путь — Bonjour + unicast), протокол
  без шифрования и рассчитан на доверенную домашнюю сеть. Нужна проверка
  сборки в GitHub Actions macOS и ручной smoke-тест двух-трёх экземпляров
  (iPhone/iPad + macOS/desktop/Android) в одной сети: выбор активного
  устройства переносит звук, команды с пульта доходят до активного, подкаст на
  одном устройстве не перебивает эфир, `v: 1` игнорируется.

## Лицензии

Код — MIT. Шрифт Figtree — SIL OFL 1.1 (см. `android/Figtree-OFL.txt`).
Названия, логотипы, контент, API и аудиопотоки Radio Medved / Zoomer Radio
принадлежат их правообладателям.
