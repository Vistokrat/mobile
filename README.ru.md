![Vistokrat для Android](docs/cover.svg)

# Vistokrat для Android

[English](README.md) · **Русский** &nbsp; / &nbsp; `0.1.16+35` · [Весь проект](https://github.com/Vistokrat/workspace/blob/main/README.ru.md) · [Проверки](.github/workflows/mobile.yml)

На телефоне можно научиться играть в преферанс, сыграть с ботами, вести счёт очной партии или открыть стол по Bluetooth. Все четыре режима работают без интернета. Язык можно выбрать при первом запуске и в профиле.

**[Тестовые APK для Android 7.0 и новее](https://github.com/Vistokrat/mobile/releases/tag/v0.1.16%2B35)** · Выберите `arm64-v8a` или `x86_64`. [Переход с +32 выполняется вручную](HOWTOINSTALL.ru.md). Начиная с +33 игра при запуске проверяет `status.json` на GitHub Releases. Проверку можно запустить и в меню **Профиль и статистика → Проверить обновления**. Вы сами решаете, скачивать ли APK, и подтверждаете установку в Android.

В общедоступном APK игровой сервер не настроен. Для [игры онлайн](docs/online-play.ru.md), друзей, переписки и добора ботов за стол нужны локальный тестовый сервер `0.3.0` и отдельная сборка с открытым корневым сертификатом этого стенда.

[Как установить и запустить](HOWTOINSTALL.ru.md) · [Интерфейсы и совместимость](ICD.ru.md) · [Изменения](CHANGELOG.ru.md)

[Онлайн-профиль, приглашения и рейтинг](docs/online-play.ru.md) · [Сохранённые настройки стола](docs/configurations.ru.md)

<p align="center">
  <img src="docs/menu.png" width="30%" alt="Выбор режима">
  &nbsp;<img src="docs/bid.png" width="30%" alt="Торги с ботами">
  &nbsp;<img src="docs/trick.png" width="30%" alt="Учебная взятка">
</p>

## С чего начать

Для проверки интерфейса без сервера и нативной библиотеки выполните из корня этого репозитория

```sh
flutter pub get --enforce-lockfile
flutter test --no-pub test/startup_test.dart test/platform_audio_test.dart test/platform_nearby_test.dart test/platform_online_test.dart test/app_updates_test.dart
```

| Задача | Где менять и чем проверить |
| --- | --- |
| Запуск и меню | [main.dart](lib/main.dart), [application.dart](lib/application.dart), [menu.dart](lib/menu.dart), [тест запуска](test/startup_test.dart) |
| Реальная партия | [стол](lib/live_table.dart), [колода](lib/deck.dart), [жесты и состояния](test/live_table_test.dart) |
| Счёт очной партии | [ввод](lib/secretary.dart), [счёт](lib/scores.dart), [проверка ввода](test/secretary_test.dart) |
| Платформа | [адаптеры](lib/platform), [Android](android/app/src/main), [клиент движка](lib/engine.dart) |
| Сеть | [сеанс и проверка снимков](lib/online_api.dart), [экраны](lib/online.dart), [тест](test/online_ui_test.dart) |
| Обновления тестовых APK | [диалоги](lib/app_updates.dart), [установка](android/app/src/main/kotlin/com/preferans/preferans/AppUpdates.kt), [тесты](test/app_updates_test.dart) |

## Границы изменений

За правила и сохранения отвечает Rust из отдельного репозитория `engine`. За комнаты отвечает `server`. Сначала добавьте функцию в её предметную область рядом с тестами. Новую зависимость от Android спрячьте в адаптере. При изменении протокола обновите ICD и проверьте обе стороны, включая отказ старой версии.

Версия клиента задана в [pubspec.yaml](pubspec.yaml), версия движка для сборки — в [engine.rev](engine.rev). Тег клиента — `v0.1.16+35`. Изменение макета не требует следующей версии сервера.

## Ресурсы

Карты рисуются векторно. Лицензии шрифтов [Manrope](assets/fonts/Manrope-OFL.txt) и [Lora](assets/fonts/Lora-OFL.txt) поставляются в приложении.

Для [звуков карт и кнопок](android/app/src/main/res/raw) использованы 11 обработанных эффектов из набора [Casino Audio 1.1](https://kenney.nl/assets/casino-audio) от Kenney Vleugels, [CC0](https://creativecommons.org/publicdomain/zero/1.0/).

Для компактной сетки заявок и сводки использованы описания иллюстраций [SmartPref Pro](https://mwm.ai/apps/smartpref-pro/1486093981) и [Preferans: Classic Card Game](https://mwm.ai/apps/preferans-classic-card-game/1567727226). Схемы листа следуют трём фотографиям владельца. Идея короткой памятки по фазе опирается на [руководство Pinterest](https://guide.pinterest.com/design/card-game-instructions-printable/). Внешние изображения и графика других игр в APK не включены.

## Как обновлять документацию

При изменении документации обновляйте обе версии в одном коммите. Сохраняйте одинаковые команды и ссылки на файлы своего языка. CI проверяет наличие обязательных пар.

## Лицензия

Исходный код распространяется по лицензии [GNU Affero General Public License v3.0](LICENSE) (`AGPL-3.0-only`). Сторонние ресурсы сохраняют собственные лицензии: шрифты [Manrope](assets/fonts/Manrope-OFL.txt) и [Lora](assets/fonts/Lora-OFL.txt) — под `SIL OFL-1.1`, звуки Kenney Vleugels Casino Audio 1.1 — под `CC0-1.0`.
