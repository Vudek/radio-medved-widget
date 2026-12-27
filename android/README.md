# Radio Medved для Android

Нативное Android-приложение (Kotlin, Jetpack Compose, Media3/ExoPlayer) в
стилистике официального сайта `radiomedved.ru`: тёмная тема `#121212`, акцент
`#FF8A00`, карточки с мягкими границами, шрифт Figtree.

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
- **О проекте**: тексты, контакты, донат-ссылка из `/api/settings`.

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
    theme/Theme.kt         цвета, Figtree, Material3
    Components.kt          карточки, кнопки, мини-плеер, обложки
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
```

## Сборка

Требования: JDK 17, Android SDK platform 35 и build-tools 35.0.0.

```sh
cd android
./gradlew assembleDebug
./gradlew assembleRelease
./gradlew testDebugUnitTest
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
  (`workflow_dispatch`), а также на push/PR с изменениями в `android/`; кладёт
  `radio-medved-android.apk` в artifacts.
- `.github/workflows/release.yml` — при пуше тега `v*` дополнительно собирает
  Android APK и прикладывает его к релизу вместе с Windows/Linux сборками и
  `SHA256SUMS`.

## Ограничения

- Поток живой, без перемотки; пауза останавливает соединение, продолжение
  переподключается к актуальному эфиру.
- Эквалайзер работает для всего аудио приложения (эфир, подкасты, превью),
  системный звук других приложений не затрагивается.
- Приватные функции (избранное, комментарии, тест, профиль) требуют входа в
  аккаунт сайта и наличия сети.

## Лицензии

Код приложения — MIT (как и корневой проект). Шрифт Figtree — SIL OFL 1.1
(`Figtree-OFL.txt`). Названия, логотипы, контент, API и аудиопотоки Radio
Medved / Zoomer Radio принадлежат их правообладателям.
