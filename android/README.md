# Radio Medved для Android

Нативное Android-приложение (Kotlin, Jetpack Compose, Media3/ExoPlayer) в
брендинге Radio Medved. Интерфейс следует Material 3 и принципам доступности
(адаптация Apple HIG-оптики из набора `apple-design`): системная
светлая/тёмная тема, контрастная палитра, крупные зоны нажатия, TalkBack-
семантика, Figtree в заголовках и акцентах. Дизайн-система, токены и контраст —
в [`DESIGN.md`](DESIGN.md), скриншоты всех экранов — в
[`../docs/GALLERY.md`](../docs/GALLERY.md).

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
  playback/
    PlaybackService.kt     MediaSessionService, ExoPlayer, метаданные, reconnect
    PlaybackController.kt  MediaController для UI/Compose
  ui/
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
    MiscScreens.kt         полноэкранный плеер, «О проекте»
    AuthUi.kt              модальный вход и VK WebView
    App.kt                 навигация, нижняя панель, мини-плеер
  src/test/java/.../
    EqualizerAudioProcessorTest.kt  тесты DSP эквалайзера
    ui/UiFormattingTest.kt          склонения, форматирование, сезон, пасхалка
```

## Сборка

Требования: полный JDK 17 (с `jlink`, например Temurin), Android SDK
platform 35 и build-tools 35.0.0.

```sh
cd android
./gradlew testDebugUnitTest lintDebug assembleDebug
./gradlew assembleRelease
```

APK:

- debug: `app/build/outputs/apk/debug/app-debug.apk`
- release: `app/build/outputs/apk/release/app-release.apk`

Release подписывается ключом, если заданы переменные окружения
`ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD`; иначе используется debug-ключ (APK пригоден для
установки и тестирования).

### GitHub Actions

- `.github/workflows/android.yml` (**Android APK**) — запускается вручную
  (`workflow_dispatch`), а также на push/PR с изменениями в `android/`;
  запускает `testDebugUnitTest assembleRelease` и кладёт
  `radio-medved-android.apk` в artifacts.
- `.github/workflows/release.yml` — при пуше тега `v*` дополнительно собирает
  Android APK и прикладывает его к релизу вместе с Windows/Linux сборками и
  `SHA256SUMS`.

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
- Визуальная приёмка выполнена на эмуляторе Android 15; TalkBack и системные
  жесты стоит дополнительно проверить на физическом устройстве.

## Лицензии

Код приложения — MIT (как и корневой проект). Шрифт Figtree — SIL OFL 1.1
(`Figtree-OFL.txt`). Названия, логотипы, контент, API и аудиопотоки Radio
Medved / Zoomer Radio принадлежат их правообладателям.
