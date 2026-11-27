# RanchQoL (v3.0)

Проходження крізь рослини + окрема 3D 5-Slot Sawmill ($1500 у Hardware Store, 5 незалежних слотів із зеленими зонами, кооп-синк) + перенесення до 5 колод у руках

## Клавіші
- `E (добрати колоду 2..5 / завантажити 5 колод у пилку)`
- `F11 (дебаг-спавн пилки з бензином + 5 колод)`

## Хуки / Таблиці
- `BP_Farming_Master_C:ReceiveBeginPlay, Set_Plant_To_Stage_Index`
- `BP_TableSawCheap_C:GetMesh, ReceiveBeginPlay, VirtualOnRepPlaced, pickup, RPC_S_Interact, UpdateWidgetValue`
- `BP_Log_C:ObjectDropped, pickup`
- `W_Shop_C:ConstuctWidgetItemsInMainScreen, ChangeCategory, SpawnItems (runtime inject 5-Slot Sawmill $1500)`
