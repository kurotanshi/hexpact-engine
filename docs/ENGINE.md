# Hexpact Engine 開發指南

| 我想做的事 | 從這裡開始 |
|---|---|
| 調整數值、加入陣獸與技能、限制主角選職 | [主題包](THEME_PACK.md) |
| 設定敵我陣容、撰寫交手對話和遺言 | [戰役與對話](CAMPAIGN.md) |
| 在沒有畫面的環境執行戰鬥、預覽或分段結算 | [戰鬥 API](BATTLE_API.md) |
| 錄製指令、定位第一個分歧步驟 | [存檔與重播](REPLAY.md) |
| 查詢移動成本、傷害、MP 和時間公式 | [戰鬥規則](RULES.md) |

## 邊界

- `core/` 以 `data/balance/` 為預設。此目錄提供數值、成長、攻擊與技能、元素、地形、時間、傷害、AI 和 tuning。角色配備另放 `data/rules/masters.json`。
- `game/` 負責畫面、輸入、音訊播放與演出。畫面用合併後的規則 ID 對應文字與圖像。職業、召喚清單和數值不能由顯示資料提供。地圖、初始配置、關卡順序、援軍、對手和解鎖順序是關卡內容，沿用相同的戰鬥規則。
- `themes/<id>/` 提供文字、劇情、地圖、造型、字型和音訊。主題選定後整個程序共用。專案以 `themes/base` 指定預設包。獨立引擎的預設包是 `demo`。

主題包也能在 `balance/` 擴充陣獸、技能和普攻，或覆寫陣師的職業、起始召喚名單與法術清單。啟動時 [ThemePack](../game/theme_pack.gd) 選定主題，[Balance](../core/balance.gd) 驗證合併後的資料。四張表全部通過才會一起套用。

比對兩套主題或數值時，請分別啟動兩個 Godot 程序，各自傳入 `-- --theme=<id>`。執行中的戰局與 AI 工作共用同一套數值，不能在中途替換。主題整合時記錄測試通過的引擎 commit 與主題版本。規則或數值變更後，依[重播文件](REPLAY.md)檢查相容性。

## 一次行動如何執行

```mermaid
flowchart TD
    Player[玩家輸入] --> UI[戰鬥畫面]
    CPU[CPU 決策] --> UI
    UI -->|commit| Session[BattleSession]
    Session -->|移動與行動事件副本| Scene[移動動畫與攻擊前對話]
    Scene -->|resolve| Session
    Replay[指令重播] -->|submit| Session
    Session --> Rules[Timeline 與 Actions]
    Rules --> State[BattleState]
    Session -->|完整事件| View[動畫與行動後對話]
```

[戰鬥畫面](../game/battle/battle.gd) 負責安排演出。[BattleSession](../core/battle_session.gd) 控制何時可推進時間、接受指令及結算。預覽在戰局副本上執行相同指令。重播直接提交已錄製的指令，略過 AI 搜尋和對話。

[AI 排程器](../game/battle/cpu_scheduler.gd) 將 `CPU.choose` 交給 `WorkerThreadPool`，搜尋只修改獨立戰局副本。主執行緒只採用目前回合的結果，先還原搜尋後的 RNG 再提交指令。重開、解散或重新推進回合後，舊任務即使完成也不會套用。離開戰鬥場景時會等待剩餘工作結束。

[對話觸發器](../game/battle/dialogue_triggers.gd) 驗證條件並找出事件對應的單位或地格。戰鬥畫面負責演出、鏡頭及已播放的對話 ID。[Saves](../game/saves.gd) 負責讀寫與驗證存檔，[BattleSave](../core/battle_save.gd) 負責編解碼戰局快照。

## 戰鬥介面與實機截圖

[戰鬥控制器](../game/battle/battle.gd) 在切換階段時清除指向格。[右側資訊欄](../game/battle/hud_status.gd) 沒有指向目標時仍顯示行動者，底部提示則顯示移動說明。攻擊預覽優先保留 HP 數值，長名稱以省略號收尾。法術選單依招數調整高度，每招顯示兩行說明，指向後可讀全文。

[戰場](../game/battle/field.gd) 用角色遮罩判斷遮擋。只有外框相交、實心像素沒有重疊時，前景單位維持原本的不透明度。下圖的前景單位遮住了行動者，因此呈現半透明，點選它仍會選到前景單位。

![長風峽的前景單位淡出，後方行動者的金色輪廓仍可見](screenshots/occlusion.png)

先匯入資源，再於有圖形顯示的環境執行 [capture_battle.gd](../tools/capture_battle.gd)。預設輸出至 `themes/demo/art/samples/`。加上 `--headless` 只做檢查，不會產生 PNG。

| 要驗證的情境 | 指令 |
|---|---|
| 戰場、指令、法術、預覽與遮擋 | `godot --script res://tools/capture_battle.gd` |
| 前景淡出、點選和旋轉後還原 | `godot --script res://tools/capture_battle.gd -- c4e` |
| 中英文、一般與精簡模式的 HUD | `godot --script res://tools/capture_battle.gd -- c4h size=1280x720` |

檢查 HUD 時，另以 `1920x1080`、`2400x1350` 重跑。一般模式字級下限為 14 px，精簡模式為 16 px 再縮放至 85%。請抽查長譯文、目標名稱與 HP、朝向標題和法術說明。`c4h` 不執行遮擋案例，改動鏡頭或側欄後也要跑 `c4e`。角色光照另見[八種情境對照](THEME_PACK.md#角色光照與輪廓)。

## 修改後如何驗證

在專案根目錄使用 Godot 4.8。首次開啟先匯入資源，再執行測試。Python 測試需安裝 Pillow 和 NumPy。

```sh
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
python3 -m unittest discover -s tests
```

修改主題時，另外執行[主題包檢查](THEME_PACK.md#工具與匯出)。改動戰鬥規則時，請核對[兩組 Golden 對戰](REPLAY.md#回歸測試)並確認重播版本是否需要調整。
