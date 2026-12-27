# Публикация релиза

Репозиторий не хранит собранные бинарники в Git: каталог `dist/` добавлен в
`.gitignore`, а файлы сборки прикладываются к GitHub Release.

## Вариант 1 — автоматически через GitHub Actions

Workflow `.github/workflows/release.yml` запускается при пуше тега `v*`,
собирает Linux, Windows, Android и iOS сборки, считает `SHA256SUMS` и создаёт
Release. У сборок права только на чтение содержимого репозитория, а право
`contents: write` выдаётся только заданию `publish`.

Отдельные workflow `.github/workflows/android.yml` (**Android APK**, запускает
`testDebugUnitTest` и `assembleRelease`) и `.github/workflows/ios.yml`
(**iOS IPA**, собирает unsigned IPA) можно запустить вручную через
**Actions → нужный workflow → Run workflow** — они соберут
`radio-medved-android.apk` и `radio-medved-ios.ipa` как artifacts без создания
релиза.

1. Проверьте и при необходимости обновите версию во всех местах:
   `Cargo.toml` (и `Cargo.lock`, если менялись зависимости),
   `android/app/build.gradle.kts` (`versionName` и `versionCode`) и
   `ios/project.yml` (`MARKETING_VERSION` и `CURRENT_PROJECT_VERSION`).
   Убедитесь, что зависимости Rust согласованы:

   ```sh
   cargo check --locked
   ```

2. Закоммитьте изменения и создайте тег:

   ```sh
   git tag -a v0.3.0 -m "Radio Medved Widget v0.3.0"
   ```

3. Отправьте ветку и тег в GitHub:

   ```sh
   git push -u origin main
   git push origin v0.3.0
   ```

4. Откройте вкладку **Actions** и дождитесь выполнения workflow **Release**.
   После завершения во вкладке **Releases** появится релиз с вложениями:

   - `radio-medved-widget-linux-x86_64`
   - `radio-medved-widget-windows-x86_64.exe`
   - `radio-medved-android.apk`
   - `radio-medved-ios.ipa`
   - `SHA256SUMS`

Проверка через GitHub CLI:

```sh
gh release view v0.3.0
```

Если релиз нужно переиздать с тем же тегом:

```sh
gh release delete v0.3.0 --yes
git tag -d v0.3.0
git push origin :refs/tags/v0.3.0
git tag -a v0.3.0 -m "Radio Medved Widget v0.3.0"
git push origin v0.3.0
```

## Вариант 2 — вручную с локальной машины

```sh
./build-release.sh --offline   # или ./build-release.sh без --offline
(cd dist && sha256sum -c SHA256SUMS)
```

Android APK собирается отдельно из каталога `android/` (юнит-тесты можно
запустить локально через `./gradlew testDebugUnitTest`):

```sh
cd android && ./gradlew testDebugUnitTest assembleRelease
cp app/build/outputs/apk/release/app-release.apk ../dist/radio-medved-android.apk
cd ..
```

iOS IPA собирается на macOS с Xcode/XcodeGen (в CI — `macos-latest`):

```sh
cd ios && xcodegen generate
xcodebuild -project RadioMedved.xcodeproj -scheme RadioMedved \
  -configuration Release -sdk iphoneos -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" build
mkdir -p Payload && cp -R build/DerivedData/Build/Products/Release-iphoneos/RadioMedved.app Payload/
mkdir -p ../dist && zip -qr ../dist/radio-medved-ios.ipa Payload
cd ..
```

Пересчитайте контрольные суммы:

```sh
(cd dist && sha256sum \
  radio-medved-widget-linux-x86_64 \
  radio-medved-widget-windows-x86_64.exe \
  radio-medved-android.apk \
  radio-medved-ios.ipa > SHA256SUMS)
```

Создайте релиз и приложите файлы (нужен установленный и авторизованный
`gh`):

```sh
gh release create v0.3.0 \
  dist/radio-medved-widget-linux-x86_64 \
  dist/radio-medved-widget-windows-x86_64.exe \
  dist/radio-medved-android.apk \
  dist/radio-medved-ios.ipa \
  dist/SHA256SUMS \
  --title "Radio Medved Widget v0.3.0" \
  --generate-notes
```

Либо создайте Release в веб-интерфейсе GitHub и перетащите файлы из
`dist/` в область вложений.

## Требования к сборке

- Linux: Rust stable, GTK3, `libayatana-appindicator`, ALSA/Pulse dev-пакеты,
  `pkg-config`.
- Windows-кросс-сборка: Rust stable + target `x86_64-pc-windows-gnu`,
  `x86_64-w64-mingw32-gcc` и `x86_64-w64-mingw32-windres` (пакет
  `gcc-mingw-w64-x86-64` в Debian/Ubuntu).
- Android: полный JDK 17 (с `jlink`, например Temurin), Android SDK
  platform 35 и build-tools 35.0.0 (в CI устанавливаются автоматически).
  Release APK подписывается ключом из
  переменных `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`,
  `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, а без них — debug-ключом.
- iOS: macOS с Xcode и XcodeGen. В CI собирается unsigned IPA (подпись
  сертификатом Apple не требуется); для установки его нужно переподписать
  через AltStore/SideStore/Sideloadly/TrollStore или собрать в Xcode со своей
  командой разработчика. Bundle ID — `ru.radiomedved.app`.
