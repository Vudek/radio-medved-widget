# Галерея Radio Medved

Все изображения ниже помогают оценить интерфейс приложений до скачивания.
Скриншоты Android сделаны на реальном приложении в эмуляторе Android 15
(Pixel 6, 1080×2400), desktop-превью сгенерированы тем же рендерером, что и
окно виджета, а изображения iOS, iPad и macOS — **дизайн-макеты по текущей
вёрстке SwiftUI** (в Linux-окружении нельзя запустить Xcode/симулятор; настоящие
скриншоты появятся после сборки на macOS).

Общая дизайн-система: [`DESIGN.md`](DESIGN.md), Android —
[`../android/DESIGN.md`](../android/DESIGN.md), iOS/iPadOS —
[`../ios/DESIGN.md`](../ios/DESIGN.md), macOS —
[`../macos/DESIGN.md`](../macos/DESIGN.md). Протокол LAN Sync —
[`LAN_SYNC.md`](LAN_SYNC.md).

> **Сезонное оформление.** С 25 декабря по 8 января (по московскому времени)
> в приложениях показывается новогодний логотип Medved — он виден на свежих
> скриншотах Android и в desktop-превью. На макетах iOS оставлен обычный
> логотип. В каждом десятом экране загрузки вместо спиннера крутится кот
> ([`images/loading-cat.png`](images/loading-cat.png)) — маленькая пасхалка
> Android и iOS.

## Desktop-виджет (Windows / Linux)

Превью получены командой `radio-medved-widget --render-preview <каталог>` из
того же `Renderer`, что рисует вертикальное окно 360×432 в стиле Windows 10
Fluent / Flat (без скруглений, теней и градиентов); метаданные и обложка
взяты из эфира Radio Medved на момент генерации.

| Основной вид | Наведение на станцию | Пауза |
|:---:|:---:|:---:|
| <img src="images/desktop-main.png" width="260" alt="Desktop-виджет: воспроизведение"> | <img src="images/desktop-hover.png" width="260" alt="Desktop-виджет: наведение на станцию"> | <img src="images/desktop-paused.png" width="260" alt="Desktop-виджет: пауза"> |
| **Громкость** | **Выбор качества вещания** | **Эфир остановлен** |
| <img src="images/desktop-volume.png" width="260" alt="Desktop-виджет: ползунок громкости"> | <img src="images/desktop-quality.png" width="260" alt="Desktop-виджет: меню качества"> | <img src="images/desktop-idle.png" width="260" alt="Desktop-виджет: эфир остановлен"> |

| Эквалайзер |
|:---:|
| <img src="images/desktop-equalizer.png" width="260" alt="Desktop-виджет: вкладка эквалайзера"> |

Возможности окна: обложка трека 84×84 px (с логотипом станции или сезонным
новогодним логотипом при отсутствии обложки), крупный заголовок Light (300),
строка метаданных с исполнителем и статусом `320 kbps • AAC`, квадратные
кнопки Play/Pause, Prev, Next, Mute, тонкий ползунок громкости 2 px с
квадратным бегунком, разделитель 1 px, вкладки «Станции» и «Эквалайзер».
Список станций — с логотипами 32×32 px: активная строка выделена сплошной
оранжевой заливкой без контура, наведение — лёгкой подложкой фона. На вкладке
«Эквалайзер» — 10 полос (32 Гц … 16 кГц, ±12 дБ), предусилитель, сетка
пресетов 3×3 в один клик, тумблер `Вкл/Выкл` и `Сброс`; нулевые значения
показываются как `0.0`, DSP совпадает с Android/iOS. Также доступны компактный
горизонтальный выбор качества `320 kbps • AAC` / `128 kbps • AAC`, горячие
клавиши (`Space`, `M`, `←/→`, `↑/↓`, `1/2`, `Q`, `Esc`) и меню в системном
трее.

## Android

Реальные скриншоты приложения (тёмная и светлая тема, экран 1080×2400,
уменьшено до 720 px по ширине для документации). На скриншотах виден
новогодний логотип, обновлённые контакты с иконками VK/Telegram и строка
связи с разработчиком.

| Главная (тёмная) | Главная (светлая) | Плеер |
|:---:|:---:|:---:|
| <img src="images/android-home.png" width="230" alt="Android: главная, тёмная тема"> | <img src="images/android-home-light.png" width="230" alt="Android: главная, светлая тема"> | <img src="images/android-player.png" width="230" alt="Android: плеер"> |

| Эквалайзер | История эфира | Подкасты |
|:---:|:---:|:---:|
| <img src="images/android-equalizer.png" width="230" alt="Android: эквалайзер"> | <img src="images/android-history.png" width="230" alt="Android: история эфира"> | <img src="images/android-podcasts.png" width="230" alt="Android: подкасты"> |

| Выпуск подкаста | Поиск | Страница трека |
|:---:|:---:|:---:|
| <img src="images/android-podcast.png" width="230" alt="Android: выпуски подкаста"> | <img src="images/android-search.png" width="230" alt="Android: поиск треков"> | <img src="images/android-track.png" width="230" alt="Android: страница трека"> |

| Профиль | Вход по почте | О проекте |
|:---:|:---:|:---:|
| <img src="images/android-profile.png" width="230" alt="Android: профиль"> | <img src="images/android-auth.png" width="230" alt="Android: вход по почте"> | <img src="images/android-about.png" width="230" alt="Android: о проекте"> |

В приложении также доступны: новинки, чарт, избранное, тест треков,
комментарии, VK-вход, настройки сайта из `/api/settings` (видимость разделов,
доната, гостевого баннера) и полноценный 10-полосный эквалайзер. Один
универсальный APK адаптирован под телефоны, планшеты (левая `NavigationRail`,
3–4 колонки, двухколоночный плеер) и Android TV / Google TV (Leanback-лаунчер,
баннер, боковое меню, D-pad-фокус), а также добавляет медиа-уведомление,
плитку быстрых настроек «Радио» и карточку «Локальная сеть» в «О проекте»
(скриншоты Android в галерее сделаны до добавления LAN-карточки).

## iOS

**Важно:** это дизайн-макеты (HTML/CSS → PNG), повторяющие текущие экраны
SwiftUI и токены из `ios/DESIGN.md`, а не снимки с устройства. Они показывают
тёмную и светлую тему, плеер, эквалайзер и тест треков; реальные скриншоты
можно получить после первой сборки в Xcode/симуляторе.

| Главная (тёмная) | Главная (светлая) |
|:---:|:---:|
| <img src="images/ios-home-dark.png" width="280" alt="iOS: главная, тёмная тема (макет)"> | <img src="images/ios-home-light.png" width="280" alt="iOS: главная, светлая тема (макет)"> |

| Плеер | Эквалайзер | Тест треков |
|:---:|:---:|:---:|
| <img src="images/ios-player.png" width="230" alt="iOS: плеер (макет)"> | <img src="images/ios-equalizer.png" width="230" alt="iOS: эквалайзер (макет)"> | <img src="images/ios-test.png" width="230" alt="iOS: тест треков (макет)"> |

## iPad

**Важно:** это дизайн-макеты (1366×1024 / 768×1024), повторяющие текущую
вёрстку SwiftUI для iPad из `ios/DESIGN.md`, а не снимки с устройства. На них
показаны постоянная боковая панель/рейка, двухколоночная главная, двухпанельный
плеер, двухколоночный эквалайзер и сетка подкастов в светлой и тёмной темах.

| iPad: главная (тёмная, альбомная) | iPad: главная (светлая, портретная) |
|:---:|:---:|
| <img src="images/ipad-home-dark.png" width="420" alt="iPad: главная, тёмная тема (макет)"> | <img src="images/ipad-home-light.png" width="260" alt="iPad: главная, светлая тема (макет)"> |

| Плеер | Эквалайзер | Подкасты |
|:---:|:---:|:---:|
| <img src="images/ipad-player.png" width="280" alt="iPad: плеер (макет)"> | <img src="images/ipad-equalizer.png" width="280" alt="iPad: эквалайзер (макет)"> | <img src="images/ipad-discover.png" width="280" alt="iPad: подкасты (макет)"> |

## macOS-виджет

**Важно:** это дизайн-макеты (1000×1030), сгенерированные
`macos/scripts/render_mockups.py` по токенам и вёрстке SwiftUI, а не снимки с
реального Mac. Показано компактное окно-виджет в стиле iPhone-версии на фоне
рабочего стола macOS с меню-баром; на главной также видна карточка «Локальная
сеть» с двумя устройствами.

| macOS: главная (тёмная) | macOS: главная (светлая) |
|:---:|:---:|
| <img src="images/macos-home-dark.png" width="300" alt="macOS-виджет: главная, тёмная тема (макет)"> | <img src="images/macos-home-light.png" width="300" alt="macOS-виджет: главная, светлая тема (макет)"> |

| Плеер | Эквалайзер | История эфира |
|:---:|:---:|:---:|
| <img src="images/macos-player.png" width="260" alt="macOS-виджет: плеер (макет)"> | <img src="images/macos-equalizer.png" width="260" alt="macOS-виджет: эквалайзер (макет)"> | <img src="images/macos-history.png" width="260" alt="macOS-виджет: история эфира (макет)"> |

## Праздничные и брендовые материалы

| Новогодний логотип (25.12–08.01) | Кот из пасхалки (каждая 10-я загрузка) | Логотип Radio Medved |
|:---:|:---:|:---:|
| <img src="images/newyear-logo.png" width="180" alt="Новогодний логотип Radio Medved"> | <img src="images/loading-cat.png" width="150" alt="Кот для пасхалки загрузки"> | <img src="images/radio-medved-logo.png" width="160" alt="Логотип Radio Medved"> |

## Как обновить галерею

- **Desktop:** `cargo run --locked -- --render-preview docs/images` (перезапишет
  семь файлов `desktop-*.png`; текущие дата и эфир влияют на сезонный
  логотип, трек, исполнителя и обложку).
- **Android:** собрать `./gradlew assembleDebug`, установить APK в эмулятор,
  сделать `adb exec-out screencap -p > файл.png`; в репозитории изображения
  уменьшены до ширины 720 px.
- **iOS / iPadOS:** после появления macOS/Xcode сделать скриншоты в
  симуляторе iPhone и iPad и заменить ими макеты `ios-*.png` и `ipad-*.png`
  (не выдавать макеты за реальные снимки).
- **macOS:** пересобрать макеты командой
  `python3 macos/scripts/render_mockups.py` или заменить их настоящими
  скриншотами окна после сборки в Xcode.
