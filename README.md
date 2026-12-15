# Keyrox Control for macOS ⌨️⚡
> **Нативная панель управления и CLI-утилита для клавиатуры Red Square Keyrox TKL под macOS (Apple Silicon & Intel)**

[![macOS](https://img.shields.io/badge/macOS-12.0%2B-blue?logo=apple)](https://apple.com)
[![Latest Release](https://img.shields.io/badge/Release-v1.0.7-brightgreen?logo=github)](https://github.com/sl1mus/keyrox-mac/releases/tag/v1.0.7)
[![Architecture](https://img.shields.io/badge/Architecture-Universal%20(ARM64%20%2B%20x86__64)-purple)]()
[![App Size](https://img.shields.io/badge/Size-1.8%20MB%20(DMG)-success)]()
[![Electron Free](https://img.shields.io/badge/Electron-Free%20(Pure%20Cocoa%20%2B%20IOKit)-orange)]()
[![License](https://img.shields.io/badge/License-MIT-green)](LICENSE)

## English quick start

Keyrox Control is an independent, MIT-licensed macOS GUI and CLI for the Red Square Keyrox TKL USB keyboard. It implements a reverse-engineered HID protocol for lighting, key remapping, profile management and device recovery. The optional Watchdog monitors the device and can attempt USB recovery; it cannot re-enumerate a keyboard that is entirely absent from the USB bus.

- [Download releases](https://github.com/sl1mus/keyrox-mac/releases) or build from source on macOS with Xcode Command Line Tools: `make` and `make -C gui`.
- Run `make test` on macOS before submitting code changes.
- See [compatibility and known limitations](docs/COMPATIBILITY.md), [contribution guide](CONTRIBUTING.md), [security policy](SECURITY.md) and [changelog](CHANGELOG.md).
- Start with read-only `./keyrox-ctl status` on a supported keyboard. Have an alternate input device available before testing USB reset, key remapping or new firmware variants.

The Watchdog is optional and may prevent automatic system sleep while the keyboard responds to health checks, while allowing the display to sleep. This is relevant to laptop battery usage. It is not a firmware repair tool.

![Keyrox Control Panel UI](docs/screenshot.png)

---

## 🌟 О проекте / About The Project

Механическая клавиатура **Red Square Keyrox TKL** (контроллер EVision / Juchen GK8911M, USB VID `0x1A2C`, PID `0x2511`) — один из самых популярных и доступных вариантов на рынке СНГ благодаря качественным переключателям Gateron, заводской шумоизоляции и надежной конструкции.

Однако официальное программное обеспечение существует **исключительно для Windows**. Пользователи macOS оставались без возможности тонкой настройки RGB-подсветки, переназначения клавиш, создания макросов, управления профилями и страдали от зависания контроллера при переходе Mac в режим сна.

**Keyrox Control for macOS (`keyrox-mac`)** — независимая open-source реализация протокола управления, созданная методом реверс-инжиниринга USB HID. Проект предоставляет CLI-утилиту и графическое приложение на AppKit/WebKit. Полный функциональный паритет с Windows-утилитой и всеми версиями прошивок не подтверждён.

> 📖 **Черновик статьи на Хабре:** [Как я подружил Red Square Keyrox TKL с macOS: реверс-инжиниринг протокола USB HID и нативное приложение без Electron](https://habr.com/ru/sandbox/315182/)

---

## 🚀 Основные возможности

- 🔄 **Автоматическое считывание настроек (Hardware Sync):** При запуске приложение мгновенно определяет текущее состояние клавиатуры из контроллера (активный профиль, режим, яркость, скорость) — никаких дефолтных заглушек.
- 💡 **Панель подсветки (Panel LED):** Выбор поддерживаемых эффектов (Статичный, Дыхание, Волна, Спектр, Дождь, Звезды и др.); доступность зависит от аппаратной реализации, выбор направления волны, скорости (0..4) и яркости (0..4).
- 🎨 **Поклавишная настройка (Custom Matrix):** Интерактивная 87-клавишная визуализация с поддержкой группового выделения (Все, WASD + Стрелки, F-ряд, Цифры), палитры RGB и покадровой заливки.
- 🔀 **Переназначение клавиш (Key Remap):** Назначение любых одиночных кнопок, мультимедиа-функций (Play/Pause, громкость, треки, браузер, калькулятор), шорткатов macOS, пользовательских макросов или полное отключение клавиши.
- 💾 **Управление профилями (P1 — P4):** Локальные снимки настроек на диске (`~/Library/Application Support/Keyrox/profiles.json`). Выбор P1–P4 не изменяет клавиатуру. Поддерживаемые параметры подсветки применяются отдельной кнопкой; переназначения и Custom Matrix сохраняются как данные снимка, но автоматически не восстанавливаются. Команда сохранения Flash отдельная; физическая персистентность не подтверждается.
- ⚡ **Аппаратный перезапуск USB (Hardware Bus Reset):** Команда `keyrox-ctl revive` (и кнопка в GUI) отправляет низкоуровневый импульс сброса шины USB (SE0 bus reset) через `IOUSBHostDevice` в ядро macOS для перезагрузки зависшего микроконтроллера без физического переподключения (при активном USB-линке).
- 🪟 **Нативный macOS UX:** Компактный размер (~2.8 МБ), без Electron/Node.js, поддержка свободного перетаскивания окна за шапку и плавная анимация.
- 🛡️ **Фоновая защита и яркость при сне экрана (keyrox-watchdog):** служба проверяет ответ клавиатуры каждые 5 секунд. После трёх последовательных ошибок выполняет USB-восстановление с повторными попытками через 30 секунд. Запросы к драйверу имеют ограничение времени, приложение, CLI и служба координируют доступ к HID. При засыпании экрана яркость снижается до минимального ненулевого уровня, при пробуждении восстанавливается прежняя. Для Custom Matrix сохраняются цвета и поклавишная яркость последнего кадра, отправленного этой версией приложения. Служба удерживает ограничение автоматического сна системы при подтверждённой работоспособности клавиатуры, экран может засыпать. При ошибке проверки или отсутствии устройства ограничение снимается.

---

## 📦 Быстрый старт и установка

### 📥 1-Click Install (Готовый DMG)
Скачайте готовый DMG-образ последней версии:
- 🍏 **[Keyrox-macOS.dmg (v1.0.7 Universal)](https://github.com/sl1mus/keyrox-mac/releases/download/v1.0.7/Keyrox-macOS.dmg)** (1.8 MB, Apple Silicon M1/M2/M3/M4 + Intel x86_64)

### 1. Требования
- macOS 12 Monterey, macOS 13 Ventura, macOS 14 Sonoma, macOS 15 Sequoia (или новее).
- Архитектура: Apple Silicon (M1/M2/M3/M4) или Intel x86_64.
- Клавиатура: Red Square Keyrox TKL (VID: `1a2c`, PID: `2511` / `1511`). Аппаратная проверка подробно описана в [матрице совместимости](docs/COMPATIBILITY.md).

### 2. Сборка из исходников и установка графического приложения
```bash
git clone https://github.com/sl1mus/keyrox-mac.git
cd keyrox-mac

# Сборка и установка в /Applications/Keyrox.app
make -C gui install

# Запуск приложения
open /Applications/Keyrox.app
```

### Фоновая защита и приглушение подсветки

Откройте **Settings** и включите фоновую автозащиту. Служба запускается при входе в macOS и работает после закрытия окна Keyrox. После обновления приложения отключите и повторно включите фоновую автозащиту, чтобы обновить её отдельную установленную копию.

Обычные эффекты приглушаются до уровня **1 из 4** с восстановлением предыдущей яркости при пробуждении. Уже выключенная подсветка остаётся выключенной. Для приглушения Custom Matrix сначала примените поклавишные цвета в текущей версии приложения.

В версии 1.0.7 приглушение использует события фактического сна и пробуждения экрана с задержкой в одну секунду. Общие переходы питания дисплея больше не запускают смену яркости. Проверка присутствия клавиатуры на USB перенесена в процесс с таймаутом. Если обычный USB-сброс не восстанавливает устройство, применяется запасная повторная регистрация через совместимый USB API.

На Intel iMac с macOS Sonoma через OCLP проверен цикл яркости **4 → 1 → 4**. Пользователь подтвердил сохранение бирюзового свечения после пробуждения. Причина полного исчезновения устройства с USB остаётся предметом диагностики. Если устройство отсутствует на шине, программной повторной регистрации нечего адресовать. Значение яркости эффекта также не отражает аппаратный переключатель подсветки Fn + Esc.

### 3. Сборка CLI-утилиты
```bash
make
./keyrox-ctl status
```

---

## 💻 Использование CLI-утилиты (`keyrox-ctl`)

Консольная утилита позволяет мгновенно менять параметры и автоматизировать подсветку клавиатуры в терминале, скриптах или через шорткаты macOS Shortcuts / Raycast:

```bash
# Проверить статус клавиатуры и прошивку
keyrox-ctl status

# Установить режим подсветки (wave, breath, const, ripple, rain, stars, etc.)
keyrox-ctl mode wave left
keyrox-ctl mode const

# Установить уровень яркости (0..4)
keyrox-ctl brightness 4

# Установить скорость анимации (0..4)
keyrox-ctl speed 2

# Установить цвет всей матрицы (HEX или RGB)
keyrox-ctl color "#FF0055"
keyrox-ctl color 255,128,0

# Выбрать световой эффект (не аппаратный профиль)
keyrox-ctl mode wave

# Сохранить текущие параметры в Flash-память
keyrox-ctl save

# Сбросить настройки клавиатуры
keyrox-ctl reset led
keyrox-ctl reset remap
keyrox-ctl reset all

# Аппаратный сброс шины USB при зависании (Hardware Bus Reset)
keyrox-ctl revive
```

---

## ⌨️ Аппаратные комбинации клавиш (Встроенное управление Fn)

В прошивке контроллера Red Square Keyrox TKL (GK8911M / JUCHEN) аппаратно зашиты следующие сочетания клавиш (работают независимо от ОС и драйверов):

| Комбинация | Действие | Описание |
|---|---|---|
| **`Fn + ESC`** | **Мастер-питание LED** | Полное включение / выключение подсветки (аппаратный тумблер) |
| **`Fn + PRTSC`** *(Print Screen)* | **Динамические режимы** | Циклическое переключение эффектов (волна, дыхание, спектр и др.) |
| **`Fn + HOME`** | **Статичные цвета** | Переключение базовых цветов постоянного свечения (Const mode) |
| **`Fn + PAUSE`** | **Пользовательские зоны** | Переключение встроенных игровых профилей (WASD, стрелки и др.) |
| **`Fn + ↑` / `Fn + ↓`** | **Яркость подсветки** | Увеличение / уменьшение скважности аппаратного ШИМ (0..100%) |
| **`Fn + ←` / `Fn + →`** | **Скорость эффектов** | Изменение скорости динамических анимаций |
| **`Fn + DEL`** *(удержание 3–5 сек)* | **Factory Reset** | Аппаратный сброс параметров контроллера до заводских настроек |

---

## 🔬 Технические подробности протокола (Reverse Engineering)

В ходе реверс-инжиниринга оригинального исполняемого файла `KeyroxTKLSkeleton.exe` и анализа USB HID дескрипторов было установлено:
- **Устройство:** USB Composite Device, Vendor ID `0x1A2C`, Product ID `0x2511` (V2) / `0x1511` (V1).
- **Интерфейс:** Custom Vendor-Defined HID Collection (`Usage Page: 0xFF00`, `Usage: 0x0002`).
- **Транспорт:** HID Feature Reports через `IOHIDDeviceSetReport` / `IOHIDDeviceGetReport`.
- **Размер пакета:** Ровно 520 байт (Report ID отсутствует в дескрипторе HID).
- **Структура пакета на шине (Wire Layout):**
  ```c
  typedef struct __attribute__((packed)) {
      uint32_t offset;                   /* Смещение в памяти EEPROM/Flash (Little-Endian, 4 байта) */
      uint16_t len;                      /* Длина полезной нагрузки (Little-Endian, 2 байта) */
      uint8_t  cmd;                      /* Код команды (0x01: Info, 0x04: Effect, 0x05: Effect parameters, 0x09: Save) */
      uint8_t  subcmd;                   /* Подкоманда (1 байт) */
      uint8_t  data[KEYROX_PAYLOAD_MAX]; /* Полезная нагрузка (до 512 байт) */
  } keyrox_packet_t;
  ```
- **Особенности контроллера JUCHEN:** Попытка чтения неподдерживаемых опкодов или непредусмотренных таблиц вводит USB-стек контроллера в состояние `PIPE_STALL` (`0xe00002d6`), блокируя опрос матрицы клавиш. Все мутирующие команды (`SetMode`, `SetBrightness`, `SetSpeed`) передаются исключительно прямыми одиночными пакетами записи.

---

## 🗺️ Структура проекта

```
keyrox-ctl/
├── .github/workflows/    # CI/CD: автоматическая сборка и тесты на macOS
├── Makefile              # Сборка CLI-утилиты, демона и запуск тестов (make test)
├── keyrox_hid.c / .h     # Ядро взаимодействия с macOS IOKit HID Manager
├── keyrox_proto.c / .h   # Реализация бинарного протокола GK8911M
├── keyrox_keys.h         # Таблица скан-кодов и раскладки 87 клавиш TKL
├── keyrox_reset.m / .h   # Низкоуровневый аппаратный сброс шины USB (IOUSBHost)
├── main.c                # Точка входа консольной утилиты keyrox-ctl
├── daemon/               # Фоновый системный Watchdog (LaunchAgent 24/7)
│   ├── keyrox-watchdog.m # Демон защиты от зависаний при выходе из сна
│   └── io.github.sl1mus.keyrox-watchdog.plist
├── tests/                # Модульные тесты протокола HID (make test)
│   └── test_proto.c
├── gui/
│   ├── Makefile          # Сборка Keyrox.app (Mach-O + WebKit bundle)
│   ├── Info.plist        # Метаданные бандла приложения
│   ├── src/
│   │   ├── AppDelegate.m # Мост AppKit, IOKit poller, drag view, snapshot
│   │   └── main.m        # NSApplication runtime
│   └── ui/
│       ├── index.html    # Разметка интерфейса (Panel LED, Remap, Matrix, Settings)
│       ├── style.css     # Темная геймерская CSS-тема
│       ├── app.js        # Двусторонний реактивный движок UI и синхронизации
│       └── keys.js       # Данные геометрии клавиатуры TKL
```

---

## 👥 Авторы и контрибьюторы (Contributors)

* **[@sl1mus](https://github.com/sl1mus)** — Автор проекта, реверс-инжиниринг протокола GK8911M, архитектура нативного macOS интерфейса и драйвера.
* **[Antigravity Agent](https://github.com/apps/antigravity-sl1mus) ([@antigravity-sl1mus[bot]](https://github.com/apps/antigravity-sl1mus))** — AI-ассистент разработки: модульный тестовый сьют протокола (`tests/test_proto.c`), устранение багов RunLoop/GCD в Watchdog Daemon, автоматизация CI (GitHub Actions) и ревью кода.

---

## 🤝 Вклад в проект (Contributing)
Пулл-реквесты, issue и предложения приветствуются! Если у вас другая модель Red Square (Keyrox Classic, Keyrox 60%, Redeemer) или другая версия прошивки — присылайте дампы и фидбек! Подробнее в [CONTRIBUTING.md](CONTRIBUTING.md).

---

## Security and release history / Безопасность и история версий

See [SECURITY.md](SECURITY.md) for private vulnerability reporting and [CHANGELOG.md](CHANGELOG.md) for release history. / Для сообщений об уязвимостях и истории изменений см. соответствующие документы.

## 📄 Лицензия
Исходный код проекта распространяется под лицензией **MIT**. Подробности в файле [LICENSE](LICENSE). Происхождение и условия распространения ресурсов проверяются отдельно: [реестр ресурсов](docs/ASSET_PROVENANCE.md).

*Дисклеймер: Данный проект является независимой разработкой с открытым исходным кодом и не аффилирован с торговой маркой Red Square или компанией Dark Project.*
