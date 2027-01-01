# Установка и проверка Vistokrat для Android

[English](HOWTOINSTALL.md) · **Русский**

## Первая установка или переход с +32

**Установите +35 поверх +32 вручную.** В версии +32 ещё нет встроенного обновления (с +33 обновление до +35 доступно из игры). Общедоступный тестовый APK поддерживает игру без интернета и по Bluetooth на 64-разрядных устройствах с Android 7.0 (API 24) и новее. Игровой сервер в нём не настроен.

1. Откройте [выпуск v0.1.16+35](https://github.com/Vistokrat/mobile/releases/tag/v0.1.16%2B35). Для большинства телефонов подходит `Vistokrat-0.1.16-local-35-arm64-v8a.apk`, для эмулятора x86_64 — `Vistokrat-0.1.16-local-35-x86_64.apk`. Узнать архитектуру можно командой `adb -s SERIAL shell getprop ro.product.cpu.abilist`.
2. Сверьте SHA-256 файла по `SHA256SUMS` и сертификат подписи по описанию выпуска. При обновлении архитектура и подпись должны совпадать с установленной версией.
3. Откройте APK на устройстве и подтвердите установку в Android или выполните `adb -s SERIAL install -r APK`, указав серийный номер и путь к файлу. Если Android отклонит обновление, сохраните установленную игру и её данные. Для проверки +32 используйте клиент `v0.1.15+32` и движок `v0.1.1+2` на отдельном устройстве.

## Обновление тестовой сборки из игры начиная с +33

При запуске игра в фоновом режиме проверяет [status.json](https://github.com/Vistokrat/mobile/releases/latest/download/status.json) на GitHub. Проверку можно запустить и в меню **Профиль и статистика → Проверить обновления**. Если проверка не удалась, локальная игра и Bluetooth остаются доступны.

- **Позже** откладывает загрузку. **Обновить** запрашивает подходящий APK. Если Android 8 или новее попросит разрешение на установку из этого источника, дайте его Vistokrat, вернитесь в игру и снова нажмите **Обновить**. После установки разрешение можно отозвать.
- Кнопка **Отменить** останавливает загрузку. Если APK прошёл проверку, Android попросит подтвердить установку. При ошибке проверки установщик не откроется.
- GitHub получает обычные данные HTTPS-запроса, включая ваш IP-адрес. В ссылке на APK видны версия и архитектура. Приложение не передаёт GitHub данные профиля, переписку, данные входа и сохранённые партии.
- После обновления или при следующем запуске игра удаляет из своего кэша временные APK. Файлы, которые вы скачали вручную, включая APK в папке «Загрузки», остаются на месте.

## Только интерфейс

Понадобятся Git, Flutter 3.50.4 с комплектным Dart SDK и Python от 3.11. Работайте из пустой папки. Если у вас уже есть эта версия mobile, начните с перехода в неё.

```sh
git clone --branch v0.1.16+35 https://github.com/Vistokrat/mobile.git mobile
cd mobile
flutter --version
flutter pub get --enforce-lockfile
flutter analyze --no-pub lib test
flutter test --no-pub test/startup_test.dart test/platform_audio_test.dart test/platform_nearby_test.dart test/platform_online_test.dart test/app_updates_test.dart
python -B -m unittest discover -s test -p test_build.py
```

Эти проверки работают на компьютере без телефона, Docker и сервера. Для сборки приложения со столом нужна нативная библиотека.

## Собрать APK

Для сборки нужны JDK 21, Gradle 9.9.4, AGP 9.5.3, Kotlin 2.5.0, Android SDK 36, Build Tools 36.0.0, NDK 28.2.13676358, Rust с rustup и cargo-ndk 4.1.2. Настройте ANDROID_HOME и установите компоненты SDK через Android Studio. Проверьте `flutter doctor -v`. В PowerShell из mobile выполните

```powershell
$tag = (Get-Content engine.rev -Raw).Trim()
git clone --branch $tag --depth 1 https://github.com/Vistokrat/engine.git ../engine
rustup target add aarch64-linux-android x86_64-linux-android
cargo install cargo-ndk --version 4.1.2 --locked
python -B tool/build_local.py --check-only
python -B tool/build_local.py --local-test
```

Скрипт собирает отдельный APK для каждой архитектуры. При прямом запуске релизной сборки через Gradle передайте оба параметра `-Ptarget-platform=android-arm64,android-x64` и `-Psplit-per-abi=true`. Gradle сверяет обе нативные библиотеки с закреплённой версией движка.

На Linux вместо первой команды используйте `tag=$(cat engine.rev)`. При наличии рабочей копии движка сохраните локальные изменения и выберите нужный тег в отдельной чистой папке. Скрипт проверяет имя и версию пакета. Для воспроизведения точной сборки сверьте ещё и коммит тега. Номер Android берётся из pubspec.yaml. Для первой сборки может понадобиться загрузка зависимостей. После установки обычный APK работает без интернета.

Для телефона с ARM64 установите `build/local-apks/app-local-arm64-v8a-release.apk`. Для x86_64 замените в команде имя APK. Перед установкой проверьте серийный номер тестового устройства.

```powershell
adb devices
adb -s SERIAL install -r build/local-apks/app-local-arm64-v8a-release.apk
adb -s SERIAL shell am start -n com.preferans.preferans/.MainActivity
```

Подпись отладочная. Для обновления с сохранением данных нужны одинаковая подпись и подходящий versionCode. APK с другой машины или временного раннера может не установиться поверх вашей игры. Не удаляйте установленное приложение с партиями. Для проверки отката соберите предыдущий тег и его версию движка на отдельном эмуляторе. Миграция данных назад не гарантирована.

## Выпуск с доверенной подписью

По умолчанию `python -B tool/build_local.py` собирает выпуск. До запуска задайте в защищённом окружении сборки `VISTOKRAT_RELEASE_STORE_FILE` (абсолютный путь вне каталога mobile), `VISTOKRAT_RELEASE_STORE_PASSWORD`, `VISTOKRAT_RELEASE_KEY_ALIAS`, `VISTOKRAT_RELEASE_KEY_PASSWORD` и `VISTOKRAT_RELEASE_CERT_SHA256` (отпечаток доверенного сертификата из независимого источника, 64 шестнадцатеричные цифры, можно через двоеточия). Не сохраняйте их в репозитории или командной строке. Gradle проверяет сертификат и отклоняет отладочную подпись. Без этих настроек выпуск останавливается. `--check-only` проверяет метаданные без обращения к ключам.

Вариант `local` использует отладочную подпись. Скачать и установить обновление из игры можно только в общедоступном тестовом APK `-local` для одной архитектуры. Для магазина требуется отдельная подпись выпуска.

## Подготовка файлов тестового выпуска на GitHub

Поместите в отдельную папку ровно два общедоступных APK под именами из шага 1. Получите из независимого источника утверждённый отпечаток SHA-256 тестового сертификата подписи. Подставьте путь к папке вместо `DIRECTORY`, а отпечаток вместо `SIGNER_SHA256`. Добавьте Android SDK Build Tools в PATH или укажите пути к программам через `--aapt2` и `--apksigner`.

```sh
python -B tool/release_status.py DIRECTORY --latest 0.1.16 --build 35 --minimum 33 --signer-sha256 SIGNER_SHA256
```

Скрипт проверяет оба APK и записывает рядом с ними `status.json`. Отдельно подготовьте `SHA256SUMS` с окончательными именами файлов. Приложите все четыре файла к одному выпуску и проверьте, что ссылка GitHub `latest` возвращает этот манифест. Параметр `--maintenance` временно закрывает вход в онлайн-игру. Для локальной игры обновление можно отложить независимо от минимальной версии.

## Локальный онлайн

Используйте клиент `0.1.16+35`, сервер `0.3.0` и движок `0.1.1+2`. Перед обновлением сервера закончите открытые партии. В меню стола откройте **О комнате** и проверьте версии обоих движков и редакцию правил.

Разместите server рядом с mobile и engine. Запустите Compose по инструкции `server/HOWTOINSTALL.ru.md`. Из mobile выполните `python -B ../server/lab_check.py --project vistokrat --apk`. Значение `--project` должно совпадать с параметром `-p` в Compose. Если у вас уже есть JSON с открытым корневым сертификатом стенда, вместо этого используйте следующую команду сборки.

```powershell
python -B tool/build_local.py --local-test --config ../online-public.json
```

При любом способе сборки установите подходящий APK из `build/local-apks/` на каждое тестовое устройство, выполните для каждого `adb -s SERIAL reverse tcp:18655 tcp:18655` и откройте [Играть онлайн](docs/online-play.ru.md). После работы удалите это правило командой `adb -s SERIAL reverse --remove tcp:18655`.

Не распространяйте сборку за пределами стенда. Она проверяет статус на GitHub, но не скачивает и не устанавливает общедоступные APK из игры. Для обновления стенда пересоберите APK с его корневым сертификатом и установите вручную.

## Отладка

Для полного набора тестов с DLL на Windows выполните из mobile

```powershell
python -B tool/build_local.py --check-only
cargo build --manifest-path ../engine/Cargo.toml --lib --locked --target-dir ../engine/target
flutter test --no-pub --concurrency=1
```

Для отладочного запуска с x86_64 выполните

```powershell
$jniLibs = Join-Path $PWD 'android/app/src/main/jniLibs'
Push-Location ../engine
cargo ndk --platform 24 -t x86_64 -o $jniLibs build --lib --locked
Pop-Location
flutter run --no-pub -d SERIAL --dart-define=PREFERANS_DIAGNOSTICS=true
```

На ARM64 укажите `-t arm64-v8a`. В диагностической сборке откройте «Диагностика» в меню. Для системных сообщений используйте `adb -s SERIAL logcat --pid=PID` с PID из `adb -s SERIAL shell pidof com.preferans.preferans`. Не публикуйте базы, сеансы, приватные руки и журналы целиком.

На Linux запустите из `mobile` проверку с настоящей библиотекой Rust. При отсутствии библиотеки прогон с этим параметром должен завершиться ошибкой.

```bash
cargo build --manifest-path ../engine/Cargo.toml --target-dir ../engine/target --lib --locked
flutter test --no-pub --concurrency=1 --dart-define=VISTOKRAT_TEST_NATIVE=true \
  --file-reporter json:build/host-tests.json test/*_test.dart
jq -sre -f tool/ci_native.jq build/host-tests.json
flutter test --no-pub --dart-define=PREF_ONLINE_ROOT=widget-test-only test/online_ui_test.dart
```

Установите `jq` для проверки отчёта. Команда сверяет успешное выполнение сценариев из [ci_native.jq](tool/ci_native.jq). Пропущенный тест не засчитывается. Последняя команда отдельно проверяет сетевой интерфейс с тестовым клиентом. Строка `widget-test-only` не даёт доступа к серверу.

## GitHub Actions

[Сценарий Mobile](.github/workflows/mobile.yml) запускается на Ubuntu при push, pull request и вручную. Он получает движок по тегу из `engine.rev` и сервер `v0.3.0`, сверяет версии и метаданные моста, запускает тесты Flutter и нативной библиотеки и разыгрывает сдачу на локальном сервере Docker. С неверным корневым сертификатом клиент должен получить отказ до входа за стол.

Для pull request и ручного запуска из основной ветки дополнительно проверяются Android Lint, отказ сборки без подписи выпуска, разрешения APK и нативные библиотеки. Чтобы сохранить тестовые APK, выберите **Actions → Mobile → Run workflow** и основную ветку. Артефакт `vistokrat-android-test` с обоими APK, `SHA256SUMS` и идентификаторами коммитов mobile и engine хранится три дня. Выпуск с [файлом status.json и APK под нужными именами](ICD.ru.md) публикуется отдельно. Магазины и серверы автоматически не обновляются.

Для проверки обоих выпускных APK добавьте каталог Android SDK Build Tools с программой `apksigner` в PATH. Сценарий проверяет свежесть файлов и сверяет отпечаток подписанта каждого APK. При смене движка обновляйте обе стороны Flutter Rust Bridge одновременно.
