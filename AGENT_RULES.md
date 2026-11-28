# AGENT_RULES — Правила для Antigravity (обязательно к прочтению)

Этот репозиторий используют **два разработчика**, оба работают через Antigravity.
Перед созданием или изменением любого мода **обязательно прочитай `REGISTRY.md`**!

## 1. Структура каждого мода (`mods/<ModName>/`)
Каждый мод должен быть полностью автономным внутри `mods/<ModName>/`:
- `meta.json` — название, автор, версия, зависимости, описание, клавиши, хуки.
- `README.md` — краткое описание для игроков/разработчиков.
- `ue4ss/` — содержимое, которое копируется в `<Game>\Ranch_Simulator\Binaries\Win64\ue4ss\Mods\<ModName>\` (например, `Scripts/main.lua`, `Scripts/config.lua`).
- `paks/` — (опционально) скомпилированные IoStore файлы `<ModName>_P.pak`, `<ModName>_P.ucas`, `<ModName>_P.utoc`, которые копируются в `<Game>\Ranch_Simulator\Content\Paks\~mods\`.
- `assets/` — (опционально) исходники 3D-моделей (`.blend`, `.fbx`), текстур, звуков (`.wav`), покрыты Git LFS.

## 2. Предотвращение конфликтов между модами
1. **Всегда проверяй `REGISTRY.md`** перед выбором:
   - имени мода (`<ModName>`),
   - горячих клавиш (keybinds),
   - Blueprint-хуков (`RegisterHook`) и изменяемых `DT_*` таблиц,
   - точки монтирования IoStore (всегда используй уникальную `/Game/Mods/<ModName>/`).
2. **Не перезаписывай ванильные DataTable (`DT_HardwareStore`, `DT_ShopWithAnimals` и т.д.) через `.pak`**, если это можно сделать через **UE4SS Lua в рантайме**! Перезапись одного и того же `.uasset` двумя паками сломает один из модов.
3. **После добавления или изменения мода обязательно обнови `REGISTRY.md`** перед коммитом.

## 3. Git и безопасность
- **КРИТИЧЕСКОЕ ПРАВИЛО:** Всегда создавай и редактируй моды **ТОЛЬКО внутри папки репозитория `mods/<ModName>/`**, а в папку игры выкатывай через `scripts/sync_mods.ps1`! Никогда не правь файлы напрямую только в `Steam\...\ue4ss\Mods\`, иначе авто-лаунчер не увидит изменения и перезапишет их при запуске игры.
- **Не пушить непроверенные моды:** Пока мод создаётся, правится или тестируется — **НЕ делай `git push` на GitHub** (и не коммить в `main` для автовыгрузки). Выкатывай правки только локально через `scripts/sync_mods.ps1` и выгружай на GitHub **только после того, как пользователь сам протестирует мод в игре и подтвердит, что он готов**.
- Работай в своей папке `mods/<ModName>/`. Чужие моды редактируй только по явному запросу или через отдельную ветку.
- Не коммить дампы игры (`CXXHeaderDump`, `UHTHeaderDump`, `*.usmap`, `*.dmp`, `UE4SS.log`) и кэши UE (`Intermediate/`, `Saved/`, `Binaries/`).
- Тяжёлые бинарники (`.pak`, `.ucas`, `.utoc`, `.fbx`, `.blend`, `.wav`) автоматически отслеживаются через **Git LFS** (`.gitattributes`).
- Перед `git push` всегда делай `git pull --rebase`, чтобы не перетереть коммиты друг друга.

## 4. Авто-синхронизатор модов (Steam-лаунчер `steam_launcher.ps1` + `sync_mods.ps1`)

В репозитории настроена система автоматической синхронизации модов перед каждым запуском игры через Steam.

### Подключение на ПК (для обоих участников)
1. Один раз в корне клонированного репозитория выполнить интерактивно `git lfs install --local` и `git pull` (чтобы Git Credential Manager сохранил токен GitHub в Windows — внутри `steam_launcher.ps1` используется `GIT_TERMINAL_PROMPT=0` и авто-всплывающих окон авторизации не будет).
2. В **Steam → ПКМ по Ranch Simulator → Свойства → Общие → Параметры запуска** вставить (подставив **свой** локальный путь к репо):
   ```text
   "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "<ПУТЬ_К_РЕПО>\scripts\steam_launcher.ps1" -- %command%
   ```
   - **Важные нюансы:**
     - Нужен именно **полный путь** `"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"` (просто `powershell.exe` в Steam на Windows вызывает ошибку *«Не найден исполняемый файл игры»*).
     - Обязателен флаг `-STA` (для WPF-окна лаунчера).
     - Работает и при нажатии **«Играть» в Steam**, и через **стандартный ярлык Steam на рабочем столе** (`steam://rungameid/...`), но **не** при прямом запуске `Ranch_Simulator.exe`.

### Как работает синхронизатор (`steam_launcher.ps1`)
- **Обычный запуск (локальных правок нет):** за ~1–2 с делает `git fetch` → `git pull --ff-only` → `git lfs pull` → `sync_mods.ps1` → закрывает окно и запускает `%command%` (ждёт завершения игры для работы оверлея Steam, инвайтов и Steam Cloud).
- **Если есть локальные правки или незапушенные коммиты:** по умолчанию **ничего не пушит**, а показывает 3 кнопки:
  - **«Только тест (не выгружать)»** *(по умолчанию)* — безопасно делает `git stash -u` → `git pull --rebase` → `git stash pop`, ставит тестовые моды в игру и запускает её.
  - **«Выгрузить на GitHub и играть»** — делает авто-коммит, `pull --rebase`, `push` (при конфликте отменяет rebase и **не** пушит) и запускает игру.
  - **«Отмена»** — выходит без запуска игры.
- **Оффлайн / таймаут (10 с):** не блокирует запуск — применяет локальный `sync_mods.ps1` и запускает игру.

### Манифест, автоудаление с бэкапом и Seed-Only файлы (`sync_mods.ps1`)
- Скрипт сам находит `Ranch Simulator` через реестр Steam и `libraryfolders.vdf` (работает при любом расположении Steam-библиотеки).
- Локальный `.sync_manifest.json` (в `.gitignore`) отслеживает **только** моды из этого репозитория. Встроенные модули UE4SS (`Keybinds`, `BPML_GenericFunctions` и т.д.) и сторонние `.pak` вне репо не затрагиваются.
- **Автоудаление с бэкапом:** если мод (или устаревший файл внутри мода) удалён с GitHub, `sync_mods.ps1` **сначала сохраняет полную копию** (`ue4ss/`, `paks/`, `mods.txt.bak`) в `<ParentOfRepo>\Backups\RemovedMods\<дата>_<ModName>\`, и только потом удаляет его из папки игры и `mods.txt`.
- **Runtime-кэши и сохранения модов (Seed-Only):** файлы по маскам `*_cache.txt`, `*.cache`, `*_state.json`, `*_save.json` копируются **только при первой установке** (если их ещё нет в игре) и никогда не перезаписываются поверх живых файлов (это защищает, например, `UkrainianRadio\Scripts\stations_cache.txt` от ложных обновлений). **Для новых модов:** называй динамические кэш/сейв-файлы внутри `Scripts/` с этими суффиксами!

### Логи, тестирование и правила правки `.ps1`
- Логи лаунчера пишутся в `.launcher.log` (в `.gitignore`, авто-сброс при >256 КБ) с детализацией `Synced files: ADD/UPD/DEL ...`.
- Безопасный тест лаунчера без запуска игры:
  ```powershell
  powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\scripts\steam_launcher.ps1 -DryRun -- "dummy.exe"
  ```
- **Критические правила при правке `.ps1`:**
  1. Всегда сохранять `scripts/sync_mods.ps1` и `scripts/steam_launcher.ps1` в кодировке **UTF-8 с BOM (`EF BB BF`)**, иначе Windows PowerShell 5.1 искажает кириллицу в WPF-окне.
  2. В `steam_launcher.ps1` **нельзя** добавлять блок `param(...)` — скрипт обязан разбирать сырой массив `$args`, иначе PowerShell падает на переданном Steam разделителе `-- %command%`.

## 5. Подсказка по упаковке UE 5.7.4 IoStore (`.pak/.ucas/.utoc`)
- Утилита `retoc` (v0.1.5) на ассетах **UE 5.7.4** в режиме `to-zen` падает с ошибкой `failed to fill whole buffer`.
- Для сборки рабочих IoStore-паков под Ranch Simulator используй нативный **`UnrealPak.exe` из UE 5.7.4** с флагами `-CreateGlobalContainer=... -PackageStoreManifest=... -CookedDirectory=... -Commands=... -ScriptObjects=... -compressionformats=Oodle -platform=Windows` + пустой `.pak`-стаб через `UnrealPak.exe -Create=<empty.txt>` (именно так собран `RanchDevTools_P`).
