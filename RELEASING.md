# Выпуск релиза через GitHub Actions

Этот гайд описывает, как одной командой собрать и опубликовать новую версию
**Radio Medved Widget** сразу для всех платформ через GitHub Actions:

- Linux x86_64;
- Windows x86_64;
- Android APK (телефоны, планшеты и Android TV);
- iOS / iPadOS IPA (unsigned, универсальная сборка iPhone + iPad);
- macOS-виджет `radio-medved-macos.zip` (unsigned `.app`).

Сборка запускается тегом `v*` workflow-файлом
[`.github/workflows/release.yml`](.github/workflows/release.yml). Он собирает
все платформы, считает `SHA256SUMS` и создаёт GitHub Release с
вложениями. Эти же файлы и `SHA256SUMS` использует встроенная проверка
обновлений приложений (см. [`docs/UPDATES.md`](docs/UPDATES.md)). Готовые
файлы в Git не коммитятся — каталог `dist/` добавлен в `.gitignore`.

## Как это устроено

При пуше тега вида `v0.5.1` запускаются шесть заданий:

| Job | Runner | Что делает | Артефакт |
| --- | --- | --- | --- |
| `build-linux` | `ubuntu-latest` | `cargo build --release --locked` с GTK3/AppIndicator/ALSA | `radio-medved-widget-linux-x86_64` |
| `build-windows` | `ubuntu-latest` | Кросс-сборка `x86_64-pc-windows-gnu` + `windres` | `radio-medved-widget-windows-x86_64.exe` |
| `build-android` | `ubuntu-latest` | JDK 17, Android SDK 35, обязательное декодирование постоянного release-keystore из секретов, `testDebugUnitTest lintDebug assembleRelease`, проверка phone/tablet/Android TV-манифеста, LAN-разрешения и `REQUEST_INSTALL_PACKAGES` скриптом `scripts/verify-android-apk.sh` | `radio-medved-android.apk` (универсальный для телефонов, планшетов и Android TV, подписан постоянным release-ключом) |
| `build-ios` | `macos-latest` | XcodeGen + `xcodebuild test` на доступном iPhone-симуляторе + `xcodebuild` под `iphoneos` без подписи, проверка `UIDeviceFamily` и iPad-ориентаций | `radio-medved-ios.ipa` (iPhone + iPad, unsigned) |
| `build-macos` | `macos-latest` | XcodeGen + `xcodebuild test` (LAN Sync и помощники обновлений) + Release-сборка `.app` без подписи + `ditto`-архив | `radio-medved-macos.zip` (macOS-виджет, unsigned) |
| `publish` | `ubuntu-latest` | Скачивает артефакты, считает `SHA256SUMS`, создаёт GitHub Release | 5 файлов + `SHA256SUMS` |

Права workflow: у всех job'ов только `contents: read`, а `contents: write`
выдаётся лишь заданию `publish` для создания релиза. Для сборки релизного APK
нужны секреты Android-подписи (`ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) —
см. раздел 7; без них job `build-android` останавливается с ошибкой, чтобы не
выпустить APK, подписанный случайным debug-ключом.

Отдельные workflow нужны для быстрой проверки без создания релиза:

- **Actions → Desktop Widget → Run workflow** — `.github/workflows/desktop.yml`,
  `cargo fmt --check`, `cargo test --locked`, `cargo clippy -D warnings` и
  Windows cross-check `cargo check --target x86_64-pc-windows-gnu`;
- **Actions → Android APK → Run workflow** — `.github/workflows/android.yml`,
  запускает `testDebugUnitTest lintDebug assembleRelease` (с постоянной
  подписью, если секреты заданы, иначе с debug-подписью), проверяет
  Leanback-лаунчер, баннер, `resizeableActivity`, плитку быстрых настроек,
  MediaSessionService и `REQUEST_INSTALL_PACKAGES` скриптом
  `scripts/verify-android-apk.sh` и выкладывает artifact
  `radio-medved-android`;
- **Actions → iOS / iPadOS IPA → Run workflow** — `.github/workflows/ios.yml`,
  собирает unsigned IPA (iPhone + iPad) и выкладывает artifact
  `radio-medved-ios`;
- **Actions → macOS Widget → Run workflow** — `.github/workflows/macos.yml`,
  прогоняет XCTest LAN Sync и `UpdateSupportTests`, собирает unsigned
  macOS-виджет `RadioMedved.app` и выкладывает `radio-medved-macos.zip`
  (artifact `radio-medved-macos`).

> **Важно:** обычный push в `main` не запускает `release.yml` и не собирает
> Linux/Windows. Android, iOS и macOS workflow запускаются на push в `main`
> только при изменениях в `android/**`, `ios/**` и `macos/**` соответственно
> (а также `docs/LAN_SYNC.md` для мобильных/Apple-платформ). Полный релиз на все
> платформы запускается только тегом `v*`.

## 1. Подготовка версии

Перед релизом обновите версию во всех местах (пример для `0.5.1`, build 6):

| Файл | Что менять |
| --- | --- |
| `Cargo.toml` | `version = "0.5.1"` |
| `Cargo.lock` | версия корневого пакета `radio-medved-widget` (`0.5.1`) |
| `android/app/build.gradle.kts` | `versionName = "0.5.1"`, `versionCode = 6` (увеличивать на 1) |
| `ios/project.yml` | `MARKETING_VERSION: "0.5.1"`, `CURRENT_PROJECT_VERSION: "6"` (увеличивать на 1) |
| `ios/RadioMedved/Models.swift` | fallback `AppInfo.version` — `"0.5.1"` |
| `macos/project.yml` | `MARKETING_VERSION: "0.5.1"`, `CURRENT_PROJECT_VERSION: "6"` (увеличивать на 1) |
| `macos/RadioMedvedMac/Models.swift` | fallback `AppInfo.version` — `"0.5.1"` |

`Cargo.lock` удобно обновить автоматически после правки `Cargo.toml`:

```sh
cargo check
git diff -- Cargo.lock   # убедиться, что изменилась только версия пакета
```

После обновления `Cargo.lock` все дальнейшие команды запускайте с `--locked`.

## 2. Локальная проверка перед тегом

Убедитесь, что ветка `main` актуальна и рабочее дерево чистое:

```sh
git checkout main
git pull --ff-only
git status
```

### Desktop (Linux / Windows cross-check)

```sh
cargo fmt -- --check
cargo test --locked
cargo clippy --all-targets --locked -- -D warnings
cargo check --locked --target x86_64-pc-windows-gnu
cargo run --locked -- --check-update   # необязательно: проверка GitHub Releases
```

При необходимости можно проверить превью окна:

```sh
cargo run --locked -- --render-preview /tmp/desktop-preview
```

### Android (если установлен JDK 17 + Android SDK 35)

```sh
cd android
./gradlew testDebugUnitTest lintDebug assembleRelease --no-daemon
cd ..
./scripts/verify-android-apk.sh android/app/build/outputs/apk/release/app-release.apk
```

Скрипт проверяет через `aapt2`, что release APK действительно универсальный:
есть `LEANBACK_LAUNCHER`, необязательные leanback/touchscreen-фичи, ТВ-баннер,
`resizeableActivity`, разрешение `CHANGE_WIFI_MULTICAST_STATE` для LAN Sync,
разрешение `REQUEST_INSTALL_PACKAGES` для встроенного обновления, сервис
плитки быстрых настроек «Радио» и `MediaSessionService` для
медиа-уведомления / «медиа-островка». JVM-тесты включают `UpdatePolicyTest`
(версии, SHA-256, asset'ы обновлений и тексты ошибок).

### iOS / iPadOS

Локально iOS/iPadOS собирается только на macOS с Xcode и XcodeGen:

```sh
cd ios
xcodegen generate
xcodebuild test \
  -project RadioMedved.xcodeproj \
  -scheme RadioMedved \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -derivedDataPath build/DerivedData
xcodebuild \
  -project RadioMedved.xcodeproj \
  -scheme RadioMedved \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  build
```

`xcodebuild test` запускает `RadioMedvedTests`, включая `UpdateCheckerTests`
(разбор/сравнение версий, URL релиза и тексты ошибок). Если macOS под рукой
нет, проверьте iOS/iPadOS через GitHub Actions до создания тега:
**Actions → iOS / iPadOS IPA → Run workflow** (ветка `main`). Дождитесь
зелёного статуса. Это самый надёжный способ поймать ошибки Swift/Xcode до
релиза; системные окна установки и проверку обновлений всё равно стоит
принять на устройстве/симуляторе.

### macOS-виджет

Локально macOS-приложение собирается и тестируется только на macOS с Xcode 15+
и XcodeGen:

```sh
cd macos
xcodegen generate
xcodebuild test \
  -project RadioMedvedMac.xcodeproj \
  -scheme RadioMedvedMac \
  -destination 'platform=macOS' \
  -derivedDataPath build/DerivedData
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
cd ..
mkdir -p dist
ditto -c -k --sequesterRsrc --keepParent \
  macos/build/DerivedData/Build/Products/Release/RadioMedved.app \
  dist/radio-medved-macos.zip
```

`xcodebuild test` в `macos/` запускает XCTest протокола LAN Sync и
`UpdateSupportTests` (semver, `SHA256SUMS`, URL, распаковка/Info.plist,
ограничения путей). Если macOS под рукой нет, проверьте через GitHub Actions
до создания тега: **Actions → macOS Widget → Run workflow** (ветка `main`).

## 3. Коммит и push основной ветки

Закоммитьте обновление версии (и все изменения, которые входят в релиз):

```sh
git add Cargo.toml Cargo.lock android/app/build.gradle.kts ios/project.yml macos/project.yml
git add -A   # если в релиз входят и другие изменения
git commit -m "Prepare release v0.5.1"
git push origin main
```

После push в `main`:

- если менялись файлы в `ios/**` (включая `ios/project.yml`), автоматически
  стартует workflow **iOS / iPadOS IPA** (XCTest и сборка приложения);
- если менялись файлы в `macos/**` (включая `macos/project.yml`), стартует
  **macOS Widget** (тесты LAN Sync и помощников обновлений + сборка `.app`);
- если менялись файлы в `android/**` (включая `build.gradle.kts`), стартует
  **Android APK**;
- дождитесь успешного завершения этих проверок во вкладке **Actions**.

Если версия менялась только в desktop-файлах и вы хотите перестраховаться,
запустите **Android APK**, **iOS / iPadOS IPA** и **macOS Widget** вручную
через **Run workflow**.

## 4. Создание тега и запуск релиза

Тег должен указывать на тот же коммит, который уже лежит в `main`:

```sh
git tag -a v0.5.1 -m "Radio Medved Widget v0.5.1"
git push origin v0.5.1
```

Пуш запускает workflow **Release**. Откройте вкладку **Actions → Release** и
дождитесь завершения всех шести заданий. Если установлен GitHub CLI:

```sh
gh run list --workflow Release --limit 5
gh run watch
```

После успешного `publish` во вкладке **Releases** появится релиз `v0.5.1` с
вложениями:

- `radio-medved-widget-linux-x86_64`
- `radio-medved-widget-windows-x86_64.exe`
- `radio-medved-android.apk`
- `radio-medved-ios.ipa`
- `radio-medved-macos.zip`
- `SHA256SUMS`

## 5. Проверка релиза

Через GitHub CLI:

```sh
gh release view v0.5.1
gh release download v0.5.1 --dir dist-release
(cd dist-release && sha256sum -c SHA256SUMS)
```

Или вручную: **Releases → v0.5.1 → Assets**, скачать файлы и сверить
контрольные суммы. Артефакты каждой платформы также лежат в соответствующем
job'е workflow **Release** (раздел Artifacts). Встроенные обновления
приложений используют тот же релиз `releases/latest`, asset своей платформы и
`SHA256SUMS`; если в релизе нет нужного asset'а или файла контрольных сумм,
обновление корректно отклонит его и предложит страницу релиза.

Что учитывать при установке:

- **Linux** — бинарник динамически линкуется с GTK3, AppIndicator и
  ALSA/Pulse; нужны стандартные библиотеки рабочего стола;
- **Windows** — portable `.exe` без установщика и без подписи, SmartScreen
  может предупредить при первом запуске;
- **Android** — один универсальный APK ставится на телефоны, планшеты и
  Android TV / Google TV. Релизный workflow требует постоянную release-подпись
  из секретов (см. раздел 7); debug-подпись остаётся только у обычного
  CI/PR-workflow без секретов. APK ≤ 0.5.0 подписаны несохранившимся
  эфемерным ключом, поэтому для перехода на v0.5.1 один раз удалите старую
  версию и установите APK вручную; начиная с v0.5.1 обновления поверх
  сохраняют данные;
- **iOS / iPadOS** — IPA не подписан. Для установки переподпишите его через
  AltStore / SideStore / Sideloadly / TrollStore или соберите в Xcode со своей
  командой разработчика;
- **macOS** — `radio-medved-macos.zip` содержит неподписанный `RadioMedved.app`
  (универсальный виджет-стиль). При первом запуске Gatekeeper может попросить
  подтверждение (ПКМ → «Открыть») либо переподпишите приложение своим Apple
  Developer ID; для LAN Sync нужно разрешить доступ к локальной сети.

## 6. Если что-то упало

### Упало отдельное задание сборки

Откройте **Actions → Release → нужный запуск**, посмотрите лог упавшего шага.
После исправления:

1. Если релиз ещё не создан и нужно пересобрать тот же тег — проще всего
   пересоздать тег на исправленном коммите:

   ```sh
   # сначала исправьте код и запушьте main
   git tag -d v0.5.1
   git push origin :refs/tags/v0.5.1
   git tag -a v0.5.1 -m "Radio Medved Widget v0.5.1"
   git push origin v0.5.1
   ```

2. Если все сборки прошли, а упал только `publish` — можно перезапустить
   упавшие задания кнопкой **Re-run failed jobs** в GitHub Actions.

### Релиз уже создан, но его нужно переиздать с тем же тегом

```sh
gh release delete v0.5.1 --yes
git tag -d v0.5.1
git push origin :refs/tags/v0.5.1
git tag -a v0.5.1 -m "Radio Medved Widget v0.5.1"
git push origin v0.5.1
```

## 7. Release-подпись Android в CI (обязательно для обновлений)

`android/app/build.gradle.kts` читает переменные окружения
`ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD`. Для релизного workflow (`.github/workflows/release.yml`)
нужны четыре секрета GitHub Actions:

| Секрет | Значение |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | base64 от вашего `.jks` keystore без переводов строк |
| `ANDROID_KEYSTORE_PASSWORD` | пароль хранилища |
| `ANDROID_KEY_ALIAS` | алиас ключа (например, `radiomedved`) |
| `ANDROID_KEY_PASSWORD` | пароль ключа |

Почему это обязательно: без постоянного ключа GitHub runner генерирует новый
debug-ключ для каждой сборки, поэтому новый APK нельзя установить поверх
старого. Создайте keystore один раз и сохраните его в надёжном месте (файлы
`*.jks`, `*.keystore`, `key.properties` уже в `.gitignore`):

```sh
keytool -genkeypair -v -keystore radio-medved-release.jks \
  -alias radiomedved -keyalg RSA -keysize 2048 -validity 10000

base64 < radio-medved-release.jks | tr -d '\n' | \
  gh secret set ANDROID_KEYSTORE_BASE64 --repo Vudek/radio-medved-widget
gh secret set ANDROID_KEYSTORE_PASSWORD --repo Vudek/radio-medved-widget
gh secret set ANDROID_KEY_ALIAS --repo Vudek/radio-medved-widget
gh secret set ANDROID_KEY_PASSWORD --repo Vudek/radio-medved-widget
```

`android.yml` (обычный CI) использует те же секреты, если они заданы, а без них
собирает APK с debug-подписью; `release.yml` без секретов падает с понятной
ошибкой. Перед пушем тега проверьте, что все четыре секрета видны репозиторию:

```sh
gh secret list --repo Vudek/radio-medved-widget
```

Пароли и base64-строку никуда не выводите и не коммитьте; локальные файлы
`*.jks`, `*.keystore`, `key.properties` уже в `.gitignore`.

> **Важно для v0.5.1:** APK версий ≤ 0.5.0 подписывались случайным debug-ключом
> GitHub runner, который не сохранился. Поэтому для перехода на v0.5.1 нужно
> один раз вручную удалить старую версию Android-приложения и установить APK
> v0.5.1 с постоянной подписью. Начиная с v0.5.1 встроенное обновление и
> установка поверх работают без удаления, потому что все следующие APK
> подписываются тем же ключом.

## Шпаргалка для следующего релиза

```sh
# 1. Поднять версии в Cargo.toml, Cargo.lock, android/app/build.gradle.kts,
#    ios/project.yml + ios/RadioMedved/Models.swift,
#    macos/project.yml + macos/RadioMedvedMac/Models.swift
cargo check

# 2. Проверки desktop
cargo fmt -- --check
cargo test --locked
cargo clippy --all-targets --locked -- -D warnings
cargo check --locked --target x86_64-pc-windows-gnu

#    Убедиться, что секреты Android-подписи заданы:
gh secret list --repo Vudek/radio-medved-widget

# 3. Коммит и push
git add -A
git commit -m "Prepare release v0.5.1"
git push origin main

# 4. Дождаться зелёных Android APK / iOS / iPadOS IPA / macOS Widget
#    (или запустить вручную), затем поставить тег и запустить релиз:
git tag -a v0.5.1 -m "Radio Medved Widget v0.5.1"
git push origin v0.5.1

# 5. Проверить релиз
gh release view v0.5.1
```

## Требования к окружению CI

- **Linux:** Rust stable, `libgtk-3-dev`, `libayatana-appindicator3-dev`,
  `libasound2-dev`, `pkg-config` — устанавливаются в `release.yml`.
- **Windows-кросс-сборка:** target `x86_64-pc-windows-gnu` и
  `gcc-mingw-w64-x86-64` — устанавливаются в `release.yml`.
- **Android:** Temurin JDK 17, Android SDK platform 35 и build-tools 35.0.0 —
  устанавливаются в workflow автоматически.
- **iOS / iPadOS:** `macos-latest`, Xcode и XcodeGen — устанавливаются в
  workflow автоматически.
- **Android-подпись:** четыре секрета GitHub Actions
  (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
  `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) — обязательны для
  `release.yml`, опциональны для `android.yml`.
- **macOS:** `macos-latest`, Xcode и XcodeGen — устанавливаются в workflow
  автоматически; XCTest LAN Sync и помощников обновлений и сборка `.app`
  выполняются до архивации.
