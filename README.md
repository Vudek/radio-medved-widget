<p align="center">
  <img src="docs/images/radio-medved-logo.png" width="128" alt="Radio Medved logo">
</p>

<h1 align="center">Radio Medved Widget</h1>

<p align="center">
  <b>Виджет-программа и приложение Radio Medved / Zoomer Radio</b><br>
  для Windows и Linux, Android, iPhone/iPad и macOS: прямой эфир, метаданные и
  обложки, 10-полосный эквалайзер, история, подкасты, поиск, аккаунт, тест
  треков, локальная синхронизация между устройствами в одной сети с выбором
  активного устройства воспроизведения, вывод звука на AirPlay и Bluetooth,
  CarPlay (только iPhone) и Chromecast (Android), а также встроенная проверка
  обновлений и самообновление там, где это позволяет платформа.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
  <a href="https://www.rust-lang.org/"><img src="https://img.shields.io/badge/Rust-2021-orange?logo=rust" alt="Rust 2021"></a>
  <a href="#сборка-и-релизы"><img src="https://img.shields.io/badge/platforms-Windows%20%7C%20Linux%20%7C%20Android%20%7C%20iOS%20%7C%20macOS-blue" alt="Platforms: Windows, Linux, Android, iOS, macOS"></a>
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
> живут полноценные приложения для **Android**, **iOS/iPadOS** и компактный
> macOS-виджет с общим брендом, дизайн-системой, набором функций и LAN Sync.

## Что входит в проект

| Платформа | Что это | Технологии |
| --- | --- | --- |
| **Windows / Linux** | Виджет-программа в системном трее: компактное окно 360×432 в стиле Windows 10 Fluent / Flat, встроенный AAC-плеер, эквалайзер, настройки и самообновление из GitHub Releases | Rust, `tiny-skia`, `rodio`/`cpal`, `symphonia`, GTK3 / Win32 |
| **Android** | Приложение радиостанций для телефонов, планшетов и Android TV / Google TV: эфир, эквалайзер, подкасты, история, чарт, поиск, аккаунт, тест треков, медиа-уведомление, плитка быстрых настроек и встроенное обновление APK; вывод на Chromecast и системные аудиовыходы | Kotlin, Jetpack Compose, Material 3, Media3/ExoPlayer, Google Cast SDK |
| **iOS / iPadOS** | Универсальное приложение-компаньон для iPhone и iPad с тем же набором функций, нативным управлением воспроизведением, адаптивными iPad-раскладками, проверкой обновлений и выводом на AirPlay/Bluetooth (CarPlay-аудио — только iPhone) | SwiftUI, AVFoundation, `AVRoutePickerView`, MediaPlayer, `MTAudioProcessingTap` |
| **macOS** | Компактный виджет-окно в стиле iPhone-версии: тот же набор функций, строка состояния macOS, «Поверх всех окон», LAN Sync, самообновление и вывод на AirPlay/Bluetooth | SwiftUI, AppKit, AVFoundation, `AVRoutePickerView`, MediaPlayer, `MTAudioProcessingTap` |

Общая дизайн-система и доступность — в [`docs/DESIGN.md`](docs/DESIGN.md),
Android — в [`android/DESIGN.md`](android/DESIGN.md), iOS/iPadOS — в
[`ios/DESIGN.md`](ios/DESIGN.md), macOS — в [`macos/DESIGN.md`](macos/DESIGN.md),
протокол локальной синхронизации — в [`docs/LAN_SYNC.md`](docs/LAN_SYNC.md),
маршруты вывода звука — в [`docs/OUTPUT_ROUTES.md`](docs/OUTPUT_ROUTES.md),
обновления и самообновление — в [`docs/UPDATES.md`](docs/UPDATES.md).
Все скриншоты и превью собраны в [`docs/GALLERY.md`](docs/GALLERY.md).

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
- **Обновления**: пункт «Проверить обновления» в меню трея, статус и прогресс
  в плоском баннере окна; при доступной версии пункт превращается в
  «Установить обновление vX». Приложение скачивает файл платформы с GitHub,
  проверяет SHA-256 по `SHA256SUMS`, корректно завершает работу (звук, LAN
  `bye`, настройки), helper заменяет исполняемый файл (с резервной копией) и
  перезапускает виджет. Каталог исполняемого файла должен быть доступен для
  записи. Диагностика без GUI: `radio-medved-widget --check-update`.
  Подробности — [`docs/UPDATES.md`](docs/UPDATES.md).
- **Медиа-кнопки ОС**: Play/Pause, Stop, Next/Previous работают даже при
  скрытом окне; трек отображается в системной панели медиа (SMTC на Windows,
  MPRIS на Linux).
- **Метаданные и обложки**: `https://www.radiomedved.ru/api/now-playing?channel=...`
  раз в 7 секунд; обложка WebP/JPEG/PNG кэшируется до смены трека.
- **Настройки** сохраняются в JSON: громкость, mute, качество и эквалайзер.
- **LAN Sync v2 (локальная сеть)**: автоматически находит другие Radio Medved в
  одной сети (UDP 47820, multicast/directed broadcast и прямой unicast),
  синхронизирует станцию, качество, play/pause, громкость, mute и эквалайзер и
  позволяет выбрать в меню трея «Устройство воспроизведения», на каком
  устройстве реально звучит эфир; остальные работают пультами без локального
  звука. Транспорт привязан к физическим LAN-интерфейсам и сохраняет известные
  endpoints, поэтому устойчив к split/full-tunnel VPN (если VPN/firewall не
  блокирует LAN client-to-client полностью). Протокол —
  [`docs/LAN_SYNC.md`](docs/LAN_SYNC.md).
- **Вывод звука**: только через системный аудиовыход ОС (WASAPI/ALSA/Pulse),
  включая Bluetooth- и AirPlay-устройства, которые ОС представляет как
  аудиовыходы; отдельного выбора устройства в приложении и нативных
  AirPlay/CarPlay/Chromecast-отправителей нет. См.
  [`docs/OUTPUT_ROUTES.md`](docs/OUTPUT_ROUTES.md).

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
- **Обновления** — пункт «Проверить обновления» в меню трея; при найденной
  версии он показывает «Установить обновление vX». Ход проверки/загрузки и
  ошибки видны в баннере внизу окна.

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
Material 3, Media3/ExoPlayer) для **телефонов, планшетов, складных устройств
и Android TV / Google TV** в одном универсальном APK: системная
светлая/тёмная тема, контрастные адаптивные цвета, крупные зоны нажатия,
TalkBack-семантика, Figtree в заголовках и акцентах, портрет и ландшафт,
системный масштаб шрифта.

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
- **Обновления**: в «О проекте» карточка «Обновление приложения» — проверка
  последнего стабильного релиза GitHub, скачивание `radio-medved-android.apk`
  с проверкой SHA-256 по `SHA256SUMS`, `packageName`, `versionCode` и подписи
  установленного приложения. Android показывает системное подтверждение
  установки (`PackageInstaller`) и перезапускает приложение. Без разрешения
  «Установка неизвестных приложений» открываются настройки; при несовпадении
  подписи показывается понятная ошибка и ссылка на страницу релиза. Постоянная
  release-подпись настраивается секретами GitHub Actions; для v0.5.1 из-за
  старого эфемерного debug-ключа нужна одноразовая переустановка. Подробности
  — [`docs/UPDATES.md`](docs/UPDATES.md).
- **Сезонное и пасхалка**: с 25 декабря по 8 января показывается новогодний
  логотип Medved; в каждом десятом экране загрузки вместо спиннера крутится
  кот. Разделы, донат, гостевой баннер и тест учитывают настройки сайта.
- **Планшеты и Android TV**: на планшетах — левая `NavigationRail`, контент до
  1040 dp, 3–4 колонки плиток, крупные карточки и двухколоночный плеер; на
  Android TV — боковое меню, `LEANBACK_LAUNCHER`, баннер, overscan, фокус с
  заметной D-pad-рамкой, управление эквалайзером пультом и масштаб шрифта от
  1.15×. Один APK устанавливается на все форм-факторы.
- **Системные возможности Android**: медиа-уведомление Media3 с обложкой,
  метаданными, live-конфигурацией и управлением из шторки/экрана блокировки
  («медиа-островок»), плитка быстрых настроек **«Радио»** с живым статусом и
  переключением эфира из трея Android, foreground service `mediaPlayback`,
  медиасессия для Google Assistant / Google TV.
- **Локальная сеть (LAN Sync v2)**: автоматическая синхронизация с
  приложениями Radio Medved в той же сети по
  [`docs/LAN_SYNC.md`](docs/LAN_SYNC.md) — станция/качество, play/pause/stop,
  громкость, mute, полосы и пресеты эквалайзера, а также выбор активного
  устройства воспроизведения в плеере (кнопка устройства открывает список
  «Это устройство» + онлайн-устройства LAN). Звучит только выбранное
  устройство, остальные показывают общую сессию и управляют ею как пультом.
  `MulticastSocket` + `MulticastLock`, привязка сокета к не-VPN сети
  Wi‑Fi/Ethernet, `NsdManager` (`_radiomedved._udp`) для Bonjour-совместимости
  с Apple, directed broadcast/прямой unicast на объявленные `addresses`/
  `listenPort` и сохранённые endpoints (устойчивость к VPN), троттлинг
  ползунков и Lamport-конфликты без эхо-петель. В «О проекте» — карточка
  «Локальная сеть · без шифрования» со списком устройств.
- **Вывод звука**: Chromecast через Google Cast SDK (`CastOptionsProvider`,
  обнаружение `MediaRouter`, трансляция живого AAC-потока на ресивер по
  умолчанию `CC1AD845`; Google Play Services опциональны и корректно
  обрабатываются при отсутствии). Bluetooth/USB/наушники — системный уровень
  Android: показываются подключённые аудиовыходы и кнопки открытия настроек
  Bluetooth/звука; приложение не может принудительно выбрать A2DP-маршрут.
  AirPlay/CarPlay на Android не поддерживаются; Chromecast-ресивер не получает
  локальный 10-полосный эквалайзер. Подробнее —
  [`docs/OUTPUT_ROUTES.md`](docs/OUTPUT_ROUTES.md).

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
Проверить, что это универсальная сборка для телефонов, планшетов и Android TV
(Leanback-лаунчер, баннер, `resizeableActivity`, плитка быстрых настроек,
MediaSessionService и разрешение `REQUEST_INSTALL_PACKAGES` для обновлений):

```sh
./scripts/verify-android-apk.sh android/app/build/outputs/apk/release/app-release.apk
```

Workflow `.github/workflows/android.yml` запускается вручную и на изменения в
`android/**`, выполняет `testDebugUnitTest lintDebug assembleRelease` и
проверяет APK этим скриптом; `.github/workflows/release.yml` прикладывает
универсальный `radio-medved-android.apk` к GitHub Release. Для релизов нужны
постоянные секреты подписи `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`:
`release.yml` без них останавливается, чтобы не выпустить APK со случайным
debug-ключом. APK версий ≤ 0.5.0 подписаны утраченным эфемерным ключом,
поэтому v0.5.1 один раз устанавливается после удаления старой версии; начиная с
v0.5.1 обновления поверх сохраняют данные. Подробности — в
[`android/README.md`](android/README.md), [`RELEASING.md`](RELEASING.md) и
[`docs/UPDATES.md`](docs/UPDATES.md).

## iOS / iPadOS-приложение

Универсальное iOS-приложение повторяет Android-приложение на SwiftUI +
AVFoundation + MediaPlayer и находится в [`ios/`](ios/): тот же прямой эфир,
выбор качества, метаданные и обложки, фоновая аудиосессия с Now
Playing/пультом, 10-полосный эквалайзер (`MTAudioProcessingTap`), история,
чарт, новинки, подкасты, поиск, треки, избранное, комментарии, аккаунт (код
на почту, пароль, VK OAuth, профиль, аватар, подтверждение почты), тест
треков и «О проекте». Интерфейс следует Apple Human Interface Guidelines:
нативные вкладки, списки, формы и поиск, Dynamic Type, светлая/тёмная тема,
Increase Contrast, VoiceOver и тактильная обратная связь. Дизайн-система — в
[`ios/DESIGN.md`](ios/DESIGN.md).

- **iPad**: `TARGETED_DEVICE_FAMILY = 1,2`, все ориентации iPad, Split View,
  Slide Over и Stage Manager; постоянная левая панель вкладок (подписи в
  широком окне, рейка в портрете/Split View), двухколоночная главная,
  многоколоночные сетки, двухпанельные плеер и эквалайзер.
- **LAN Sync v2**: автоматическая синхронизация по
  [`docs/LAN_SYNC.md`](docs/LAN_SYNC.md) — Bonjour `_radiomedved._udp`
  (`NetService` + `NWBrowser` + unicast `NWConnection`/`NWListener`), multicast/
  directed broadcast UDP 47820, привязка к физическому интерфейсу
  (`IP_BOUND_IF`/`IP_MULTICAST_IF`), прямой unicast на объявленные
  `addresses`/`listenPort` и сохранённые endpoints (устойчивость к VPN); в
  плеере iPhone/iPad — кнопка выбора устройства и лист с активным устройством
  и подписью «Играет на …»; карточка «Локальная сеть» в «О проекте».
- **Обновления**: в «О проекте» карточка «Обновления» — проверка последнего
  стабильного релиза GitHub и переход на страницу релиза при наличии новой
  версии. Скачивания и установки IPA в приложении нет: iOS не позволяет
  приложению заменить себя, поэтому обновление выполняется через
  App Store/TestFlight или переустановкой подписанного IPA. Запрос идёт только
  к публичному GitHub API, без cookies и телеметрии.
- **Вывод звука**: AirPlay, Bluetooth и системный аудиовыход через нативный
  `AVRoutePickerView` в плеере/листе устройства. CarPlay-аудио поддерживается
  **только на iPhone** и требует одобренного Apple entitlement
  `com.apple.developer.carplay-audio` (сцены/шаблоны CarPlay в приложении); на
  iPad CarPlay недоступен. Chromecast не нативен для iOS — Google Cast SDK не
  добавляется, для ТВ/аудиосистемы используется AirPlay. См.
  [`docs/OUTPUT_ROUTES.md`](docs/OUTPUT_ROUTES.md).
- **Сезонное и пасхалка**: новогодний логотип (25.12–08.01), кот в каждом
  десятом экране загрузки, иконки VK/Telegram и строка связи с разработчиком
  [@vudekosu](https://t.me/vudekosu).

<p align="center">
  <a href="docs/GALLERY.md"><img src="docs/images/ios-home-dark.png" width="170" alt="iOS: главная, тёмная тема (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/ios-home-light.png" width="170" alt="iOS: главная, светлая тема (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/ios-equalizer.png" width="170" alt="iOS: эквалайзер (макет)"></a>
</p>
<p align="center">
  <a href="docs/GALLERY.md"><img src="docs/images/ipad-home-dark.png" width="220" alt="iPad: главная, тёмная тема (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/ipad-player.png" width="220" alt="iPad: плеер (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/ipad-equalizer.png" width="220" alt="iPad: эквалайзер (макет)"></a>
</p>
<p align="center"><sub>Дизайн-макеты iPhone и iPad по текущей вёрстке SwiftUI; честная пометка и все экраны — в <a href="docs/GALLERY.md">галерее</a>.</sub></p>

### Сборка iOS / iPadOS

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

Workflow `.github/workflows/ios.yml` (**iOS / iPadOS IPA**) собирает
универсальный `radio-medved-ios.ipa` (iPhone + iPad) по `workflow_dispatch`, на
изменения в `ios/**` и в PR, проверяет `UIDeviceFamily` и iPad-ориентации, а
`.github/workflows/release.yml` прикладывает его к GitHub Release. Для
установки неподписанный IPA нужно переподписать (AltStore / SideStore /
Sideloadly / TrollStore) или собрать в Xcode со своей командой разработчика.
Подробности — в [`ios/README.md`](ios/README.md).

## macOS-приложение (виджет)

Нативное macOS-приложение (SwiftUI + AppKit, macOS 13+) находится в
[`macos/`](macos/) и повторяет визуальный язык iPhone-версии в формате
компактного **виджета-окна**: скрытый заголовок, размер по умолчанию 404×700 pt
(минимум 360×560 pt), перетаскивание за фон, старт в правом верхнем углу,
режим «Поверх всех окон» и `MenuBarExtra` в строке состояния. Сохранены все
основные разделы: эфир и качество, плеер с громкостью/mute, 10-полосный
эквалайзер, история, чарт, новинки, подкасты, поиск, трек, избранное,
профиль/вход (код, пароль, VK), тест треков и «О проекте». Дизайн-система — в
[`macos/DESIGN.md`](macos/DESIGN.md).

- **LAN Sync v2**: Bonjour `_radiomedved._udp` (`NWListener`/`NWBrowser` +
  unicast), multicast/directed broadcast UDP 47820, привязка к физическому
  интерфейсу, прямой unicast на объявленные `addresses`/`listenPort` и
  сохранённые endpoints (устойчивость к VPN); выбор активного устройства в
  плеере и в меню строки состояния, подпись «Играет на …», карточка «Локальная
  сеть» на главной и в «О проекте».
- **Обновления**: в «О проекте» карточка «Обновления» — проверка GitHub
  Releases, скачивание `radio-medved-macos.zip` с проверкой SHA-256 по
  `SHA256SUMS`, распаковка и сверка версии из `Info.plist`, затем helper ждёт
  выхода приложения, заменяет `RadioMedved.app` (с `.old`-резервом) и
  перезапускает его. Из App Translocation/`/Volumes/…` или без прав записи
  доступна ручная установка со страницы релиза. Подробности —
  [`docs/UPDATES.md`](docs/UPDATES.md).
- **Вывод звука**: AirPlay, Bluetooth и системный аудиовыход через нативный
  `AVRoutePickerView` в выборе устройства/плеере. CarPlay на macOS недоступен,
  нативного Chromecast-отправителя нет. См.
  [`docs/OUTPUT_ROUTES.md`](docs/OUTPUT_ROUTES.md).
- **Системные разрешения**: `NSLocalNetworkUsageDescription` и
  `NSBonjourServices`; App Sandbox для unsigned-сборки отключён (см.
  [`macos/README.md`](macos/README.md)).

<p align="center">
  <a href="docs/GALLERY.md"><img src="docs/images/macos-home-dark.png" width="220" alt="macOS: виджет, тёмная тема (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/macos-home-light.png" width="220" alt="macOS: виджет, светлая тема (макет)"></a>
  &nbsp;&nbsp;
  <a href="docs/GALLERY.md"><img src="docs/images/macos-equalizer.png" width="220" alt="macOS: эквалайзер (макет)"></a>
</p>
<p align="center"><sub>Дизайн-макеты macOS-виджета (1000×1030); честная пометка и все экраны — в <a href="docs/GALLERY.md">галерее</a>.</sub></p>

### Сборка macOS

Нужны macOS 13+, Xcode 15+ и XcodeGen:

```sh
cd macos
xcodegen generate
xcodebuild test -project RadioMedvedMac.xcodeproj -scheme RadioMedvedMac \
  -destination 'platform=macOS' -derivedDataPath build/DerivedData
xcodebuild -project RadioMedvedMac.xcodeproj -scheme RadioMedvedMac \
  -configuration Release -sdk macosx -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" build
cd ..
mkdir -p dist
ditto -c -k --sequesterRsrc --keepParent \
  macos/build/DerivedData/Build/Products/Release/RadioMedved.app \
  dist/radio-medved-macos.zip
```

Workflow `.github/workflows/macos.yml` (**macOS Widget**) запускается вручную,
на изменения в `macos/**` и в PR, прогоняет XCTest (LAN Sync и помощники
обновлений), собирает unsigned `RadioMedved.app` и выкладывает artifact
`radio-medved-macos`
(`radio-medved-macos.zip`). `.github/workflows/release.yml` прикладывает архив к
GitHub Release. Подробности — в [`macos/README.md`](macos/README.md).

## Локальная синхронизация (LAN Sync)

Все приложения Radio Medved (desktop Windows/Linux, Android, iOS/iPadOS,
macOS) автоматически находят друг друга в одной локальной сети и в обе
стороны синхронизируют состояние эфира: станцию и качество, play/pause/stop,
громкость, mute, а также 10-полосный эквалайзер (полосы, предусилитель, пресет,
включение). Ползунки громкости и эквалайзера обновляются на устройствах
синхронно; изменения воспроизведения не перезапускают уже играющий поток и не
создают эхо-петель. Если на устройстве играет подкаст или превью трека, оно
отправляет `playback: null` и не меняет чужое воспроизведение, но продолжает
синхронизировать громкость/эквалайзер.

- **Активное устройство (v2)**: в state-пакете есть `activeDeviceId`; звук
  эфира воспроизводит **только** выбранное устройство. Остальные показывают
  общую станцию/качество/play-pause и работают пультами: их команды уходят
  активному устройству, локальный аудиопоток при этом не запускается. В плеере
  Android, iOS/iPadOS и macOS кнопка устройства открывает список «Это
  устройство» + онлайн-устройства LAN с отметкой активного и подписью «Играет
  на …»; в desktop-виджете выбор доступен в меню трея → «Устройство
  воспроизведения». При старте с нуля или если активный peer пропал, первое
  локальное действие с эфиром или выбор устройства автоматически назначают
  владельца; самопроизвольного включения звука на всех устройствах нет.
- **Транспорт**: UDP 47820 — multicast `239.255.77.77`, directed subnet
  broadcast на физических интерфейсах и broadcast `255.255.255.255`; для
  Apple-платформ дополнительно Bonjour `_radiomedved._udp` (TXT `v=2`, `id`,
  `name`, `platform`) с unicast `NWConnection`/`NWListener`; на Android —
  `MulticastLock` и `NsdManager`. Аддитивное расширение v2 (тот же `v=2`,
  старые v2-клиенты совместимы) добавляет необязательные транспортные поля
  `addresses`/`listenPort` вне сравниваемого payload и прямой unicast на
  объявленные адреса/порт, выученные endpoints и Bonjour-адреса. Сокеты
  привязываются к физическим LAN-интерфейсам (VPN-интерфейсы `utun`, `ppp`,
  `tun`, `tap`, `wg`, `tailscale` игнорируются), известные peer'ы сохраняются
  локально и получают unicast hello при старте — это сохраняет работу при
  split/full-tunnel VPN, меняющем default route/multicast/Bonjour. Клиенты v1
  игнорируются.
- **VPN-ограничение**: если VPN/firewall полностью блокирует client-to-client
  трафик в LAN или ОС запрещает доступ к локальной сети, обойти это нельзя —
  нужно разрешить локальную сеть/доступ, отключить LAN-blocking или настроить
  split tunneling.
- **Устройство воспроизведения и вывод звука**: `activeDeviceId` LAN Sync
  выбирает, какое приложение владеет эфиром; «Вывод звука» — отдельный
  локальный маршрут на активном устройстве: iOS/iPadOS — AirPlay/Bluetooth
  через нативный `AVRoutePickerView` и CarPlay-аудио только на iPhone
  (одобренный entitlement), без Chromecast; macOS — AirPlay/Bluetooth через
  `AVRoutePickerView`, без CarPlay/Chromecast; Android — Chromecast через
  Google Cast SDK (ресивер `CC1AD845`, опциональные Google Play Services) и
  системные Bluetooth/настройки звука без принудительного A2DP; desktop —
  системный аудиовыход ОС без нативных AirPlay/CarPlay/Chromecast. Громкость/
  mute/эквалайзер синхронизируются как параметры приложения; Chromecast-ресивер
  не получает локальный 10-полосный эквалайзер, а системный маршрут зависит от
  ОС. Матрица — [`docs/OUTPUT_ROUTES.md`](docs/OUTPUT_ROUTES.md).
- **Протокол**: компактный JSON, Lamport `rev` + детерминированный tie-break по
  `deviceId`, heartbeat 2 с, троттлинг ~40 мс, таймаут peer 6 с и `bye` при
  выходе. Полное описание и тест-требования — в
  [`docs/LAN_SYNC.md`](docs/LAN_SYNC.md).
- **Приватность**: только локальная сеть, без облака; шифрования и
  авторизации в v2 нет — протокол рассчитан на доверенную домашнюю сеть.
  Устройства видны в списке выбора устройства и в карточке «Локальная сеть»
  (Android — «О проекте», iOS — «О проекте», macOS — главная/«О проекте»/меню
  строки состояния; desktop — меню трея).

## Вывод звука

Подробная матрица, настройка и ограничения — в
[`docs/OUTPUT_ROUTES.md`](docs/OUTPUT_ROUTES.md). Кратко:

- **iOS/iPadOS**: AirPlay, Bluetooth и системный вывод через нативный
  `AVRoutePickerView` в плеере/листе устройства. CarPlay-аудио — только iPhone
  и только при одобренном Apple entitlement `com.apple.developer.carplay-audio`
  (сцены/шаблоны в приложении); на iPad CarPlay недоступен. Chromecast не
  нативен для iOS, Google Cast SDK не добавляется — AirPlay остаётся нативным
  Apple-маршрутом на ТВ/аудиосистему.
- **macOS**: AirPlay и Bluetooth через нативный `AVRoutePickerView` в выборе
  устройства/плеере; CarPlay недоступен, нативного Chromecast нет.
- **Android**: Chromecast через Google Cast SDK (`CastOptionsProvider`,
  `MediaRouter`, трансляция живого AAC-потока, ресивер по умолчанию
  `CC1AD845`; при отсутствии Google Play Services приложение работает, а Cast
  корректно отключается). Bluetooth/USB/наушники — системный вывод ОС:
  показываются подключённые устройства и кнопки открытия настроек
  Bluetooth/звука Android; приложение не может программно форсировать
  A2DP-маршрут. AirPlay/CarPlay не поддерживаются.
- **Desktop Windows/Linux**: только системный аудиовыход ОС (включая
  Bluetooth/AirPlay-устройства, представленные в ОС); нативных
  AirPlay/CarPlay/Chromecast-отправителей нет.

Chromecast-ресивер воспроизводит AAC-поток сам и не имеет локального
10-полосного эквалайзера; системный маршрут может иметь собственную громкость
и обработку, зависящую от ОС.

## Обновления

Во всех приложениях есть проверка последнего стабильного релиза GitHub
(`releases/latest`) без телеметрии: версии сравниваются как semver, откат
невозможен, черновые и prerelease-релизы пропускаются. Скачиваемые файлы
обязательно сверяются по SHA-256 с asset `SHA256SUMS`; без контрольной суммы
установка отклоняется. Автоматической загрузки без действия пользователя нет.

- **Windows / Linux**: самообновление — скачивание бинарника, проверка
  SHA-256, корректное завершение, замена исполняемого файла helper'ом и
  перезапуск; пункт «Проверить обновления» в трее и баннер в окне.
- **Android**: скачивание APK, проверка SHA-256, пакета, версии и подписи,
  установка через системное подтверждение `PackageInstaller`; требуется
  разрешение «Установка неизвестных приложений» и постоянный release-ключ.
- **iOS / iPadOS**: только проверка версии и кнопка «Открыть релиз» — iOS не
  позволяет приложению самостоятельно установить IPA.
- **macOS**: скачивание ZIP, проверка SHA-256, распаковка и сверка версии,
  замена `RadioMedved.app` после выхода и перезапуск (если папка доступна для
  записи; из App Translocation/`/Volumes/…` — ручная установка со страницы
  релиза).

Полная матрица, ограничения, требования к подписи Android и чек-лист ручной
проверки — в [`docs/UPDATES.md`](docs/UPDATES.md).

## Галерея

Полная галерея всех приложений — [`docs/GALLERY.md`](docs/GALLERY.md):
7 desktop-превью, 12 реальных скриншотов Android (тёмная и светлая тема,
плеер, эквалайзер, история, подкасты, поиск, трек, профиль, вход, «О проекте»),
дизайн-макеты iPhone (5), iPad (5) и macOS-виджета (5), а также праздничные
материалы. Селектор активного устройства LAN Sync v2 в плеерах и меню трея и
новые разделы «Вывод звука» (AirPlay/Bluetooth/CarPlay/Chromecast) добавлены
после съёмки/генерации этих изображений — новые изображения не
генерировались; как всё устроено, описано в [`docs/DESIGN.md`](docs/DESIGN.md),
[`docs/LAN_SYNC.md`](docs/LAN_SYNC.md) и
[`docs/OUTPUT_ROUTES.md`](docs/OUTPUT_ROUTES.md).

| Desktop (Windows/Linux) | Android | iOS / iPadOS (макет) | macOS (макет) |
|:---:|:---:|:---:|:---:|
| <a href="docs/images/desktop-main.png"><img src="docs/images/desktop-main.png" width="160" alt="Desktop-виджет"></a> | <a href="docs/images/android-home.png"><img src="docs/images/android-home.png" width="130" alt="Android: главная"></a> | <a href="docs/images/ios-home-dark.png"><img src="docs/images/ios-home-dark.png" width="130" alt="iOS: главная (макет)"></a> | <a href="docs/images/macos-home-dark.png"><img src="docs/images/macos-home-dark.png" width="150" alt="macOS-виджет: главная (макет)"></a> |

## Сезонное оформление и обратная связь

- **Новогодний логотип** показывается с 25 декабря по 8 января включительно
  (московское время) в Android, iOS/iPadOS, macOS и desktop-виджете (в desktop —
  в квадрате обложки, если обложки трека нет). Исходник —
  [`docs/images/newyear-logo.png`](docs/images/newyear-logo.png).
- **Пасхалка:** в каждом десятом экране загрузки Android, iOS/iPadOS и macOS
  вместо спиннера крутится кот
  ([`docs/images/loading-cat.png`](docs/images/loading-cat.png)); на iOS и macOS
  при включённом Reduce Motion он остаётся неподвижным.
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
- `radio-medved-android.apk` — Android 8.0+ (API 26+), универсальный APK для
  телефонов, планшетов и Android TV / Google TV;
- `radio-medved-ios.ipa` — iOS 16+, универсальная сборка iPhone + iPad,
  неподписанная;
- `radio-medved-macos.zip` — macOS 13+, компактный виджет-стиль
  (`RadioMedved.app`), неподписанная сборка;
- `SHA256SUMS` — контрольные суммы SHA-256.

Эти же assets используют встроенные обновления приложений. Для Android
релизный workflow требует постоянные секреты подписи (см. выше и
[`RELEASING.md`](RELEASING.md)); начиная с v0.5.1 обновления поверх сохраняют
данные. Для перехода с v0.5.0 (эфемерный debug-ключ CI) нужно один раз удалить
старую версию Android-приложения и установить APK v0.5.1 вручную.

Каталог `dist/` не коммитится в Git (см. `.gitignore`). Инструкция по
публикации релизов — в [RELEASING.md](RELEASING.md).

### GitHub Actions

- `.github/workflows/desktop.yml` — **Desktop Widget** (`cargo fmt --check`,
  `cargo test --locked` включая updater, `cargo clippy -D warnings`, Windows
  cross-check);
- `.github/workflows/android.yml` — **Android APK** (`testDebugUnitTest`
  включая `UpdatePolicyTest`, `lintDebug`, `assembleRelease` с опциональной
  постоянной подписью из секретов и проверка phone/tablet/TV-манифеста и
  `REQUEST_INSTALL_PACKAGES`), artifact `radio-medved-android`;
- `.github/workflows/ios.yml` — **iOS / iPadOS IPA** (XcodeGen + `xcodebuild
  test` на симуляторе + сборка на `macos-latest`, проверка iPhone+iPad),
  artifact `radio-medved-ios`;
- `.github/workflows/macos.yml` — **macOS Widget** (XCTest LAN Sync и
  `UpdateSupportTests` + unsigned `.app` → `radio-medved-macos.zip` на
  `macos-latest`), artifact `radio-medved-macos`;
- `.github/workflows/release.yml` — запускается при пуше тега `v*`, собирает
  Linux, Windows, Android (с обязательной постоянной подписью), iOS/iPadOS и
  macOS, считает `SHA256SUMS` и создаёт GitHub Release.

Быстрый выпуск новой версии:

```sh
git tag -a v0.5.1 -m "Radio Medved Widget v0.5.1"
git push origin main
git push origin v0.5.1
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
radio-medved-widget --check-update              # проверить обновление на GitHub
radio-medved-widget --hidden                    # стартовать сразу в трей
```

## Структура проекта

```
src/
  main.rs             CLI и точка входа
  model.rs            станции, качества, состояние UI/трея, конфиг
  equalizer.rs        10-полосный эквалайзер: настройки, пресеты, биквады
  lan_sync.rs         LAN Sync v2: UDP multicast/broadcast/unicast, физические интерфейсы, Lamport, peers, activeDeviceId
  controller.rs       станции/качество, плей/пауза, громкость/mute, эквалайзер
  audio.rs            ADTS-парсер, AAC-декодер, очередь PCM, эквалайзер, rodio
  metadata.rs         now-playing API и обложки
  updater.rs          GitHub Releases, semver, SHA256SUMS/SHA-256, helper замены и перезапуска
  ui.rs               раскладка 360×432 (Fluent/Flat), hit-test, отрисовка tiny-skia
  platform/
    mod.rs            абстракция платформ (запуск Linux/Windows)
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
  DESIGN.md           обзор дизайн-системы desktop / Android / iOS / macOS
  LAN_SYNC.md         протокол локальной синхронизации LAN Sync v2
  OUTPUT_ROUTES.md    вывод звука: AirPlay/Bluetooth, CarPlay (iPhone), Chromecast (Android), системный вывод
  UPDATES.md          обновления и самообновление: матрица платформ, SHA-256, подпись Android, ограничения
  images/             логотипы, скриншоты Android, превью desktop, макеты iOS/iPad/macOS
android/              нативное Android-приложение (Kotlin, Compose, Media3) для телефонов, планшетов и Android TV
  app/src/main/java/ru/radiomedved/app/
    data/             API сайта, cookie-сессия, настройки, авторизация
    audio/            кастомный 10-полосный DSP-эквалайзер (Media3 AudioProcessor) и системные аудиовыходы
    cast/             Chromecast: Google Cast SDK, CastOptionsProvider, CastOutputManager
    update/           встроенное обновление APK: GitHub API, SHA-256, подпись, PackageInstaller
    playback/         MediaSessionService, ExoPlayer, уведомление, плитка и метаданные
    sync/             LAN Sync v2: протокол, Lamport, активное устройство, MulticastSocket/NSD
    ui/               Compose-экраны, тема, адаптивные phone/tablet/TV раскладки
  DESIGN.md           дизайн-система и аудит Android
ios/                  универсальное iPhone/iPad-приложение (SwiftUI, AVFoundation, MediaPlayer)
  project.yml         проект XcodeGen (TARGETED_DEVICE_FAMILY = 1,2)
  RadioMedved/        исходники, UpdateChecker.swift, LanSync.swift/Protocol.swift, CarPlaySceneDelegate.swift, ресурсы, Info.plist, entitlements, ассеты
  RadioMedvedTests/   XCTest helper'ов LAN Sync и проверки обновлений (UpdateCheckerTests)
  DESIGN.md           дизайн-система, iPad-адаптация и аудит iOS
macos/                компактный macOS-виджет в стиле iPhone (SwiftUI/AppKit, macOS 13+)
  project.yml         проект XcodeGen: приложение + XCTest протокола LAN Sync
  RadioMedvedMac/     исходники, AppUpdater.swift/UpdateSupport.swift, LanSync.swift/Protocol.swift, ресурсы, Info.plist
  RadioMedvedMacTests/ XCTest LAN Sync и помощников обновлений (UpdateSupportTests)
  DESIGN.md           дизайн-система macOS-виджета
```

## Ограничения

- Windows `.exe` не подписан: SmartScreen может предупредить при первом
  запуске. Установщика нет, приложение portable.
- Linux-бинарник требует стандартные библиотеки рабочего стола (GTK3,
  AppIndicator, ALSA/Pulse); полностью статической сборки GTK нет.
- Поток живой, без перемотки. Пауза останавливает поток, продолжение
  переподключается к эфиру.
- Desktop-виджет выводит звук через системный аудиовыход ОС (WASAPI/ALSA/Pulse,
  включая Bluetooth/AirPlay-устройства, представленные в ОС); отдельного выбора
  аудиоустройства в приложении и нативных AirPlay/CarPlay/Chromecast-
  отправителей нет; запись эфира не предусмотрена.
- Для работы нужен интернет к `radiomedved.ru` и `air.radiomedved.ru`.
- Desktop-виджет — компактное растровое окно без дерева доступности и обхода
  по `Tab`; доступность обеспечивается контрастом, хит-зонами, горячими
  клавишами и медиа-кнопками ОС. Визуальная приёмка на Windows/Linux остаётся
  ручной.
- Обновления: встроенная проверка использует только публичный GitHub API и
  `SHA256SUMS`, без телеметрии; откат версий невозможен. На iOS/iPadOS
  приложение не может самостоятельно установить IPA — доступны только проверка
  и переход на страницу релиза. На Android установка требует разрешения
  «Установка неизвестных приложений» и системного подтверждения; APK ≤ 0.5.0
  подписаны несохранившимся эфемерным debug-ключом CI, поэтому для v0.5.1
  нужна одноразовая ручная переустановка, а с v0.5.1 — постоянный release-ключ
  из секретов CI. На Windows/Linux замена возможна только при праве записи в
  каталог исполняемого файла; на macOS — только для `.app` в папке с правом
  записи (не из App Translocation/`/Volumes/…`). SHA-256 подтверждает
  целостность относительно `SHA256SUMS`, но не заменяет подпись кода: сборки
  Windows/macOS/iOS не подписаны, а реальные окна установки, замены и
  перезапуска требуют ручной smoke-проверки на устройствах/ОС (локально
  проверяются сборка, тесты, lint и синтаксис helper-скриптов).
- iOS/iPadOS IPA и macOS-архив в CI не подписаны: для установки IPA нужно
  переподписать своим Apple ID или собрать в Xcode с командой разработчика;
  macOS `.app` при первом запуске может потребовать подтверждение Gatekeeper.
  Изображения iOS, iPad и macOS в галерее — честно помеченные дизайн-макеты до
  сборки/съёмки на реальных устройствах; полная компиляция SwiftUI/AppKit,
  VoiceOver, Split View/Stage Manager и macOS-приёмка выполняются в GitHub
  Actions/на устройстве.
- Android-приложение проверено сборкой, `lintDebug`, JVM-тестами и снято на
  эмуляторе Android 15 (Pixel 6); TalkBack, планшетные раскладки и Android TV
  (пульт, Leanback-лаунчер, плитка быстрых настроек) стоит дополнительно
  проверить на реальных устройствах.
- LAN Sync v2 работает только в локальной сети, без шифрования и авторизации;
  на iOS/macOS нужен доступ к локальной сети (`NSLocalNetworkUsageDescription`,
  Bonjour `_radiomedved._udp`), на Android — `CHANGE_WIFI_MULTICAST_STATE`.
  Клиенты v1 игнорируются; новые транспортные поля `addresses`/`listenPort`
  аддитивны и сохраняют совместимость со старыми приложениями v2. Прямой
  LAN-транспорт (физические интерфейсы, directed broadcast, unicast на
  объявленные адреса/порт и сохранённые endpoints) обходит типичные проблемы
  split/full-tunnel VPN с default route/multicast/Bonjour, но не может обойти
  VPN/firewall, полностью блокирующий client-to-client трафик, или запрет
  локальной сети со стороны ОС. Ручной smoke-тест синхронизации и переноса
  звука между реальными устройствами остаётся обязательной проверкой после
  установки.
- Вывод звука: AirPlay/Bluetooth на Apple и Chromecast на Android требуют
  ручной проверки на реальных устройствах и в реальной локальной сети.
  CarPlay-аудио доступно только на iPhone и только при одобренном Apple
  entitlement `com.apple.developer.carplay-audio`, на iPad CarPlay недоступен.
  Chromecast требует доступных Google Play Services (при их отсутствии Cast
  корректно отключается) и не получает локальный 10-полосный эквалайзер
  приложения; телефон и Chromecast должны быть доступны друг другу в LAN.
  Bluetooth на Android остаётся системным маршрутом — приложение не может
  принудительно выбрать A2DP. Desktop не имеет нативных AirPlay/CarPlay/
  Chromecast-отправителей. Подробнее — [`docs/OUTPUT_ROUTES.md`](docs/OUTPUT_ROUTES.md).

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
