# Публикация релиза

Репозиторий не хранит собранные бинарники в Git: каталог `dist/` добавлен в
`.gitignore`, а файлы сборки прикладываются к GitHub Release.

## Вариант 1 — автоматически через GitHub Actions

Workflow `.github/workflows/release.yml` запускается при пуше тега `v*`,
собирает Linux, Windows и Android сборки, считает `SHA256SUMS` и создаёт Release.
Отдельный workflow `.github/workflows/android.yml` (**Android APK**) можно
запустить вручную через **Actions → Android APK → Run workflow** — он соберёт
`radio-medved-android.apk` как artifact без создания релиза.

1. Проверьте версию в `Cargo.toml` и обновите `Cargo.lock` (если менялись
   зависимости):

   ```sh
   cargo check --locked
   ```

2. Закоммитьте изменения и создайте тег:

   ```sh
   git tag -a v0.1.0 -m "Radio Medved Widget v0.1.0"
   ```

3. Отправьте ветку и тег в GitHub:

   ```sh
   git push -u origin main
   git push origin v0.1.0
   ```

4. Откройте вкладку **Actions** и дождитесь выполнения workflow **Release**.
   После завершения во вкладке **Releases** появится релиз с вложениями:

   - `radio-medved-widget-linux-x86_64`
   - `radio-medved-widget-windows-x86_64.exe`
   - `radio-medved-android.apk`
   - `SHA256SUMS`

Проверка через GitHub CLI:

```sh
gh release view v0.1.0
```

Если релиз нужно переиздать с тем же тегом:

```sh
gh release delete v0.1.0 --yes
git tag -d v0.1.0
git push origin :refs/tags/v0.1.0
git tag -a v0.1.0 -m "Radio Medved Widget v0.1.0"
git push origin v0.1.0
```

## Вариант 2 — вручную с локальной машины

```sh
./build-release.sh --offline   # или ./build-release.sh без --offline
(cd dist && sha256sum -c SHA256SUMS)
```

Android APK собирается отдельно из каталога `android/`:

```sh
cd android && ./gradlew assembleRelease
cp app/build/outputs/apk/release/app-release.apk ../dist/radio-medved-android.apk
cd ..
(cd dist && sha256sum \
  radio-medved-widget-linux-x86_64 \
  radio-medved-widget-windows-x86_64.exe \
  radio-medved-android.apk > SHA256SUMS)
```

Создайте релиз и приложите файлы (нужен установленный и авторизованный
`gh`):

```sh
gh release create v0.1.0 \
  dist/radio-medved-widget-linux-x86_64 \
  dist/radio-medved-widget-windows-x86_64.exe \
  dist/radio-medved-android.apk \
  dist/SHA256SUMS \
  --title "Radio Medved Widget v0.1.0" \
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
- Android: JDK 17, Android SDK platform 35 и build-tools 35.0.0 (в CI
  устанавливаются автоматически). Release APK подписывается ключом из
  переменных `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`,
  `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, а без них — debug-ключом.
