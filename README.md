# Ranch Simulator — Общий репозиторий модов

Приватный монорепозиторий для совместной разработки модов к **Ranch Simulator (UE 5.7.4)** через Antigravity.

## Структура

```text
├── AGENT_RULES.md       # Правила для обоих Antigravity (обязательно к чтению перед правками!)
├── REGISTRY.md          # Реестр модов, занятых клавиш, хуков и таблиц
├── scripts/
│   ├── sync_mods.ps1    # Авто-установка модов в игру (сам находит папку Steam)
│   └── backup_saves.ps1 # Резервная копия сохранений перед тестами
├── shared/              # Общие Lua-утилиты (если нужны нескольким модам)
└── mods/
    └── <ModName>/       # Автономный мод (meta.json + ue4ss/ + paks/ + README.md)
```

## Быстрый старт (для обоих участников)

1. Клонировать репозиторий:
   ```powershell
   git clone https://github.com/kappuchino024-ui/Ranch-simulator-modding-together.git
   ```
2. Обновить моды с GitHub и установить их в игру:
   ```powershell
   git pull
   powershell -ExecutionPolicy Bypass -File .\scripts\sync_mods.ps1
   ```
   Чтобы установить только конкретный мод:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\sync_mods.ps1 -Mods ModA,ModB
   ```
   Чтобы сначала сделать бэкап сохранений:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\backup_saves.ps1
   ```
