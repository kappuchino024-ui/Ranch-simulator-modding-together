# Ranch Simulator — Общий репозиторий модов

Приватный монорепозиторий для совместной разработки модов к **Ranch Simulator (UE 5.7.4)** через Antigravity.

## Структура

```text
├── AGENT_RULES.md           # Правила для обоих Antigravity (обязательно к чтению!)
├── REGISTRY.md              # Реестр модов, занятых клавиш, хуков и таблиц
├── scripts/
│   ├── steam_launcher.ps1   # Авто-лаунчер для Steam (синхронизация перед запуском игры)
│   ├── sync_mods.ps1        # Умная установка/удаление модов (с бэкапом удалённых!)
│   └── backup_saves.ps1     # Резервная копия сохранений перед тестами
├── shared/                  # Общие Lua-утилиты (если нужны нескольким модам)
└── mods/
    └── <ModName>/           # Автономный мод (meta.json + ue4ss/ + paks/ + README.md)
```

## Авто-синхронизация перед запуском игры (рекомендуется!)

Один раз добавь строчку в **Steam → ПКМ по Ranch Simulator → Свойства → Общие → Параметры запуска** (укажи свой путь к папке репозитория):

```text
"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "D:\Antigravity\Mods\scripts\steam_launcher.ps1" -- %command%
```

Работает и с **кнопки «Играть» в Steam**, и со **стандартного ярлыка Steam на рабочем столе**:
* **Если твоих локальных правок нет:** за 1–2 секунды проверяет GitHub, автоматически скачивает обновления друга, устанавливает новые/обновлённые моды, удаляет убранные с GitHub (предварительно сохранив полный бэкап в `Backups\RemovedMods\`) и сразу запускает игру.
* **Если у тебя есть локальные правки или новый мод:** показывает компактное окно с выбором:
  * **«Только тест (не выгружать)»** *(по умолчанию)* — подтягивает обновы друга, ставит твой тестовый мод в игру и запускает её.
  * **«Выгрузить на GitHub и играть»** — коммитит, пушит на GitHub и запускает игру.
* **Если нет интернета:** через таймаут спокойно запускает игру с текущими модами.

### Первая настройка (особенно для второго участника)
1. После `git clone` выполни один раз в PowerShell `git lfs install --local` и `git pull` (чтобы Windows сохранила вход в GitHub).
2. В Параметрах запуска Steam укажи **свой** путь к `scripts\steam_launcher.ps1` (обязательно оставь полный путь к `powershell.exe` и флаг `-STA`).
3. Запускай игру через кнопку **«Играть» в Steam** или **стимовский ярлык на рабочем столе** (не прямой `.exe`).
4. **Где искать бэкапы и логи:**
   - Бэкапы модов, удалённых с GitHub: `..\Backups\RemovedMods\<дата>_<ИмяМода>\`
   - Лог синхронизации (включая список изменённых файлов): `.launcher.log` в корне репо.
   - Тест лаунчера без запуска игры:
     ```powershell
     powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\scripts\steam_launcher.ps1 -DryRun -- "dummy.exe"
     ```

## Ручной запуск (если нужен)

```powershell
git clone https://github.com/kappuchino024-ui/Ranch-simulator-modding-together.git
powershell -ExecutionPolicy Bypass -File .\scripts\sync_mods.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\backup_saves.ps1
```
