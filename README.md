# Hexpact Engine

Hexpact Engine 是用 Godot 4.8 製作的六角格即時制戰略遊戲引擎。戰鬥時間軸、電腦對手、3D 棋盤、像素角色、戰役、對話和存檔都能直接使用。內附的獨立主題《渡口試陣》有一關戰役和兩張遭遇戰地圖。預設遭遇戰雙方都能召喚 24 種陣獸，其中 6 種有專屬圖像，其餘以元素棋子顯示。

![青蘆渡戰場，左側藍方陣師的移動範圍與右側敵方的紅色威脅範圍](docs/screenshots/ford.png)

在青蘆渡選擇落腳點時，把游標移到敵方單位上並按住 Alt，即可查看紅色威脅範圍。

## 試玩

安裝 Godot 4.8，在專案根目錄執行以下指令。第一次開啟和新增素材後都要先匯入。

```sh
godot --headless --path . --import
godot --path .
```

選「開始新遊戲」建立角色，進入青蘆渡。主角可選 18 種職業，每種性別共用一套外觀。在陣眼上結束行動可以增加每小時的 MP 收入。召喚陣獸、保護自己的陣師，擊倒對手即可獲勝。選「自由對戰」可在青蘆渡或長風峽與電腦對戰，也能讓兩名玩家在同一台電腦上操作。

## 戰鬥資訊

上方時間軸顯示行動順序。右欄從上到下依序是小地圖、時刻與水位、雙方 MP 收支、地形和單位狀態。指向空格可比較不同移動類型的落腳消耗。「路徑消耗」則顯示行動者走到該格所需的總點數和移動上限。

腳下的圓環代表 P1，菱形代表 P2。行動中的單位有金色輪廓，指向其他單位會顯示陣營色。前景單位擋住行動者時會變成半透明。按 **R** 旋轉棋盤，按 **M** 切換小地圖大小，按 **H** 收合或展開底部提示。

瞄準敵人後，右欄會預覽 HP 變化。同一階段內，將滑鼠移到右欄查看能力說明會保留目標與預覽。進入朝向選擇時，先前指向的格子會清除。

![長風峽的攻擊預覽，右欄顯示目標 HP 將從 10 降至 2，下方列出屬性和朝向加成](docs/screenshots/battle-hud.png)

### 陣師法術與狀態

選定落腳點後，按 **2** 開啟法術選單，再按對應的數字鍵選招。主題可以為每位陣師指定 0–6 招法術。使用下方的 `extended` 範例時，前三招分別是霜封、岩縛和凝結。指向法術可查看完整說明。

![同一角色由左至右為原色、結凍、石化和金屬化](docs/screenshots/statuses.png)

狀態材質直接套用在原圖上。混用不同解析度的動作圖集時，可設定[角色像素尺寸](docs/THEME_PACK.md#角色像素尺寸)。想調整外觀，請參考[法術選單與狀態色](docs/THEME_PACK.md#自訂陣師法術)及[日夜光照與輪廓對照圖](docs/THEME_PACK.md#角色光照與輪廓)。

## 製作主題包

1. 新建 `themes/harbor/`，放入下方的 `pack.json`。資料夾名稱必須與 `id` 相同。這個範例沿用 demo 的規則角色和關卡，先換標題。
2. 在同一個目錄建立 `terms.json`，填入 `{"title":{"zh":"港灣演習","en":"Harbor Drill"}}`。
3. 執行 `godot --path . -- --theme=harbor`。確定標題更新後，可在 `theme.json` 更換色票、字型與素材路徑，在 `creatures.json` 等表格依 ID 改名。
4. 編輯 `campaign.json` 排列關卡，為各關建立同名的 `maps/<id>.json`、`dialogue/<id>.json`，需要演出時再加 `scenes/<id>.json`。在 `skirmish.json` 列出遭遇戰地圖 ID。

```json
{
  "id": "harbor",
  "name": "港灣演習",
  "version": "1.0.0",
  "skirmish_adjustment": 14,
  "skirmish_masters": ["master_00", "master_01"],
  "provides": ["terms.json"]
}
```

想同時試用數值擴充、選職與戰鬥對話，可將 [tests/extended](tests/extended) 複製到 `themes/extended`，執行 `godot --path . -- --theme=extended`。範例提供[自訂陣師法術與結凍、石化、金屬化材質](docs/THEME_PACK.md#自訂陣師法術)、第 7 種地系陣獸、12 種可選職業，以及六段戰鬥對話，涵蓋攻擊、相鄰、低血量、佔領水晶和陣亡五種條件。

![extended 主題的創角畫面，右側列出兩欄共 12 種職業，下方顯示能力雷達圖與職業說明](docs/screenshots/jobs.png)

修改複製後的 `themes/extended/protagonist.json`，調整 `selectable` 清單後重新啟動遊戲，就能看到新的職業選項與排列順序。可參考[原始範例](tests/extended/protagonist.json)。

要完全獨立發行，可從 demo 複製整包，保留 `"standalone": true`，更新 ID 和名稱。複製時略過 `*.import`，讓 Godot 為新資源建立獨立識別碼。詳細格式與缺檔處理見[主題包文件](docs/THEME_PACK.md)。

## 開發工具：地圖編輯器

在專案根目錄執行下列指令。省略 `--map` 會建立新地圖。編輯器只供開發使用，遊戲選單和匯出版本都不包含它。

```sh
godot --path . res://tools/map_editor/editor.tscn -- --theme=demo --map=res://themes/demo/maps/gorge.json
```

![長風峽地圖編輯器，左側是地形筆刷，中央是六角格地圖，右側是地圖屬性](docs/screenshots/editor.png)

按 F 查看長風峽全圖，確認雙方起點後，點右上角的「試玩」即可測試目前配置。

- 左鍵點選或拖曳繪製，右鍵取樣。中鍵拖曳或方向鍵平移，滾輪縮放，R 旋轉，T 切換俯視。
- Ctrl+N 新增、Ctrl+O 開啟、Ctrl+S 儲存、Ctrl+Shift+S 另存新檔。Ctrl+Z 復原，Ctrl+Shift+Z 重做。屬性輸入後按 Enter 或離開欄位套用。
- 點「驗證」後可點選問題定位。儲存前會再驗證一次。試玩時由 CPU 擔任對手，按 Esc 回到編輯器。

示範地圖青蘆渡有 8 顆陣眼，長風峽有 14 顆，均含雙方起點。自訂地圖可用「切換陣眼」自由增減，包含完全不放置。若有放置，雙方都必須能從起點經地面路線抵達每顆陣眼。

製圖工具每方最多放置 25 個單位，含 1 位陣師。試玩與正式戰鬥都使用預置單位的 `facing`（整數 0–5），省略時朝向敵方陣師。

「180° 點對稱鏡像」以陣營 0 起點所在的左半或右半覆寫另一半，可復原。中央欄上半歸左，下半歸右，中心格保留且不能當鏡像起點。地形、高度、陣眼、起點和單位依格號 `(寬−1−x, 高−1−y)` 複製，交換陣營並反轉指定朝向。六角格採奇數列錯位，需幾何對稱時請使用偶數高度。

地圖以 `themes/<id>/maps/<地圖 ID>.json` 為準。`python3 tools/build_maps.py --theme=demo` 僅匯入 `maps/src/*.txt` 中尚無同名 JSON 的舊圖，支援 `units: 0:earth_1@1,2,5`（最後一欄朝向可省略）。之後直接編輯 JSON，另在 `skirmish.json` 登記遭遇戰地圖。

## 預設規則與主題擴充

主題能選地形、開局配置、對手、援軍與解鎖順序。在 `themes/<id>/balance/` 放入 `creatures.json`、`spells.json` 或 `basics.json` 就能新增或覆寫陣獸、技能及基本攻擊。遭遇戰開放合併後的全部陣獸。詳見[主題包規格](docs/THEME_PACK.md)。

- `data/balance/` 預設定義 24 種生物、27 種職業、能力與成長、攻擊與法術、元素相剋、移動成本、地形效果和日夜週期。
- `data/rules/masters.json` 提供預設職業與起始召喚清單，主題可在 `balance/masters.json` 覆寫既有角色的職業、召喚名單與法術清單。戰役主角可依既有創角流程選職業。
- `core/` 處理時間與行動順序、MP 收支、傷害、異常狀態、勝負與 AI 評分。公式見[戰鬥規則](docs/RULES.md)。

## 開發文件

- [戰鬥介面與實機截圖驗證](docs/ENGINE.md#戰鬥介面與實機截圖)
- [引擎架構](docs/ENGINE.md)與[戰鬥規則](docs/RULES.md)
- [製作主題包](docs/THEME_PACK.md)與[撰寫戰役對話](docs/CAMPAIGN.md)
- [操作 BattleSession](docs/BATTLE_API.md)與[錄製及驗證重播](docs/REPLAY.md)

## 驗證與匯出

```sh
godot --headless --path . --script res://tests/run_tests.gd
python3 tools/scenes.py --check
python3 tools/roster_check.py  # 檢查戰役各關的召喚清單，可加 --theme=<id> 指定主題
python3 -m unittest discover -s tests
```

引擎測試一律使用 demo 主題，不受 `project.godot` 的 `themes/active` 影響。自己的主題測試可放在 `tests/` 下的子資料夾，例如 `tests/harbor/test_*.gd`，執行器會為每個子資料夾另開一個程序，並使用資料夾內 `tests.json` 的 `{"theme": "harbor"}`（沒有這個檔案時使用 `themes/active`）。單獨執行某個資料夾可加上 `-- --theme=harbor --dir=res://tests/harbor`。Python 測試同樣固定使用 demo，工具可用 `--theme=<id>` 或環境變數 `HEXPACT_THEME` 指定主題。

Godot 測試會逐步比對固定種子的兩組對戰，分別為角色起始名單（`tests/golden/demo.json`）與完整遭遇戰名單（`tests/golden/demo_skirmish.json`）。Python 測試需要 Pillow 和 NumPy。安裝對應版本的 Godot 匯出範本後，可執行 `./tools/export_all.sh` 產生桌面版，或加上 `--theme=harbor` 選擇自己的主題。

## 授權

- 程式碼（`core/`、`game/`、`tools/`、`tests/` 等）：[MIT](LICENSE)。
- 示範主題 `themes/demo/` 的美術、音樂、音效、地圖與文字：[CC BY 4.0](themes/demo/LICENSE.md)。
- 字型依其各自的 SIL Open Font License 1.1。
