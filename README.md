<p align="center">
  <img src="docs/images/radio-medved-logo.png" width="128" alt="Radio Medved logo">
</p>

<h1 align="center">Radio Medved Widget</h1>

<p align="center">
  Автономный виджет-плеер <b>Radio Medved / Zoomer Radio</b> для системного трея
  Windows и Linux (вертикальное окно 360×432 в стиле Windows 10 Fluent / Flat:
  обложка трека, логотипы станций, встроенный AAC-декодер, выбор качества,
  пауза, prev/next, mute, тонкий ползунок громкости и 10-полосный эквалайзер),
  а также
  <b>Android- и iOS-приложения</b> в стилистике официального сайта с
  10-полосным эквалайзером и полным клиентом сервиса.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
  <a href="https://www.rust-lang.org/"><img src="https://img.shields.io/badge/Rust-2021-orange?logo=rust" alt="Rust 2021"></a>
  <a href="#сборки"><img src="https://img.shields.io/badge/platforms-Windows%20%7C%20Linux-blue" alt="Platforms: Windows, Linux"></a>
  <a href="#ai-assisted"><img src="https://img.shields.io/badge/AI--assisted-yes-purple" alt="AI-assisted"></a>
</p>

<p align="center">
  <img src="docs/images/desktop-main.png" width="360" alt="Окно Radio Medved Widget">
</p>

<p align="center">
  <a href="docs/GALLERY.md"><b>Галерея скриншотов всех приложений →</b></a>
</p>

<p align="center">
  <sub>Без mpd, mpv, ffmpeg, curl и внешних демонов — поток AAC декодируется и
  воспроизводится внутри приложения.</sub>
</p>

## Возможности

- **Вертикальное окно 360×432 (Windows 10 Fluent / Flat)**:
  - строгий плоский минимализм: прямые углы, без теней, свечений, размытий и
    градиентов; зонирование только отступами и линиями 1 px;
  - верхняя зона «Сейчас играет»: слева квадратная обложка 84×84 px (если
    обложки нет — логотип станции или сезонный новогодний логотип), справа
    крупный заголовок Light (24 px, вес 300) — трек или станция; ниже
    Regular (12 px) — исполнитель и статус потока `320 kbps • AAC` (11 px,
    кликабельный выбор качества);
  - квадратные кнопки 34×34 px без скруглений: **Play/Pause**, **Prev**,
    **Next**, **Mute**; справа — тонкий ползунок громкости 2 px с квадратным
    бегунком;
  - горизонтальный разделитель 1 px на всю ширину и две вкладки — «Станции»
    и «Эквалайзер» с оранжевым подчёркиванием активной;
  - список «Радиостанции»: строки 344×56 px с логотипом станции 32×32 px,
    название и жанр/подпись справа; обычное состояние — чистый текст, наведение —
    лёгкая подсветка фона `#2A2A2F` без рамки, активная станция — сплошная
    оранжевая заливка `#FF8A00` без обводки; недоступные станции — пониженный
    контраст; вспомогательные рамки — 1 px спокойного серого `#808088`;
  - вкладка «Эквалайзер»: компактная сетка 3×3 из 9 пресетов (Flat, Bass
    Boost, Club, Electronic, Pop, Rock, Vocal, Acoustic, Lo-fi) прямо над
    ползунками — переключение в один клик, сдвиг ползунков виден сразу;
    10 полос (32 Гц … 16 кГц, ±12 дБ), предусилитель (−12…+6 дБ), тумблер
    `Вкл/Выкл` и `Сброс`; значения показываются как `0.0` без лишнего плюса,
    контрастным светлым текстом; тот же биквадратный DSP, что в Android/iOS;
  - тонкие шевроны 1 px в шапке списка для переключения станций, компактный
    горизонтальный выбор качества `320 kbps • AAC` / `128 kbps • AAC` под
    строкой статуса (не перекрывает ползунок громкости), квадратная кнопка
    скрытия в трей `×`; в сезон 25.12–08.01 новогодний логотип показывается
    в квадрате обложки, если обложки трека нет;
  - подсказка горячих клавиш внизу — 11 px цветом `TEXT_SUB` для уверенной
    читаемости на любых мониторах;
  - горячие клавиши: `Space` — плей/пауза, `M` — mute, `←`/`→` — станции,
    `↑`/`↓` — громкость, `1`/`2` — станция, `Q` — качество, `Esc` — закрыть
    меню качества, вернуться со вкладки эквалайзера или скрыть окно.
- **Системный трей**:
  - Windows — нативная иконка `Shell_NotifyIconW`, левый клик открывает/скрывает
    окно, правый — меню: «Открыть Radio Medved», текущий трек, станции,
    подменю **«Качество вещания»**, «Остановить эфир», «Открыть
    radiomedved.ru», «Выход»;
  - Linux — AppIndicator (`libappindicator` / `libayatana-appindicator3`) + GTK3
    с таким же меню.
- **Встроенное аудио**: поток ADTS/AAC-LC 48 кГц стерео принимается через
  `ureq` (rustls), декодируется `symphonia` и выводится через
  `rodio`/`cpal`: WASAPI на Windows, ALSA/Pulse на Linux. При обрыве сети —
  автопереподключение.
- **Медиа-кнопки**: плей/пауза, стоп и переключение станции с клавиатуры, мыши
  или гарнитуры, даже когда окно скрыто в трей; трек виден в системной панели
  медиа (SMTC на Windows, MPRIS на Linux).
- **Метаданные**: исполнитель и название трека через
  `https://www.radiomedved.ru/api/now-playing?channel=...` раз в 7 секунд;
  обложка WebP/JPEG/PNG также загружается из API, показывается в квадрате
  84×84 px и кэшируется до смены трека.
- **Настройки** сохраняются в JSON-конфиг: громкость, mute, качество вещания
  и параметры эквалайзера.
- **Сезонный логотип:** с 25 декабря по 8 января, если у трека ещё нет обложки,
  в квадрате обложки показывается новогодний логотип Medved; рядом с кнопкой
  закрытия окна декоративных элементов нет.

## Android-приложение

Отдельный нативный проект находится в каталоге [`android/`](android/) (Kotlin,
Jetpack Compose, Media3/ExoPlayer). Интерфейс оформлен по принципам
Material 3 и доступности: системная светлая/тёмная тема, контрастные
адаптивные цвета, крупные зоны нажатия, TalkBack-семантика, Figtree в
заголовках и акцентах. Дизайн-система и контраст — в
[`android/DESIGN.md`](android/DESIGN.md), скриншоты — в
[`docs/GALLERY.md`](docs/GALLERY.md).

- **Прямой эфир**: Radio Medved (AAC 320 / 128) и Zoomer Radio (AAC 320),
  метаданные и обложки, плей/пауза, громкость, фоновое воспроизведение,
  медиа-уведомление и управление с гарнитуры/экрана блокировки,
  автопереподключение при обрыве.
- **Эквалайзер**: собственный 10-полосный DSP (`32 Гц … 16 кГц`, ±12 дБ),
  предусилитель, пресеты (Flat, Bass Boost, Club, Electronic, Pop, Rock,
  Vocal, Acoustic, Lo-fi), включение/выключение и сохранение настроек.
- **Функции сайта**: история эфира по дням и часам, чарт, новинки, подкасты с
  выпусками и проигрывателем, поиск треков, страница трека с превью, ссылками
  на музыкальные сервисы, избранным и комментариями.
- **Аккаунт**: вход по коду на почту и по паролю, VK OAuth через встроенный
  WebView, регистрация при первом входе, профиль (ник, био, аватар), смена
  пароля, подтверждение почты, избранное, мои оценки и комментарии.
- **Тест треков**: оценка фрагментов от 1 до 5 с реакциями и отправкой
  результатов (если раздел включён в настройках сайта).
- **О проекте**: тексты и контакты из `/api/settings`, фирменные иконки VK и
  Telegram, сбор на сайте, ссылки на соцсети и ненавязчивая строка «Связь с
  разработчиком» — [@vudekosu](https://t.me/vudekosu).
- **Сезонное и пасхалка**: с 25 декабря по 8 января показывается новогодний
  логотип Medved; в каждом десятом экране загрузки вместо спиннера крутится
  кот. Разделы, донат, гостевой баннер и тест учитывают настройки сайта.
- **Доступность и адаптивность**: портрет и ландшафт, системный масштаб
  шрифта, корректные пустые состояния/ошибки с повтором, единый формальный
  русский текст.

<p align="center">
  <a href="docs/GALLERY.md"><img src="docs/images/android-home.png" width="180" alt="Android: главная (тёмная тема)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/android-home-light.png" width="180" alt="Android: главная (светлая тема)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/android-equalizer.png" width="180" alt="Android: эквалайзер"></a>
</p>
<p align="center"><sub>Реальные скриншоты Android 15; все экраны — в <a href="docs/GALLERY.md">галерее</a>.</sub></p>

### Сборка Android

Нужен полный JDK 17 (с `jlink`, например Temurin) и Android SDK (platform 35,
build-tools 35.0.0) либо сборка в GitHub Actions (workflow **Android APK**):

```sh
cd android
./gradlew testDebugUnitTest lintDebug assembleDebug
# или installable release APK (подписывается ключом из ANDROID_KEYSTORE_*,
# иначе — debug-ключом):
./gradlew assembleRelease
```

APK появится в `android/app/build/outputs/apk/release/app-release.apk`.
Workflow `.github/workflows/android.yml` собирает его по `workflow_dispatch` и
на пуши в `main`, а `.github/workflows/release.yml` прикладывает
`radio-medved-android.apk` к GitHub Release. Подробности — в
[`android/README.md`](android/README.md).

## iOS-приложение

iOS-версия повторяет Android-приложение на SwiftUI + AVFoundation + MediaPlayer
и находится в [`ios/`](ios/): тот же прямой эфир, выбор качества, метаданные и
обложки, фоновая аудиосессия с Now Playing/пультом, 10-полосный эквалайзер
(`MTAudioProcessingTap`), история, чарт, новинки, подкасты, поиск, треки,
избранное, комментарии, аккаунт (код на почту, пароль, VK OAuth, профиль,
аватар, подтверждение почты), тест треков и «О проекте». Интерфейс приведён к
Apple Human Interface Guidelines (нативные вкладки, списки, формы и поиск,
Dynamic Type, светлая/тёмная тема, доступность и контраст) с сохранением
бренда Radio Medved; дизайн-система описана в
[`ios/DESIGN.md`](ios/DESIGN.md). Добавлены новогодний логотип (25.12–08.01),
кот в каждом десятом экране загрузки, иконки VK/Telegram и строка связи с
разработчиком [@vudekosu](https://t.me/vudekosu); исправлены гонки загрузки
потока, повторное воспроизведение превью и учёт настроек сайта.

<p align="center">
  <a href="docs/GALLERY.md"><img src="docs/images/ios-home-dark.png" width="170" alt="iOS: главная, тёмная тема (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/ios-home-light.png" width="170" alt="iOS: главная, светлая тема (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/ios-equalizer.png" width="170" alt="iOS: эквалайзер (макет)"></a>
</p>
<p align="center"><sub>Дизайн-макеты по текущей вёрстке SwiftUI; честная пометка и все экраны — в <a href="docs/GALLERY.md">галерее</a>.</sub></p>

Сборка требует macOS/Xcode и XcodeGen; в CI используется `macos-latest`:

```sh
cd ios
xcodegen generate
xcodebuild -project RadioMedved.xcodeproj -scheme RadioMedved \
  -configuration Release -sdk iphoneos -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" build
```

Workflow `.github/workflows/ios.yml` (**iOS IPA**) собирает unsigned
`radio-medved-ios.ipa` по `workflow_dispatch`, на push в `main` и в PR, а
`.github/workflows/release.yml` прикладывает его к GitHub Release. Подробности
— в [`ios/README.md`](ios/README.md).

## Галерея

Полная галерея всех приложений — [`docs/GALLERY.md`](docs/GALLERY.md):
desktop-превью, 12 реальных скриншотов Android (тёмная и светлая тема, плеер,
эквалайзер, история, подкасты, поиск, трек, профиль, вход, «О проекте»),
дизайн-макеты iOS и праздничные материалы. Кратко о дизайне всех платформ —
[`docs/DESIGN.md`](docs/DESIGN.md).

| Desktop (Windows/Linux) | Android | iOS (макет) |
|:---:|:---:|:---:|
| <a href="docs/images/desktop-main.png"><img src="docs/images/desktop-main.png" width="200" alt="Desktop-виджет"></a> | <a href="docs/images/android-home.png"><img src="docs/images/android-home.png" width="150" alt="Android: главная"></a> | <a href="docs/images/ios-home-dark.png"><img src="docs/images/ios-home-dark.png" width="150" alt="iOS: главная (макет)"></a> |

## Сезонное и обратная связь

- **Новогодний логотип** показывается с 25 декабря по 8 января включительно
  (московское время) в Android, iOS и desktop-виджете. Исходник —
  [`docs/images/newyear-logo.png`](docs/images/newyear-logo.png).
- **Пасхалка:** в каждом десятом экране загрузки Android и iOS вместо спиннера
  крутится кот ([`docs/images/loading-cat.png`](docs/images/loading-cat.png));
  на iOS при включённом Reduce Motion он остаётся неподвижным.
- **Связь с разработчиком:** в разделе «О проекте» обоих мобильных приложений
  есть строка «Связь с разработчиком» с переходом в Telegram
  [@vudekosu](https://t.me/vudekosu) — по вопросам обновлений и обратной
  связи. Контакты VK и Telegram отмечены фирменными иконками.

## Качество вещания

| Станция | Качество | Поток |
|---|---|---|
| Radio Medved | AAC 320 | `https://air.radiomedved.ru/rm320_main` |
| Radio Medved | AAC 128 | `https://air.radiomedved.ru/rm128_main` |
| Zoomer Radio | AAC 320 | `https://air.radiomedved.ru/mzr320_main` |

Выбор качества доступен в окне и в подменю трея «Качество вещания».
У Zoomer Radio доступен только AAC 320.

## Управление (desktop)

- **Станция**: клик по строке `Radio Medved` или `Zoomer Radio` в списке;
  шевроны в шапке списка и кнопки Prev/Next переключают станции по кругу.
- **Плей / пауза**: квадратная кнопка Play/Pause. Пауза останавливает поток;
  продолжение переподключается к эфиру.
- **Качество**: клик по статусу `320 kbps • AAC` справа от исполнителя —
  компактный горизонтальный выбор `320 kbps • AAC` / `128 kbps • AAC` под
  строкой статуса (у Zoomer Radio только `320 kbps • AAC`).
- **Громкость**: перетаскивайте квадратный бегунок на тонкой линии 2 px;
  клик по квадратной кнопке динамика — mute/unmute.
- **Вкладки**: «Станции» и «Эквалайзер» переключаются кликом; активная
  вкладка подчёркнута оранжевой линией 2 px.
- **Эквалайзер**: на вкладке «Эквалайзер» доступны тумблер `Вкл/Выкл`,
  кнопка `Сброс`, сетка 3×3 из 9 пресетов (переключение одним кликом),
  10 вертикальных полос и горизонтальный предусилитель. Перетаскивайте
  ползунки; значения и выбранный пресет сохраняются в конфиг. Изменение полосы
  переводит пресет в `Пользовательский`.
- **Медиа-кнопки**: Play/Pause — плей/пауза, Stop — остановить эфир,
  Next/Previous — другая станция (если эфир не остановлен).
- **Клавиатура окна**: `Space` — плей/пауза, `M`/`Ь` — mute,
  `←`/`→` — станции, `↑`/`↓` — громкость ±5, `1`/`2` — станции,
  `Q`/`Й` — качество по кругу, `Esc` — закрыть меню качества, затем вернуться
  со вкладки эквалайзера на станции, затем скрыть окно.
- **Официальный сайт**: пункт «Открыть radiomedved.ru» в меню трея.
- **Скрыть в трей**: квадратная кнопка `×`, `Esc` (на Windows также потеря
  фокуса).
- **Выход**: пункт «Выход» в меню трея; на Linux также `Ctrl+Q` при фокусе окна.

## Сборки

Готовые бинарники публикуются в разделе **Releases** этого репозитория:

- `radio-medved-widget-windows-x86_64.exe` — Windows x86_64, portable GUI-файл;
  зависит только от системных DLL Windows.
- `radio-medved-widget-linux-x86_64` — Linux x86_64, динамически линкуется с
  GTK3, AppIndicator и звуковым стеком дистрибутива.
- `radio-medved-android.apk` — Android 8.0+ (API 26+), интерфейс в стиле сайта
  и 10-полосный эквалайзер.
- `radio-medved-ios.ipa` — iOS 16+, неподписанная сборка (для
  AltStore/Sideloadly/TrollStore или переподписи своим Apple ID), зеркало
  Android-приложения.
- `SHA256SUMS` — контрольные суммы SHA-256.

Каталог `dist/` не коммитится в Git (см. `.gitignore`). Инструкция по
публикации новых релизов — в [RELEASING.md](RELEASING.md).

### Сборка из исходников

Нужен Rust stable. Для Windows-кросс-сборки — target
`x86_64-pc-windows-gnu`, `gcc-mingw-w64-x86-64` и
`x86_64-w64-mingw32-windres`. Для Linux — GTK3,
`libayatana-appindicator3-dev`, ALSA/Pulse dev-пакеты и `pkg-config`.

```sh
# Linux
cargo build --release --locked
# Windows x86_64 (GNU, из Linux)
rustup target add x86_64-pc-windows-gnu
cargo build --release --locked --target x86_64-pc-windows-gnu
# Обе платформы + dist/SHA256SUMS
./build-release.sh --offline   # --offline опционально, если всё в кэше cargo
```

`build.rs` на Windows встраивает `.ico` в ресурсы `.exe` через `windres`
(ID 1 — idle, 2 — Medved, 3 — Zoomer) — они же используются для иконки трея.
Шрифты Noto Sans Light/Regular/SemiBold (OFL 1.1), логотипы каналов, иконки и
новогодний логотип встроены в бинарник через `include_bytes!`, установка
ассетов на машине не нужна.

## Конфигурация

Файл настроек:

- Linux: `~/.config/radio-medved-widget/config.json`
- Windows: `%APPDATA%\radio-medved-widget\config.json`

Пример:

```json
{
  "volume": 80,
  "muted": false,
  "quality": "128",
  "equalizer": {
    "enabled": true,
    "gains": [7.0, 6.0, 4.5, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    "preamp_db": -2.0,
    "preset": "Bass Boost"
  }
}
```

`volume` — громкость радио 0–100, `muted` — состояние mute, `quality` —
предпочитаемое качество (`"320"` или `"128"`; для станции без выбранного
качества используется `320 kbps • AAC`). В `equalizer` хранятся `enabled`, десять
значений `gains` в дБ (32, 64, 125, 250, 500, 1000, 2000, 4000, 8000,
16000 Гц; −12…+12), `preamp_db` (−12…+6) и имя пресета (`Flat`, `Bass Boost`,
`Club`, `Electronic`, `Pop`, `Rock`, `Vocal`, `Acoustic`, `Lo-fi` или
`Custom`). Старые конфиги без блока `equalizer` загружаются с выключенным
плоским эквалайзером. Настройки сохраняются автоматически.

## Диагностические команды

```sh
radio-medved-widget --help
radio-medved-widget --version
radio-medved-widget --decode-test medved 3 128  # декодировать 3 с потока AAC 128
radio-medved-widget --decode-test zoomer 3      # поток по умолчанию (320)
radio-medved-widget --metadata-test zoomer      # проверить API + обложку
radio-medved-widget --audio-test                # открыть системный аудиовыход
radio-medved-widget --play-test medved 3        # прогнать поток через аудиовыход
radio-medved-widget --render-preview docs/images # 7 PNG-превью окна (desktop-*.png)
radio-medved-widget --hidden                    # стартовать сразу в трей
```

## Структура проекта

```
src/
  main.rs             CLI и точка входа
  model.rs            станции, качества, состояние UI/трея, конфиг
  equalizer.rs        10-полосный эквалайзер: настройки, пресеты, биквады
  controller.rs       станции/качество, плей/пауза, громкость/mute, эквалайзер
  audio.rs            ADTS-парсер, AAC-декодер, очередь PCM, эквалайзер, rodio
  metadata.rs         now-playing API и обложки
  ui.rs               раскладка 360×432 (Fluent/Flat), hit-test, отрисовка tiny-skia
  platform/
    mod.rs            абстракция платформ и открытие URL
    linux.rs          GTK3-окно + AppIndicator
    mpris.rs          медиа-кнопки Linux (MPRIS через GIO)
    windows.rs        winit/softbuffer + Win32-трей и меню
    smtc.rs           медиа-кнопки Windows (SMTC)
assets/
  fonts/              Noto Sans (Light/Regular/SemiBold), OFL 1.1
  radio/              PNG/ICO логотипы станций (светлый и тёмный варианты для строк), иконки трея, новогодний логотип
  app.rc              Windows-ресурсы иконок
docs/
  GALLERY.md          галерея скриншотов и превью всех приложений
  DESIGN.md           обзор дизайн-системы desktop/Android/iOS
  images/             логотипы, скриншоты Android, desktop-превью, макеты iOS
android/              нативное Android-приложение (Kotlin, Compose, Media3)
  app/src/main/java/ru/radiomedved/app/
    data/             API сайта, cookie-сессия, настройки, авторизация
    audio/            кастомный 10-полосный DSP-эквалайзер (Media3 AudioProcessor)
    playback/         MediaSessionService, ExoPlayer, уведомление и метаданные
    ui/               Compose-экраны, тема, сезонный логотип и компоненты
  DESIGN.md           дизайн-система и аудит Android
ios/                  нативное iOS-приложение (SwiftUI, AVFoundation, MediaPlayer)
  project.yml         проект XcodeGen
  RadioMedved/        исходники, ресурсы, Info.plist, ассеты
  DESIGN.md           дизайн-система и аудит iOS
```

## Ограничения

- Windows `.exe` не подписан: SmartScreen может предупредить при первом
  запуске. Установщика нет, приложение portable.
- Linux-бинарник требует стандартные библиотеки рабочего стола (GTK3,
  AppIndicator, ALSA/Pulse); полностью статической сборки GTK нет.
- Поток живой, без перемотки. Пауза останавливает поток, продолжение
  переподключается к эфиру.
- Аудио идёт через системное устройство вывода по умолчанию; выбор
  конкретного устройства и запись эфира не предусмотрены.
- Для работы нужен интернет к `radiomedved.ru` и `air.radiomedved.ru`.
- Android-приложение проверено сборкой, `lintDebug`, JVM-тестами и снято на
  эмуляторе Android 15 (Pixel 6); TalkBack и устройство стоит проверить
  вручную. iOS собирается только на macOS/Xcode: в Linux доступны парсинг
  Swift, проверка ресурсов и дизайн-макеты; первый `xcodebuild` выполняется в
  GitHub Actions. Desktop проверен `cargo test`, `cargo clippy` и
  `--render-preview`; визуальная приёмка на Windows/Linux остаётся ручной.
  Прочие проверки — unit-тесты, декодирование, метаданные, аудиовыход и
  функциональные клики под Xvfb/Wine.

## AI-assisted

Проект разрабатывался с существенной помощью AI-ассистента (OpenCode /
DeepSeek Flash): архитектура, код, документация и упаковка релизов. Все
изменения проверяются и поддерживаются автором репозитория; подробности — в
[NOTICE](NOTICE).

## Лицензия

Исходный код и документация распространяются по лицензии **MIT** — см.
[LICENSE](LICENSE). Названия, логотипы, контент сайта, API и аудиопотоки
Radio Medved / Zoomer Radio принадлежат их правообладателям и не покрываются
лицензией MIT; шрифты Noto Sans распространяются по SIL OFL 1.1. Подробнее —
в [NOTICE](NOTICE).
