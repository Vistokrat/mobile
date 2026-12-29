# Установка и проверка Vistokrat для Android

[English](HOWTOINSTALL.md) · **Русский**

## Только интерфейс

Понадобятся Git, Flutter 3.50.4 с Dart 3.14.4 и Python от 3.11. Работайте из пустой папки. Если у вас уже есть локальная копия mobile, начните с перехода в неё.

```sh
git clone https://github.com/Vistokrat/mobile.git mobile
cd mobile
flutter --version
flutter pub get --enforce-lockfile
flutter analyze --no-pub lib test
flutter test --no-pub test/startup_test.dart test/platform_audio_test.dart test/platform_nearby_test.dart test/platform_online_test.dart
python -B -m unittest discover -s test -p test_build.py
```

Эти проверки работают на компьютере без телефона, Docker и сервера. Для сборки приложения со столом нужна нативная библиотека.

## Собрать APK

Для сборки нужны JDK 21, Gradle 9.9.4, AGP 9.1.1, Kotlin 2.4.21, Android SDK 36, Build Tools 36.0.0, NDK 28.2.13676358, Rust с rustup и cargo-ndk 4.1.2. Настройте ANDROID_HOME и установите компоненты SDK через Android Studio. Проверьте `flutter doctor -v`. В PowerShell из mobile выполните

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

Только `--local-test` и `--config` выбирают тестовый вариант `local` с отладочной подписью. Не публикуйте эти файлы. Сборка с тестовым сертификатом сервера всегда локальная.

## Локальный онлайн

Используйте клиент 0.1.15 и сервер 0.2.0 с движком 0.1.1. Если тег `v0.1.1` недоступен, собирайте из локальной папки engine этой версии. Перед обновлением сервера закончите открытые партии. В меню стола откройте «О комнате» и проверьте версии движков и правил.

Для тестового сервера клонируйте server рядом с mobile и engine. После запуска Compose по инструкции server/HOWTOINSTALL.ru.md выполните из mobile команду `python -B ../server/lab_check.py --project vistokrat --apk`. Значение `--project` должно совпадать с параметром `-p` в Compose. Для прежнего примера из server/LINUX.ru.md укажите `preferans-855e-qa`. Альтернативный вариант при наличии JSON с публичным сертификатом стенда из каталога mobile

```powershell
python -B tool/build_local.py --config ../online-public.json
adb -s SERIAL reverse tcp:18655 tcp:18655
```

Установите APK заново и откройте «Играть онлайн». Сервер остаётся локальным. Удалите только этот проброс после работы командой `adb -s SERIAL reverse --remove tcp:18655`. Файл сертификата не входит в исходники.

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

## GitHub Actions

[Workflow](.github/workflows/mobile.yml) на push и pull request проверяет версию, анализатор и переносимые тесты верхнего уровня. Полный прогон с DLL и эталонными снимками выполняется отдельно на Windows. Для APK выберите Actions → Mobile → Run workflow и основную ветку. Задание получает открытый engine той же организации по тегу из engine.rev и проверяет версию пакета. Отдельный ключ доступа не нужен. Если тег недоступен или версия не совпадает, сборка останавливается. Тестовые APK, хеши и ревизии хранятся три дня. Магазины и серверы автоматически не обновляются.

Для проверки обоих выпускных APK добавьте каталог Android SDK Build Tools с программой `apksigner` в PATH. Сценарий проверяет свежесть файлов и сверяет отпечаток подписанта каждого APK. При смене движка обновляйте обе стороны Flutter Rust Bridge одновременно.
