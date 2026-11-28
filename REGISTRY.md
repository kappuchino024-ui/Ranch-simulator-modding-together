# REGISTRY — Реестр модов и занятых ресурсов

> **Для Antigravity:** обновляй эту таблицу при каждом новом моде или изменении клавиш/хуков/таблиц.

## Моды

| Мод | Автор | Версия | Тип (Lua / Pak) | Точка монтирования Pak | Описание |
|-----|-------|--------|-----------------|------------------------|----------|
| `NoFlyingVehicles` | Valik | 3.3 | Lua | — | Анти-зліт авто, фікс телепорту при виході з авто, стабілізація причепів (Anti-Sway) |
| `RanchQoL` | Valik | 3.1 | Lua + Pak | `/Game/Mods/MultiSaw/` | Проходження крізь рослини + окрема 3D **5-Slot Sawmill** (`$1500` у Hardware Store, справжня мережева реплікація через `FuelToReplicate`, 5 незалежних слотів) + перенесення до 5 колод у руках |
| `BiggerCapacity` | Valik | 1.2 | Lua | — | 5× місткість для відер, доїльних апаратів, холодильників, кошиків, годівниць і причепів для колод |
| `QuickHotbar` | Valik | 3.1 | Lua | — | Миттєве перемикання слотів (`1–6`, `0`) + чесне авто-збереження патронів у Револьвері/Гвинтівці |
| `CarHijack` | Valik | 2.4 | Lua | — | Викрадення будь-якого дорожнього трафіку з підбором кузова, фарби, коліс і тяги в гору |
| `WildlifeMod` | Valik | 1.4 | Lua | — | Збалансовані природні зустрічі диких тварин по всій карті (кооп-сумісно) + розбирання збитих авто тварин |
| `UkrainianRadio` | Valik | 1.0 | Lua | — | Живі українські FM-станції (Radio Browser API + WMPlayer) у всіх авто без втрати сигналу |
| `WildGeese` | Valik | 1.5 | Lua + Pak | `/Game/Mods/WildGeese/` | 3D-зграї диких гусей у небі (60 FPS, реалістичне падіння, розбирання в `BP_ChickenMeat`) |
| `RanchDevTools` | kappuchino024 | 1.3 | Lua + Pak | `/Game/Mods/RanchDevTools/` | Нативний UMG Dev/Test-тулкит: безкоштовне і миттєве будівництво, ластик (F2) з відкатом (Ctrl+Z), спавнер (125+ позицій), час/погода/гроші, політ (F4 Space/Ctrl), телепорти та інспектор (F5) |

## Занятые горячие клавиши (Keybinds)

| Клавиша | Мод | Действие |
|---------|-----|----------|
| `Ctrl + O` | UE4SS (система) | Открыть/скрыть UE4SS GUI |
| `Ctrl + R` | UE4SS (система) | Hot-reload Lua-модов |
| `F1` | `RanchDevTools` | Відкрити / закрити нативне UMG-меню DevTools |
| `F2` | `RanchDevTools` | Знищити об'єкт під прицілом (працює тільки при вкл. Ластику) |
| `Ctrl + Z` | `RanchDevTools` | Відкотити останнє видалення Ластика (до 25 об'єктів) |
| `F3` | `RanchDevTools` | Миттєво добудувати креслення під прицелом |
| `F4` | `RanchDevTools` | Увімкнути / вимкнути Політ (NoClip) |
| `F5` | `RanchDevTools` | Інспектувати об'єкт під прицелом + запис у `inspector_log.txt` |
| `1–6`, `0` | `QuickHotbar` | Швидке перемикання інструментів/зброї |
| `E` | `RanchQoL` / `CarHijack` | Добрати колоду (2..5) / завантажити 5 колод у пилку (коли в руках колода); викрасти трафік-авто (коли біля трафіку) |
| `G` | `CarHijack` | Альтернативна клавіша викрадення трафік-авто |
| `R` | `UkrainianRadio` / `WildGeese` | Вкл/викл радіо (в авто); розібрати збиту гуску (пішки біля гуски) |
| `Tab` | `UkrainianRadio` | Наступна українська радіостанція (в авто) |
| `PageUp` / `PageDown` | `UkrainianRadio` | Гучність радіо +/- (в авто) |
| `F6` | `NoFlyingVehicles` | Витягти застрягле авто (unstick) |
| `F7` | `NoFlyingVehicles` | Увімкнути/вимкнути захист фізики |
| `F8` | `BiggerCapacity` | Пересканувати контейнери на 5× місткість |
| `F9` | `WildlifeMod` | Тестовий спавн диких тварин |
| `F10` | `WildGeese` | Тестовий спавн V-зграї диких гусей |
| `F11` | `RanchQoL` | Дебаг-спавн 5-Slot Sawmill (100% бензин) + 5 колод |

## Занятые хуки и изменяемые таблицы (`DT_*`)

| Цель (Функция / Таблица) | Мод | Способ (Hook / Runtime Inject / Pak) | Примечание |
|--------------------------|-----|--------------------------------------|------------|
| `BP_Farming_Master_C:ReceiveBeginPlay`, `Set_Plant_To_Stage_Index` | `RanchQoL` | Hook | Вимикає `ECC_WorldDynamic` на `Plant_Mesh` (проходження крізь рослини) |
| `BP_TableSawCheap_C:GetMesh`, `ReceiveBeginPlay`, `VirtualOnRepPlaced`, `pickup`, `RPC_S_Interact`, `UpdateWidgetValue` | `RanchQoL` | Hook | Окрема 5-слотова пилорама (тільки для помічених `ScaleZ=1.004`/GUID; звичайна пилка не зачіпається) |
| `BP_Log_C:ObjectDropped`, `pickup` | `RanchQoL` | Hook | Перенесення до 5 колод у руках + акуратне скидання |
| `W_Shop_C:ConstuctWidgetItemsInMainScreen`, `ChangeCategory`, `SpawnItems` | `RanchQoL` | Runtime Inject | Додає окремий товар `5-Slot Sawmill` (`$1500`) у Hardware Store без перезапису `DT_HardwareStore.uasset` |
| `BP_Magnum_C:DecrementBullet`, `ReloadBullets`; `BP_Rifle_C:ReloadBullets`; `MainCharacter3_C:ChangeRoundState` | `QuickHotbar` | Hook | Чесне авто-збереження патронів у барабані/магазині |
| `Demo_TrafficVehicle_Base_C` | `CarHijack` | Runtime Swap | Заміна трафік-авто на кероване авто з підбором кузова/фарби/коліс |
| `ABP_AdvancedPopulationControl` | `WildlifeMod` | Runtime Tuning | Збалансовані зустрічі диких тварин + roadkill `DamageRifle` |
| `Vehicle_RanchBase_C` | `NoFlyingVehicles` | Runtime Guard | Анти-зліт, фікс виходу з авто, Anti-Sway причепів |
| `BP_Rifle_C` / `BP_Magnum_C` (постріл) | `WildGeese` | Hook | Перевірка влучання по 3D-гусях у польоті |
| `BP_MasterBuildPart_C:MulticastBuildPartPlaced` | `RanchDevTools` | Hook | Опційна авто-добудова нових креслень після реального розміщення (лише коли перемикач увімкнено в меню) |
