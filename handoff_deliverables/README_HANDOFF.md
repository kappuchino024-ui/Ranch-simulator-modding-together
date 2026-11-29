# RanchAutomation — Autonomous Handoff Pack (Stage 2–3 Deliverables)

Уся папка `handoff_deliverables/` повністю ізольована: **жоден файл ядра `mods/RanchAutomation/` не змінювався**, у GitHub нічого не пушилось.

---

## 1. 3D-моделі (`3d_models/`) — 22 асети / 34 `.fbx` меші (UE 5.7 Ready)

Стандарт кожного асету: `+X` вперед, `+Z` вгору, півот `(0,0,0)` по центру нижньої опори (`minZ = 0.000 m`) або в осях шарнірів (`SM_RoboArm_*`), гладкі фаски (`bevel`) + `EdgeSplit 38°`, окремі 4×PBR PNG (`Albedo`, `Normal`, `Roughness`, `Metallic`), `.fbx`, `.obj`, `.blend` і 4-ракурсний `preview.png`.

- **Роздільність PBR-текстур:** `2048×2048` для всіх станків і роборук, `1024×1024` для дрібних пропів (з 2K мікродеталізацією: направлене шліфування, подряпини, пори, мікросколи фарби, багатошарові Normal/Roughness).

### Основні станції та сховище
- `SM_SimpleSmelter` — Проста плавильна печь (Т1)
- `SM_AdvancedSmelter` — Улучшенная печь (Т2, масивна єдина димова труба)
- `SM_EngineeringDesk` — Інженерний стіл із шарнірною лампою, кресленнями, лещатами та перфопанеллю
- `SM_ResourceStorage` — Склад ресурсів (у стилі ванільного стелажа для їжі, пара до Інженерного столу)
- `SM_MechWorkbench` — Механічний верстак із пресом, маховиком зі спицями, ковадлом і намотувачем

### Механічна рука — 3 окремі тири (ідентична кінематика 5 шарнірів!)
У кожному тирі 5 окремих `.fbx`: `Base` (`Z=0..0.95m`), `Turret` (`Z=0.95m`, shoulder `+0.32m`), `LowerArm` (`+0.85m`), `UpperArm` (`+0.75m` по `+X`), `ToolHead`:
- `SM_RoboArm_T1` — Саморобна з металобрухту + **червоний бензобак із заливною горловиною** (як у лісопилки) + бензиновий двигун
- `SM_RoboArm_T2` — Важка індустріальна жовта техніка з 2 купольними балонами та гідроциліндром
- `SM_RoboArm_T3` — Сучасна CNC-роборука (керамічно-білий композит, титанові сервоприводи, 3-пальцевий захват, оптичний сенсор)

### Машини Тирів 1–3 (GDD)
- `SM_MiniRefinery` — Міні-НПЗ / Хімреактор (Т2)
- `SM_ElectronicsAssembler` — Сборочний станок електроніки (Т3)
- `SM_GasGenerator` — Деталізований OHV-бензогенератор із колесами, ручками, ребрами циліндра та панеллю 220В (Т1–2)
- `SM_SolarPanel` — Сонячна панель + інвертор/батарея (Т3)
- `SM_AutoDrill` — Автономний кар'єрний бур (Т2–3)
- `SM_EggCollector` — Авто-збірник яєць для курятника (Т1)
- `SM_AgroDrone` — Агродрон із баком добрив, форсунками та оптичним сенсором (Т3)

### 7 дрібних пропів (`1024×1024` PBR)
- `SM_Ingot_Iron`, `SM_Ingot_Steel`, `SM_Ingot_Copper`, `SM_GlassSheet`, `SM_GearPart`, `SM_CopperCoil`, `SM_HeavyPickaxe`

---

## 2. Lua-модулі Етапу 2 та UI (`lua_stage2/`)

Усі ID сирих ресурсів збігаються 1-в-1 з `mods/RanchAutomation/Scripts/config.lua`. Усі інтерфейси виконані строго за `shared/ranch_ui_style.md` (Linear RGB, `UBackgroundBlur`, `DrawAs = 4`, `FMargin.bottom` з малої літери, `world:GetAddress()` lifecycle).

| Файл | Призначення |
| :--- | :--- |
| `recipes.lua` | 5 станків, 29 предметів, 15 рецептів, `getRecipe()`, `getRecipesByStation()`, `canCraft()`. |
| `research.lua` | 4 гілки технологій, 20 вузлів Тирів 1–3, `exportState()`/`importState()`, `canUnlock()`, `unlock()`. |
| `storage.lua` | Сховище фізичного Складу ресурсів (`addItem`, `removeItem`, `hasItems`, `consumeItems`, `exportState`/`importState`). |
| `research_ui.lua` | Візуальне 3-колонкове дерево технологій (`1580×860`) із 24 векторними іконками, прогрес-баром і панеллю деталей. |
| `crafting_ui.lua` | Універсальне нативне меню крафту/переплавки для всіх 5 станків (бере ресурси зі Складу і кладе результат на Склад). |
| `storage_ui.lua` | Окреме вікно Складу ресурсів із авто-підбором фізичних предметів поруч і ручним керуванням. |
| `stage2_test_harness.lua` | Автономний тест-запуск: `[E]` на найближчому станку (Стіл / Склад / Піч / Верстак), `[F7]` — Стіл, `[Esc]` — закрити. |
| `icons/` | 24 чіткі `128×128` RGBA PNG іконки (`T_Icon_branch_*` + `T_Icon_tech_*`) для імпорту в UE 5.7 (`TEXTUREGROUP_UI`, `NoMipmaps`, `sRGB = true`). |

---

## 3. Швидка інтеграція в `RanchAutomation`
1. Імпортувати `.fbx` + `textures/` з `3d_models/<AssetName>/` та 24 іконки з `lua_stage2/icons/` у UE 5.7 проєкт мода.
2. Скопіювати `recipes.lua`, `research.lua`, `storage.lua`, `research_ui.lua`, `crafting_ui.lua`, `storage_ui.lua` у `mods/RanchAutomation/Scripts/`.
3. Підключити `Research.exportState()`/`importState()` та `Storage.exportState()`/`importState()` у `state.lua`.
4. У `ResearchUI.init({ ..., iconBasePath = "/Game/Mods/RanchAutomation/Icons/", devMode = false })` вказати фінальний шлях до іконок.
