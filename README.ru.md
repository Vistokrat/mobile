![Vistokrat для Android](docs/cover.svg)

# Vistokrat для Android

[English](README.md) · **Русский** &nbsp; / &nbsp; `v0.1.15+32` · [Весь проект](https://github.com/Vistokrat/workspace/blob/main/README.ru.md) · [Проверки](.github/workflows/mobile.yml)

Клиент преферанса на Flutter. На телефоне можно научиться играть, сыграть с ботами, вести счёт очной партии или открыть стол по Bluetooth. Для «Играть онлайн» нужна специальная сборка с открытым сертификатом локального сервера.

[Как установить и запустить](HOWTOINSTALL.ru.md) · [Интерфейсы и совместимость](ICD.ru.md) · [Изменения](CHANGELOG.ru.md)

[Онлайн-профиль, приглашения и рейтинг](docs/online-play.ru.md) · [Сохранённые настройки стола](docs/configurations.ru.md)

**Android 7.0 (API 24) и новее** · [Тестовые APK](https://github.com/Vistokrat/mobile/releases/tag/v0.1.15%2B32) для ARM64 и x86_64. Сборки содержат локальную игру и Bluetooth. Для «Играть онлайн» соберите отдельный тестовый клиент с сертификатом своего сервера.

<p align="center">
  <img src="docs/menu.png" width="30%" alt="Выбор режима">
  &nbsp;<img src="docs/bid.png" width="30%" alt="Торги с ботами">
  &nbsp;<img src="docs/trick.png" width="30%" alt="Учебная взятка">
</p>

## С чего начать

Для проверки интерфейса без сервера и нативной библиотеки выполните из корня этого репозитория

```sh
flutter pub get --enforce-lockfile
flutter test --no-pub test/startup_test.dart test/platform_audio_test.dart test/platform_nearby_test.dart test/platform_online_test.dart
```

| Задача | Где менять и чем проверить |
| --- | --- |
| Запуск и меню | [main.dart](lib/main.dart), [application.dart](lib/application.dart), [menu.dart](lib/menu.dart), [тест запуска](test/startup_test.dart) |
| Реальная партия | [стол](lib/live_table.dart), [колода](lib/deck.dart), [жесты и состояния](test/live_table_test.dart) |
| Счёт очной партии | [ввод](lib/secretary.dart), [счёт](lib/scores.dart), [проверка ввода](test/secretary_test.dart) |
| Платформа | [адаптеры](lib/platform), [Android](android/app/src/main), [клиент движка](lib/engine.dart) |
| Сеть | [сеанс и проверка снимков](lib/online_api.dart), [экраны](lib/online.dart), [тест](test/online_ui_test.dart) |

## Границы изменений

За правила и сохранения отвечает Rust из отдельного репозитория `engine`. За комнаты отвечает `server`. Сначала добавьте функцию в её предметную область рядом с тестами. Новую зависимость от Android спрячьте в адаптере. При изменении протокола обновите ICD и проверьте обе стороны, включая отказ старой версии.

Версия клиента задана в [pubspec.yaml](pubspec.yaml), версия движка для сборки в [engine.rev](engine.rev). Тег клиента имеет вид `v0.1.15+32`. Изменение макета не требует следующей версии сервера.

## Ресурсы

Карты рисуются векторно. Лицензии шрифтов [Manrope](assets/fonts/Manrope-OFL.txt) и [Lora](assets/fonts/Lora-OFL.txt) поставляются в приложении.

Для [звуков карт и кнопок](android/app/src/main/res/raw) использованы 11 обработанных эффектов из набора [Casino Audio 1.1](https://kenney.nl/assets/casino-audio) от Kenney Vleugels, [CC0](https://creativecommons.org/publicdomain/zero/1.0/).

Для компактной сетки заявок и сводки использованы описания иллюстраций [SmartPref Pro](https://mwm.ai/apps/smartpref-pro/1486093981) и [Preferans: Classic Card Game](https://mwm.ai/apps/preferans-classic-card-game/1567727226). Схемы листа следуют трём фотографиям владельца. Идея короткой памятки по фазе опирается на [руководство Pinterest](https://guide.pinterest.com/design/card-game-instructions-printable/). Внешние изображения и графика других игр в APK не включены.

## Как обновлять документацию

При изменении документации обновляйте обе версии в одном коммите. Сохраняйте одинаковые команды и ссылки на файлы своего языка. CI проверяет наличие обязательных пар.
