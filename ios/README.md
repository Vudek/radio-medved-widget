# Radio Medved для iOS

Нативное iOS-приложение (SwiftUI, AVFoundation, MediaPlayer) — зеркало
Android-версии, оформленное по Apple Human Interface Guidelines с сохранением
бренда Radio Medved (оранжевый акцент, Figtree в заголовках, тёмная и светлая
тема). Дизайн-токены, контрастность и результаты аудита собраны в
[`DESIGN.md`](DESIGN.md). Скриншоты-макеты и общая галерея всех приложений —
в [`../docs/GALLERY.md`](../docs/GALLERY.md) (iOS-изображения честно помечены
как дизайн-макеты до сборки на macOS).

## Возможности

- **Прямой эфир**: Radio Medved (AAC 320 / 128) и Zoomer Radio (AAC 320),
  метаданные и обложки каждые 7 секунд, выбор качества и уровня радио.
- **Нативный интерфейс**: `TabView` с пятью вкладками, отдельный
  `NavigationStack` в каждой, системные заголовки/тулбары, свайп назад, лист
  входа с VK-переходом внутри, `.searchable`-поиск, `Form`/`List` в профиле и
  списках.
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
    Theme.swift               цвета, Figtree, общие компоненты
    RootView.swift            навигация, вкладки, мини-плеер
    HomeView.swift            эфир и главная
    HistoryView.swift         история эфира
    DiscoverViews.swift       чарт, новинки, подкасты
    TrackViews.swift          поиск, трек, избранное
    ProfileView.swift         профиль и безопасность
    AuthView.swift            вход и VK WebView
    TestView.swift            тест треков
    EqualizerView.swift       эквалайзер
    MiscViews.swift           плеер и «О проекте»
    Info.plist                фоновая аудиосессия, шрифты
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

Дизайн-макеты iOS (тёмная/светлая главная, плеер, эквалайзер, тест треков) и
реальные скриншоты Android/desktop — в
[`../docs/GALLERY.md`](../docs/GALLERY.md). После первой сборки в Xcode
рекомендуется заменить макеты настоящими скриншотами симулятора.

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

## Лицензии

Код — MIT. Шрифт Figtree — SIL OFL 1.1 (см. `android/Figtree-OFL.txt`).
Названия, логотипы, контент, API и аудиопотоки Radio Medved / Zoomer Radio
принадлежат их правообладателям.
