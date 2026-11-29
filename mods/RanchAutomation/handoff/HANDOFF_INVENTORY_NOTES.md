# Памятка по `handoff_deliverables/` (коммит `23da288`)

Локальная справка о содержимом папки [handoff_deliverables/](../../handoff_deliverables/README_HANDOFF.md) для будущих этапов интеграции в `RanchAutomation`.

## Что внутри `handoff_deliverables/`
- **`3d_models/` (22 ассета / 34 `.fbx`, `2K` PBR для станков/роборук, `1K` для пропов, `minZ = 0.000`):**
  - Станции и склад: `SM_SimpleSmelter`, `SM_AdvancedSmelter`, `SM_EngineeringDesk`, `SM_ResourceStorage`, `SM_MechWorkbench`.
  - Роборуки (по 5 `.fbx` с единой кинематикой: `Base`, `Turret`, `LowerArm`, `UpperArm`, `ToolHead`): `SM_RoboArm_T1`, `SM_RoboArm_T2`, `SM_RoboArm_T3`.
  - Машины Т1–Т3: `SM_AutoDrill` (`1.92×1.92×2.80`), `SM_GasGenerator` (`1.68×1.08×1.12`), `SM_MiniRefinery`, `SM_ElectronicsAssembler`, `SM_SolarPanel`, `SM_EggCollector`, `SM_AgroDrone`.
  - Мелкие предметы (`1024×1024` PBR): `SM_Ingot_Iron`, `SM_Ingot_Steel`, `SM_Ingot_Copper`, `SM_GlassSheet`, `SM_GearPart`, `SM_CopperCoil`, `SM_HeavyPickaxe`.
- **`lua_stage2/` (6 модулей + тест-харнесс + 24 иконки `128×128` RGBA):**
  - Логика/данные: `recipes.lua` (5 станков, 30 предметов, 15 рецептов; все 12 сырых ID совпадают с `ue4ss/Scripts/config.lua`), `research.lua` (4 ветки, 20 узлов Т1–Т3, `exportState`/`importState`), `storage.lua` (`exportState`/`importState`).
  - Интерфейсы (`ranch_ui_style.md`): `research_ui.lua`, `crafting_ui.lua`, `storage_ui.lua`.
  - Автономный тест-раннер: `stage2_test_harness.lua`.
  - Иконки: `icons/*.png` (импортировать в `/Game/Mods/RanchAutomation/Icons/` с `TEXTUREGROUP_UI`, `NoMipmaps`, `sRGB = true`, `NeverStream = true`).

## Важные нюансы интеграции (когда придёт время)
1. **Путь Lua:** Скрипты ядра мода находятся в `mods/RanchAutomation/ue4ss/Scripts/` (а не `mods/RanchAutomation/Scripts/`, как указано в `README_HANDOFF.md`).
2. **Этап 4 Карьера (застройка и техника):** При желании для бетонных площадок `autodrill_pad` и `drill_gen_pad` можно сразу подключить готовые меши `SM_AutoDrill` и `SM_GasGenerator` из `handoff_deliverables/3d_models/`.
3. **Состояние:** `Research.exportState()`/`importState()` и `Storage.exportState()`/`importState()` нужно будет привязать к `state.lua`, а все новые UE-ассеты — пропустить через `build_automation_assets.py` -> `Cook` -> `IoStore` (`RanchAutomation_files.txt` + `.uasset` + `.ubulk`).
