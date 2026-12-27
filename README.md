<p align="center">
  <img src="docs/images/radio-medved-logo.png" width="128" alt="Radio Medved logo">
</p>

<h1 align="center">Radio Medved Widget</h1>

<p align="center">
  <b>Виджет-программа и приложение Radio Medved / Zoomer Radio</b><br>
  для Windows и Linux, Android и iOS: прямой эфир, метаданные и обложки,
  10-полосный эквалайзер, история, подкасты, поиск, аккаунт и тест треков.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
  <a href="https://www.rust-lang.org/"><img src="https://img.shields.io/badge/Rust-2021-orange?logo=rust" alt="Rust 2021"></a>
  <a href="#сборка-и-релизы"><img src="https://img.shields.io/badge/platforms-Windows%20%7C%20Linux%20%7C%20Android%20%7C%20iOS-blue" alt="Platforms: Windows, Linux, Android, iOS"></a>
  <a href="#ai-assisted"><img src="https://img.shields.io/badge/AI--assisted-yes-purple" alt="AI-assisted"></a>
</p>

<p align="center">
  <img src="docs/images/desktop-main.png" width="320" alt="Radio Medved Widget: окно программы">
</p>

<p align="center">
  <a href="docs/GALLERY.md"><b>Галерея скриншотов всех приложений →</b></a>
</p>

> **О названии.** Репозиторий по-прежнему называется **Radio Medved Widget**, но
> сегодня это не только компактный desktop-виджет для трея: в проекте также
> живут полноценные приложения для **Android** и **iOS** с общим брендом,
> дизайн-системой и набором функций.

## Что входит в проект

| Платформа | Что это | Технологии |
| --- | --- | --- |
| **Windows / Linux** | Виджет-программа в системном трее: компактное окно 360×432 в стиле Windows 10 Fluent / Flat, встроенный AAC-плеер, эквалайзер и настройки | Rust, `tiny-skia`, `rodio`/`cpal`, `symphonia`, GTK3 / Win32 |
| **Android** | Полноценное приложение радиостанций: эфир, эквалайзер, подкасты, история, чарт, поиск, аккаунт, тест треков | Kotlin, Jetpack Compose, Material 3, Media3/ExoPlayer |
| **iOS** | Приложение-компаньон на SwiftUI с тем же набором функций и нативным управлением воспроизведением | SwiftUI, AVFoundation, MediaPlayer, `MTAudioProcessingTap` |

Общая дизайн-система и доступность — в [`docs/DESIGN.md`](docs/DESIGN.md),
Android — в [`android/DESIGN.md`](android/DESIGN.md), iOS — в
[`ios/DESIGN.md`](ios/DESIGN.md). Все скриншоты и превью собраны в
[`docs/GALLERY.md`](docs/GALLERY.md).

## Desktop: виджет-программа для Windows и Linux

Автономная виджет-программа для системного трея: поток ADTS/AAC-LC 48 кГц
стерео принимается через `ureq` (rustls), декодируется встроенным `symphonia`
и выводится через `rodio`/`cpal` (WASAPI на Windows, ALSA/Pulse на Linux).
Без `mpd`, `mpv`, `ffmpeg`, `curl` и внешних демонов.

- **Окно 360×432 (Windows 10 Fluent / Flat)**:
  - прямые углы, без теней, свечений, размытий и градиентов; зонирование
    отступами и линиями 1 px;
  - обложка трека **84×84 px** (если обложки нет — логотип станции или
    сезонный новогодний логотип), крупный заголовок Light (24 px), строка
    метаданных Regular (12 px) и статус потока `320 kbps • AAC` / `128 kbps • AAC`;
  - квадратные кнопки **34×34 px** без скруглений: Play/Pause, Prev, Next,
    Mute; справа — тонкий ползунок громкости 2 px с квадратным бегунком;
  - переключатель качества — компактная горизонтальная панель под строкой
    статуса (`320 kbps • AAC` / `128 kbps • AAC`), не перекрывающая ползунок;
  - вкладки «Станции» и «Эквалайзер» с оранжевым подчёркиванием;
  - список станций с логотипами 32×32 px: активная строка — сплошная
    оранжевая заливка `#FF8A00` без обводки, наведение — лёгкая подложка
    `#2A2A2F`; вспомогательные рамки — спокойные 1 px `#808088`;
  - вкладка «Эквалайзер»: сетка 3×3 из 9 пресетов прямо над ползунками
    (переключение в один клик), 10 полос 32 Гц … 16 кГц (±12 дБ),
    предусилитель −12…+6 дБ, тумблер `Вкл/Выкл` и `Сброс`; нулевые значения
    показываются как `0.0`, DSP совпадает с Android/iOS;
  - подсказка горячих клавиш внизу — 11 px цветом `TEXT_SUB`;
  - в новогодний период (25.12–08.01) логотип показывается в квадрате
    обложки, если обложки трека ещё нет; рядом с кнопкой закрытия окна
    декоративных элементов нет.
- **Системный трей**:
  - Windows — нативная иконка `Shell_NotifyIconW`, левый клик открывает или
    скрывает окно, правый — меню с текущим треком, станциями, качеством,
    остановкой эфира, сайтом и выходом;
  - Linux — AppIndicator (`libappindicator` / `libayatana-appindicator3`) и
    GTK3 с таким же меню.
- **Медиа-кнопки ОС**: Play/Pause, Stop, Next/Previous работают даже при
  скрытом окне; трек отображается в системной панели медиа (SMTC на Windows,
  MPRIS на Linux).
- **Метаданные и обложки**: `https://www.radiomedved.ru/api/now-playing?channel=...`
  раз в 7 секунд; обложка WebP/JPEG/PNG кэшируется до смены трека.
- **Настройки** сохраняются в JSON: громкость, mute, качество и эквалайзер.

### Управление (desktop)

- **Станция** — клик по строке `Radio Medved` или `Zoomer Radio`; шевроны в
  шапке списка и кнопки Prev/Next переключают станции по кругу.
- **Play/Pause** — квадратная кнопка; пауза останавливает поток, продолжение
  переподключается к эфиру.
- **Качество** — клик по статусу `320 kbps • AAC` открывает компактный выбор
  под строкой статуса (у Zoomer Radio только `320 kbps • AAC`).
- **Громкость** — перетаскивание квадратного бегунка; клик по динамику —
  mute/unmute.
- **Эквалайзер** — вкладка «Эквалайзер»: пресеты одним кликом, перетаскивание
  10 полос и предусилителя, `Вкл/Выкл` и `Сброс`. Изменение полосы переводит
  пресет в «Пользовательский».
- **Горячие клавиши окна**:

| Клавиша | Действие |
| --- | --- |
| `Space` | Плей/пауза (если эфир остановлен — запускает последнюю станцию) |
| `M` / `Ь` | Mute/unmute (латинская и русская раскладки) |
| `↑` / `↓` | Громкость ±5 (на Linux также `+`/`−` и цифровой блок) |
| `←` / `→` | Предыдущая / следующая станция |
| `1` / `2` | Radio Medved / Zoomer Radio |
| `Q` / `Й` | Переключить качество по кругу, если вариантов больше одного |
| `Esc` | Закрыть выбор качества, вернуться со вкладки эквалайзера на станции, затем скрыть окно |
| `Ctrl+Q` | Только Linux: выход из приложения |

- **Скрыть в трей** — кнопка `×` или `Esc` (на Windows также потеря фокуса).
- **Выход** — пункт в меню трея; на Linux также `Ctrl+Q` при фокусе окна.

### Превью desktop-окна

Превью в документации генерируются тем же `Renderer`, что рисует окно:

```sh
cargo run --locked -- --render-preview docs/images
```

Команда создаёт семь PNG (`desktop-idle.png`, `desktop-main.png`,
`desktop-hover.png`, `desktop-paused.png`, `desktop-volume.png`,
`desktop-quality.png`, `desktop-equalizer.png`). Текущие дата и эфир влияют на
сезонный логотип, трек, исполнителя и обложку.

## Android-приложение

Нативный проект в каталоге [`android/`](android/) (Kotlin, Jetpack Compose,
Material 3, Media3/ExoPlayer): системная светлая/тёмная тема, контрастные
адаптивные цвета, крупные зоны нажатия, TalkBack-семантика, Figtree в
заголовках и акцентах, портрет и ландшафт, системный масштаб шрифта.

- **Прямой эфир**: Radio Medved (320/128 kbps) и Zoomer Radio (320 kbps),
  метаданные и обложки, плей/пауза, громкость, фоновое воспроизведение,
  медиа-уведомление и управление с экрана блокировки, автопереподключение.
- **Эквалайзер**: собственный 10-полосный DSP (32 Гц … 16 кГц, ±12 дБ),
  предусилитель, 9 пресетов, включение/выключение и сохранение настроек.
- **Функции сайта**: история эфира по дням и часам, чарт, новинки, подкасты с
  выпусками и проигрывателем, поиск треков, страница трека с превью, ссылками
  на музыкальные сервисы, избранным и комментариями.
- **Аккаунт**: вход по коду на почту и по паролю, VK OAuth через встроенный
  WebView, регистрация при первом входе, профиль (ник, био, аватар), смена
  пароля, подтверждение почты, избранное, оценки и комментарии.
- **Тест треков**: оценка фрагментов от 1 до 5 с реакциями и отправкой
  результатов (если раздел включён в настройках сайта).
- **О проекте**: тексты и контакты из `/api/settings`, фирменные иконки VK и
  Telegram, сбор на сайте, соцсети и строка «Связь с разработчиком» —
  [@vudekosu](https://t.me/vudekosu).
- **Сезонное и пасхалка**: с 25 декабря по 8 января показывается новогодний
  логотип Medved; в каждом десятом экране загрузки вместо спиннера крутится
  кот. Разделы, донат, гостевой баннер и тест учитывают настройки сайта.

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
# установочный release APK (ключ из ANDROID_KEYSTORE_*, иначе debug-ключ):
./gradlew assembleRelease
```

APK появится в `android/app/build/outputs/apk/release/app-release.apk`.
Workflow `.github/workflows/android.yml` запускается вручную и на изменения в
`android/**`, а `.github/workflows/release.yml` прикладывает
`radio-medved-android.apk` к GitHub Release. Подробности — в
[`android/README.md`](android/README.md).

## iOS-приложение

iOS-версия повторяет Android-приложение на SwiftUI + AVFoundation + MediaPlayer
и находится в [`ios/`](ios/): тот же прямой эфир, выбор качества, метаданные и
обложки, фоновая аудиосессия с Now Playing/пультом, 10-полосный эквалайзер
(`MTAudioProcessingTap`), история, чарт, новинки, подкасты, поиск, треки,
избранное, комментарии, аккаунт (код на почту, пароль, VK OAuth, профиль,
аватар, подтверждение почты), тест треков и «О проекте». Интерфейс следует
Apple Human Interface Guidelines: нативные вкладки, списки, формы и поиск,
Dynamic Type, светлая/тёмная тема, Increase Contrast, VoiceOver и
тактильная обратная связь. Дизайн-система — в [`ios/DESIGN.md`](ios/DESIGN.md).
Добавлены новогодний логотип (25.12–08.01), кот в каждом десятом экране
загрузки, иконки VK/Telegram и строка связи с разработчиком
[@vudekosu](https://t.me/vudekosu).

<p align="center">
  <a href="docs/GALLERY.md"><img src="docs/images/ios-home-dark.png" width="170" alt="iOS: главная, тёмная тема (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/ios-home-light.png" width="170" alt="iOS: главная, светлая тема (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/ios-equalizer.png" width="170" alt="iOS: эквалайзер (макет)"></a>
</p>
<p align="center"><sub>Дизайн-макеты по текущей вёрстке SwiftUI; честная пометка и все экраны — в <a href="docs/GALLERY.md">галерее</a>.</sub></p>

### Сборка iOS

Требуются macOS, Xcode и XcodeGen; в CI используется `macos-latest`.
Собирается неподписанный IPA:

```sh
cd ios
xcodegen generate
xcodebuild -project RadioMedved.xcodeproj -scheme RadioMedved \
  -configuration Release -sdk iphoneos -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" build

mkdir -p Payload
cp -R build/DerivedData/Build/Products/Release-iphoneos/RadioMedved.app Payload/
mkdir -p ../dist && zip -qr ../dist/radio-medved-ios.ipa Payload
```

Workflow `.github/workflows/ios.yml` (**iOS IPA**) собирает
`radio-medved-ios.ipa` по `workflow_dispatch`, на изменения в `ios/**` и в PR,
а `.github/workflows/release.yml` прикладывает его к GitHub Release. Для
установки неподписанный IPA нужно переподписать (AltStore / SideStore /
Sideloadly / TrollStore) или собрать в Xcode со своей командой разработчика.
Подробности — в [`ios/README.md`](ios/README.md).

## Галерея

Полная галерея всех приложений — [`docs/GALLERY.md`](docs/GALLERY.md):
7 desktop-превью, 12 реальных скриншотов Android (тёмная и светлая тема,
плеер, эквалайзер, история, подкасты, поиск, трек, профиль, вход, «О проекте»),
дизайн-макеты iOS и праздничные материалы.

| Desktop (Windows/Linux) | Android | iOS (макет) |
|:---:|:---:|:---:|
| <a href="docs/images/desktop-main.png"><img src="docs/images/desktop-main.png" width="200" alt="Desktop-виджет"></a> | <a href="docs/images/android-home.png"><img src="docs/images/android-home.png" width="150" alt="Android: главная"></a> | <a href="docs/images/ios-home-dark.png"><img src="docs/images/ios-home-dark.png" width="150" alt="iOS: главная (макет)"></a> |

## Сезонное оформление и обратная связь

- **Новогодний логотип** показывается с 25 декабря по 8 января включительно
  (московское время) в Android, iOS и desktop-виджете (в desktop — в квадрате
  обложки, если обложки трека нет). Исходник —
  [`docs/images/newyear-logo.png`](docs/images/newyear-logo.png).
- **Пасхалка:** в каждом десятом экране загрузки Android и iOS вместо спиннера
  крутится кот ([`docs/images/loading-cat.png`](docs/images/loading-cat.png));
  на iOS при включённом Reduce Motion он остаётся неподвижным.
- **Связь с разработчиком:** в разделе «О проекте» обоих мобильных приложений
  есть строка «Связь с разработчиком» с переходом в Telegram
  [@vudekosu](https://t.me/vudekosu). Контакты VK и Telegram отмечены
  фирменными иконками.

## Качество вещания

| Станция | Качество | Поток |
| --- | --- | --- |
| Radio Medved | 320 kbps • AAC | `https://air.radiomedved.ru/rm320_main` |
| Radio Medved | 128 kbps • AAC | `https://air.radiomedved.ru/rm128_main` |
| Zoomer Radio | 320 kbps • AAC | `https://air.radiomedved.ru/mzr320_main` |

Выбор качества доступен в окне desktop-программы, в подменю трея «Качество
вещания» и в мобильных приложениях. У Zoomer Radio доступен только
`320 kbps • AAC`.

## Сборка и релизы

Готовые сборки публикуются в разделе **Releases** репозитория:

- `radio-medved-widget-windows-x86_64.exe` — Windows x86_64, portable GUI-файл;
  зависит только от системных DLL Windows;
- `radio-medved-widget-linux-x86_64` — Linux x86_64, динамически линкуется с
  GTK3, AppIndicator и звуковым стеком дистрибутива;
- `radio-medved-android.apk` — Android 8.0+ (API 26+);
- `radio-medved-ios.ipa` — iOS 16+, неподписанная сборка;
- `SHA256SUMS` — контрольные суммы SHA-256.

Каталог `dist/` не коммитится в Git (см. `.gitignore`). Инструкция по
публикации релизов — в [RELEASING.md](RELEASING.md).

### GitHub Actions

- `.github/workflows/android.yml` — **Android APK** (`testDebugUnitTest` и
  `assembleRelease`), artifact `radio-medved-android`;
- `.github/workflows/ios.yml` — **iOS IPA** (XcodeGen + `xcodebuild` на
  `macos-latest`), artifact `radio-medved-ios`;
- `.github/workflows/release.yml` — запускается при пуше тега `v*`, собирает
  Linux, Windows, Android и iOS, считает `SHA256SUMS` и создаёт GitHub Release.

Быстрый выпуск новой версии:

```sh
git tag -a v0.3.0 -m "Radio Medved Widget v0.3.0"
git push origin main
git push origin v0.3.0
```

### Сборка desktop из исходников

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

### Проверка desktop

```sh
cargo test --locked
cargo clippy --all-targets --locked -- -D warnings
cargo check --locked --target x86_64-pc-windows-gnu
```

## Конфигурация desktop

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
качества используется `320 kbps • AAC`). В `equalizer` хранятся `enabled`,
десять значений `gains` в дБ (32, 64, 125, 250, 500, 1000, 2000, 4000, 8000,
16000 Гц; −12…+12), `preamp_db` (−12…+6) и имя пресета (`Flat`, `Bass Boost`,
`Club`, `Electronic`, `Pop`, `Rock`, `Vocal`, `Acoustic`, `Lo-fi` или
`Custom`). Старые конфиги без блока `equalizer` загружаются с выключенным
плоским эквалайзером. Настройки сохраняются автоматически.

## Диагностические команды desktop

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
  radio/              логотипы станций (светлые и тёмные), иконки трея, новогодний логотип
  app.rc              Windows-ресурсы иконок
docs/
  GALLERY.md          галерея скриншотов и превью всех приложений
  DESIGN.md           обзор дизайн-системы desktop / Android / iOS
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
- Desktop-виджет — компактное растровое окно без дерева доступности и обхода
  по `Tab`; доступность обеспечивается контрастом, хит-зонами, горячими
  клавишами и медиа-кнопками ОС. Визуальная приёмка на Windows/Linux остаётся
  ручной.
- iOS IPA в CI не подписан: для установки его нужно переподписать своим Apple
  ID или собрать в Xcode с командой разработчика. Изображения iOS в галерее —
  дизайн-макеты до съёмки на реальном устройстве/симуляторе.
- Android-приложение проверено сборкой, `lintDebug`, JVM-тестами и снято на
  эмуляторе Android 15 (Pixel 6); TalkBack и системные жесты стоит проверить
  на реальном устройстве.

## AI-assisted

Проект разрабатывался с существенной помощью AI-ассистента (OpenCode /
DeepSeek Flash): архитектура, код, документация и упаковка релизов. Все
изменения проверяются и поддерживаются автором репозитория; подробности — в
[NOTICE](NOTICE).

## Лицензия

Исходный код и документация распространяются по лицензии **MIT** — см.
[LICENSE](LICENSE). Названия, логотипы, контент сайта, API и аудиопотоки
Radio Medved / Zoomer Radio принадлежат их правообладателям и не покрываются
лицензией MIT; шрифты Noto Sans и Figtree распространяются по SIL OFL 1.1.
Подробнее — в [NOTICE](NOTICE).
