# 戰役與戰鬥對話

[回到引擎文件](ENGINE.md)

## 建立關卡

在主題根目錄的 [campaign.json](../tests/extended/campaign.json) 依序列出關卡。`id` 對應地圖、對話和過場檔名，`opponent_id` 指定對手，`unlock_creatures` 列出過關解鎖的陣獸。以下範例沿用 demo 的 `ford` 地圖，並使用 [extended 的數值表](../tests/extended/balance)。若只使用預設數值，請把 `earth_7` 換成 `earth_1`。

```json
[
  {
    "id": "ford",
    "name": {
      "zh": "青蘆渡",
      "en": "Reedwater Ford"
    },
    "opponent_id": "master_01",
    "player_adjustment": 14,
    "opponent_adjustment": 8,
    "victory_condition": {
      "zh": "擊倒對方陣師",
      "en": "Defeat the opposing strategist"
    },
    "unlock_creatures": [],
    "opponent_creatures": [
      "earth_7"
    ]
  }
]
```

`campaign.json` 的每一關可用 `opponent_creatures` 指定對手的召喚清單。由其他角色帶隊時（`player_master` 不是 `hero`），可用 `player_creatures` 指定我方清單。兩欄都只接受合併後的陣獸 ID 陣列，同一清單內不得重複。省略時沿用角色的起始清單，空陣列代表不能召喚。主角帶隊時一律使用已解鎖的清單。遭遇戰雙方皆可召喚合併後的全部陣獸，預設為 24 種。

陣師法術由 [`balance/masters.json` 的 `skills`](THEME_PACK.md#自訂陣師法術) 決定。主角使用 `master_00` 的清單，客座陣師與對手使用各自的清單。關卡的 `player_creatures` 和 `opponent_creatures` 只改變召喚名單。

戰鬥畫面左下角的提示欄預設由嚮導（`advisor`）說話。某一關可設 `"advisor": "master_03"`（陣師 ID 或 `hero`），改由那位角色顯示在提示欄，欄位顯示他的小頭像和名字。小頭像可另外準備 `<頭像名>_calm`、`_tip`、`_warn` 三種心情，缺圖時用一般小頭像。設 `"advisor": null` 則整個提示欄不出現，例如嚮導本人就是這關的對手。沒有這一欄時與舊版相同。

某一關可設 `"dialogue_background": "palace"`（UI 目錄的圖片名，不含副檔名），讓這一關在對話畫面播放的戰前、戰後與敗戰對話改用這張背景，例如宮殿或軍帳，從對話畫面打開的對話紀錄也沿用它。該段對話有演出腳本（`scenes/<id>.json`）時改在戰場播放過場，不會用到這張背景。圖片會蓋滿整個視窗，同心圓預設不畫，主題的 `menu.dim` 也會套用。找不到圖片時發出警告，改用主題的 `menu` 背景；主題沒有設定時照舊。沒有這一欄時與舊版相同。

某一關要換一套提示台詞時，可加 `tips` 物件，格式與 `terms.json` 的 `tips` 相同，只寫要換的鍵：

```json
{"id": "stage_15", "tips": {"move": {"zh": "……照你說的走就是了。", "en": "...Fine. Move where you like."}}}
```

只有這一關的戰鬥（含讀取這一關的戰鬥存檔）會用新台詞，沒寫到的鍵沿用 `terms.json`，其他關卡與遭遇戰不受影響。檢查規則：鍵必須是 `terms.json` 的 `tips` 已有的鍵；語言鍵要和原本完全相同；`stats`、`analyses` 這類清單要給相同行數；原文有 `%d`、`%s` 等代入位置時，新台詞要依相同順序保留（`%%` 不算）。不符合時開遊戲會指出是哪一關哪個鍵。

每關可用 `player_adjustment` 和 `opponent_adjustment` 分別指定雙方陣師的能力索引，含由其他角色帶隊的關卡。限整數 0–39，省略的一方沿用 `tuning.adjustment`（預設 0）。索引同時決定職業能力、移動力和 MP 上限。讀取戰鬥存檔沿用開局時的索引。

## 第三方援軍

盟友派來的部隊或中立的野獸，可在地圖檔 `maps/<id>.json` 用 `third_parties` 宣告。沒有這一欄的地圖、存檔和重播與舊版完全相同。以下範例在開場放兩隻替我方作戰的援軍，兩小時後再出現一隻對雙方都有敵意的野獸。

```json
"third_parties": [
  {
    "allied_with": 0,
    "color": "#F2C230",
    "units": [
      {"creature": "earth_1", "x": 3, "y": 7, "facing": 0},
      {"creature": "fire_1", "x": 4, "y": 7}
    ]
  },
  {
    "allied_with": null,
    "ai": "hold",
    "arrive_after": 120,
    "units": [{"creature": "sky_3", "x": 10, "y": 2}]
  }
]
```

| 欄位 | 說明 |
|---|---|
| `allied_with` | 0 與我方同盟，1 與敵方同盟，`null` 對雙方都有敵意 |
| `units` | 至少一隻。`creature`、`x`、`y` 必填，`facing` 為 0–5，省略時面向敵方陣師 |
| `color` | 選用。輪廓、底環、HP 條、時間軸、小地圖和名字文字的顏色。`"side"` 用同盟一方的陣營色，需要 `allied_with` 為 0 或 1。省略時用主題 `theme.json` 的 `colors.third`，再省略則為黃色 |
| `ai` | `cpu`（預設）照一般 CPU 行動，`hold` 只在原地攻擊或施法 |
| `arrive_after` | 開戰後幾分鐘出現，預設 0。到時若格子被占，改放最近的空格 |
| `captures` | 預設 `false`，不能佔領魔晶石。`true` 時同盟的第三方替盟友佔領，敵對的第三方把魔晶石變回無主。有 `controlled` 時預設 `true` |
| `controlled` | 選用，`true` 時由我方玩家操作，只能搭配 `allied_with: 0`。玩家設成 CPU 時一併交給 CPU |

第三方不由任何一方的陣師支付召喚費或維持費，施放陣獸技能也不耗 MP，不計入雙方的建立數。預設勝負只看兩位陣師，消滅第三方不會分出勝負；要把第三方當成護送或擊倒目標，見[勝敗條件](#勝敗條件objectives)。自由對戰不會出現第三方，地圖的 `third_parties` 只在戰役關卡生效。規則細節見 [戰鬥規則](RULES.md#3-mp召喚與維持)。

開場就出現的第三方與預置單位一樣，不能放在被占或無法站立的格子上，地圖編輯器會列出這類問題。編輯器目前不顯示第三方，請直接編輯 JSON。

### 具名援軍

張飛這類有名有姓的將領，用第三方隊伍加上具名陣獸表示。以下範例讓張飛在開戰一小時後加入我方，由玩家操作，顏色和我方相同。

```json
"third_parties": [
  {
    "allied_with": 0,
    "controlled": true,
    "color": "side",
    "arrive_after": 60,
    "units": [{"creature": "officer_zhangfei", "as": "master_21", "x": 3, "y": 7}]
  }
]
```

- 陣獸種類在 `balance/creatures.json` 標記 `"named": true`，並用 `skills` 列出 1 到 3 個陣獸技能（見 [主題包](THEME_PACK.md)）。具名種類不能放進任何召喚名單，自由對戰也不會開放。
- 單位的 `as` 是這位將領的陣師資料 ID。名字、立繪、對話說話者，以及 `master_hp`、`death` 等對話條件都用這個 ID。只當援軍、從不當主帥的將領，也加一筆陣師資料並設 `skirmish: false`。
- 具名單位不累積經驗，不會升級。後面的章節要變強，就換一個數值更高的種類，例如 `officer_zhangfei_2`。
- 和其他第三方一樣不花 MP、不付維持費、不能遣散，施放技能也不花 MP。

啟動時會檢查每一關的地圖：

- 用 `as` 的單位必須是具名種類。
- 同一位將領一關只能出現一次，也不能是這一關任何一方的主帥。
- 每一方的具名單位最多 5 位，中途進場的也算。上限目前固定為 5。

和同盟一方同色時，棋子和時間軸不另加標記，名字前的標籤也沿用同盟一方（例如 P1）；用第三色的隊伍標示「第三方」。第三方單位的資訊卡顯示維持費 0，具名單位只顯示等級，不顯示經驗值。

## 勝敗條件（`objectives`）

預設只要擊倒對方陣師就分出勝負。要加上「守到某個時間」「護送到某處」「擊倒某個單位」這類條件，在地圖檔或 `campaign.json` 的關卡加 `objectives`。兩邊都寫時以關卡為準，自由對戰用地圖的。沒有這一欄的地圖、存檔和重播與舊版完全相同。

以下範例讓我方守到開戰後三小時就贏，敵方任一單位踏上渡口兩格或護衛 `escort` 陣亡則輸。

```json
"objectives": {
  "win": [
    {"type": "survive_until", "minutes": 180}
  ],
  "lose": [
    {"type": "reach", "tiles": [[5, 3], [5, 4]], "side": 1},
    {"type": "unit_dead", "unit": "escort",
     "text": {"zh": "護衛隊長陣亡", "en": "The escort captain falls"}}
  ]
}
```

條件一律從我方（P1）的角度寫：`win` 任一條成立我方勝，`lose` 任一條成立我方敗。敵方的目標寫成我方的 `lose`。兩個清單至少要有一條條件，可以只寫其中一個。

| 種類 | 欄位 | 成立時機 |
|---|---|---|
| `survive_until` | `minutes`：開戰後的分鐘數，至少 1 | 戰鬥時鐘到達該時間 |
| `reach` | `tiles`：地圖內的格子 `[x, y]`，不得重複；`side` 或 `unit` 擇一 | `side: 0` 或 `1` 時該方任一單位（含同盟的第三方）踏上任一格；加 `"master": true` 則限該方陣師。`unit` 指定某個單位踏上任一格 |
| `unit_dead` | `unit` | 指定的單位陣亡 |

- `unit` 填地圖 `units` 裡預置單位的 `id`（見[指定場上的其他單位](#指定場上的其他單位)），或第三方隊伍成員的 `id`。第三方成員可在 `units` 的每一隻加 `"id": "caravan"`，ID 不能和預置單位重複。同盟的第三方抵達目標格時算替盟友抵達，所以護送對象可以是第三方。
- `text` 選用，提供 `zh` 和 `en` 時 HUD 顯示這段文字，否則依 `terms.json` 的 `objective_time`、`objective_reach`、`objective_dead` 組成，例如「時間到 03:00」。
- 關卡寫了 `objectives` 就完全取代地圖的，不會合併。關卡要清掉地圖的條件時，目前做不到，請改用另一張地圖。

勝負的判斷順序：

1. 每個完整事件結算後先看陣師，一方陣師倒下就照舊分出勝負，條件不再看。
2. 兩位陣師都在時才看條件。同一事件裡 `win` 和 `lose` 都成立時，行動方判負，和陣師同時倒下的規則相同（見 [D-15](RULES.md#9-勝敗)）。
3. 時間條件在時間軸推進時判斷，不屬於任何一方的行動。同一時刻我方守住、敵方也達成目標時，判我方敗。

自由對戰不會出現第三方，所以地圖上指定第三方成員的條件在自由對戰中會被略過；全部被略過時就只看陣師。戰鬥存檔會一併保存條件，讀檔時用存檔裡的版本。CPU 會往目標格移動、追擊要擊倒的單位，防守方則守住目標格並保護目標單位。不論 CPU 操作的是哪一方，都會優先擊倒抵達後會讓自己判敗的敵方單位，也不會擊倒陣亡後會讓自己判敗的單位。

戰鬥畫面左上角列出最多四條條件，勝利條件用強調色，失敗條件用攻擊色。`reach` 的格子在地圖上加一圈同色的框，滑鼠停在空的目標格上時，提示欄顯示那條條件。因條件分出勝負時，結束畫面多一行說明是哪一條。戰役模式沒有內建結果畫面，下游可讀取戰鬥場景的 `objective_end` 自行演出：它是結束事件，`objective` 為 `"win"` 或 `"lose"`，`index` 是清單中的第幾條（從 0 起算），`winner` 是勝方；不是因條件結束時為空字典。關卡選擇畫面仍顯示關卡的 `victory_condition` 文字，加了條件時請一併改寫。

## 戰役中的對話

在 `dialogue/<stage>.json` 增加選用的 `battle` 陣列。可執行 `python3 tools/scenes.py --check --theme=<id>` 檢查，即使關卡沒有過場腳本也會驗證。每段使用關卡內唯一的非空字串 `id`。`lines` 至少一行，說話者和中英文文字沿用戰前對話格式，支援 `{hero}`。

以下是 [extended 的完整六段對話](../tests/extended/dialogue/ford.json)。只需將 `battle` 欄位放入該關的對話物件，保留原有戰前與戰後內容。

```json
{
  "battle": [
    {
      "id": "hp_low",
      "when": {"type": "master_hp", "side": 1, "at_most": 3},
      "lines": [
        {"speaker": "master_01", "text": {"zh": "{hero}，你倒是找到了近路。", "en": "So you found the shortcut, {hero}."}},
        {"speaker": "hero", "text": {"zh": "是潮水幫的忙。", "en": "I had a little help from the tide."}}
      ]
    },
    {
      "id": "bridge",
      "when": {"type": "pylon", "pos": [4, 1], "by": 0},
      "lines": [
        {"speaker": "advisor", "text": {"zh": "橋頭已經亮了！", "en": "The bridge is lit!"}}
      ]
    },
    {
      "id": "duel",
      "when": {"type": "attack", "by": "hero", "target": "master_01", "melee": true},
      "lines": [{"speaker": "hero", "text": {"zh": "讓我試試。", "en": "Let me try."}}]
    },
    {
      "id": "counter",
      "when": {"type": "attack", "by": "master_01", "target": "hero"},
      "lines": [{"speaker": "master_01", "text": {"zh": "換我了。", "en": "My turn."}}]
    },
    {
      "id": "meet",
      "when": {"type": "adjacent", "a": "master_01", "b": "hero"},
      "lines": [{"speaker": "master_01", "text": {"zh": "又見面了。", "en": "We meet again."}}]
    },
    {
      "id": "farewell",
      "when": {"type": "death", "target": "master_01"},
      "lines": [{"speaker": "master_01", "text": {"zh": "渡口就交給你了。", "en": "The ford is yours to guard."}}]
    }
  ]
}
```

## 戰場場景

關卡可以加上 `"scenery": "harbor"` 指定主題的場景組，地圖 JSON 也可以有同名欄位。關卡優先於地圖，兩者都沒有時用主題的預設場景組。這一關的戰前、戰後過場也用同一組場景（地形、遠景、擺設與夜間光線），和接下來的戰鬥畫面一致。場景組的內容見 [THEME_PACK.md](THEME_PACK.md#戰場場景組)。

室內地圖的 `lighting`（`indoor_dim`、`indoor_bright`、`indoor_dark`）同時決定戰鬥的時段和畫面的光線。過場腳本的戰前或戰後段落可以加 `"light"`，只改這段過場的光線，戰鬥的時段、重播和數值指紋都不變：

```json
"post": {"clock": "20:00", "light": "night", "cast": {...}, "beats": [...]}
```

`light` 可填 `dusk`（黃昏）、`day`（白天）或 `night`（夜晚），省略時照地圖的 `lighting`。例如大廳關卡為了戰鬥平衡用 `indoor_bright`，戰後的深夜過場可以用 `"light": "night"`。室外地圖的光線由 `clock` 決定，加 `light` 會被過場檢查擋下。

## 回憶濾鏡

過場腳本（`scenes/<id>.json`）可以用 `filter` 指令替戰場蓋上一層色調，適合在後期劇情回想前面經歷過的名場面：在同一段過場裡先開濾鏡，重演當年的對話和走位，演完再切回原色。

```json
{"do": "filter", "to": "sepia", "time": 0.8, "vignette": 0.4},
{"do": "say", "line": 3},
{"do": "walk", "who": "rival", "to": [4, 3]},
{"do": "filter", "to": "none"}
```

- `to`：`sepia`（泛黃）、`gray`（灰階）或 `none`（恢復原色），必填。
- `time`：漸變秒數，0 以上，省略時 0.6。填 0 立刻切換；放在腳本第一拍時會在淡入前套好，過場一開場就是回憶色調。
- `strength`：色調濃度，0 到 1，省略時 1。
- `vignette`：四周變暗的程度，0 到 1，省略時 0（不變暗）。
- `dialogue`：設為 `true` 時連同對話框、頭像、表情符號和關卡標題一起套上色調，省略時 `false`。
- `nowait`：和其他指令一樣，設為 `true` 時不等漸變結束就接著演下一拍。

濾鏡預設只蓋在戰場畫面上，對話框、頭像、表情符號和按鈕維持原色；加上 `"dialogue": true` 時，除了上方的按鈕列和對話紀錄，整個畫面都套上色調。效果持續到下一個 `filter` 或這段過場結束，下一段過場和之後的戰鬥都從原色開始。沒有用到 `filter` 的過場外觀不變。對話畫面（不在戰場播放的對話）不受影響。

## 天氣

地圖 JSON 可以加上 `"weather": "rain"`，讓這張地圖的戰鬥和過場都下雨。可填 `rain`（雨）、`snow`（雪）、`fog`（霧）或 `none`（無），省略時與舊版相同。天氣只是畫面效果，不影響移動、視野或任何規則。填了其他值會發出警告並當作 `none`。

天氣畫在戰場畫面上，在格子標記、角色徽章、介面和對話框之下；回憶濾鏡也會蓋住天氣。開啟「減少動態效果」時雨滴、雪花和霧靜止不動。主題可以換成自己的雨、雪、霧圖片，見 [THEME_PACK.md](THEME_PACK.md#天氣圖片)。

過場腳本可以用 `weather` 指令在演出中途改變天氣，例如回憶開始時下雪、回到現在時放晴：

```json
{"do": "weather", "to": "snow", "time": 1.5},
{"do": "weather", "to": "none"}
```

- `to`：`rain`、`snow`、`fog` 或 `none`，必填。新的天氣取代原本的天氣，兩者交叉淡換。
- `time`：漸變秒數，0 以上，省略時 1。填 0 立刻切換；放在腳本第一拍時會在淡入前套好。
- `strength`：天氣濃度，0 到 1，省略時 1。
- `nowait`：設為 `true` 時不等漸變結束就接著演下一拍。

改變只持續到這段過場結束，下一段過場和之後的戰鬥都回到地圖本身的天氣。

## 過場物件

劇情裡常有不是角色的大型物件，例如停著的列車、衝進來的推車、船或城門。過場腳本可以把它們放上戰場、直線移動，再拿走：

```json
{"do": "place", "id": "train", "image": "art/objects/train.png", "at": [3, 4], "cells": 2, "face": [6, 4]},
{"do": "slide", "id": "train", "to": [7, 4], "time": 1.2, "nowait": true},
{"do": "shake", "time": 0.4},
{"do": "remove", "id": "train"}
```

- `place`：放上一個物件，`id`、`image`、`at` 必填。`id` 是這段過場內的名字，不能和角色、陣獸或其他物件重複。`image` 是主題目錄內的圖片。`cells` 是物件橫跨的格數，1 到 8，省略時 1。物件從 `at` 這格開始，朝 `face` 的方向一格一格排過去；`face` 可以填格子、場上角色或其他物件，省略時往右（x 增加的方向）排。`scale` 是繪製倍率，0.5 到 3，省略時 1：圖片依倍率放大或縮小，底邊仍站在原本那幾格的中間，橫跨的格數和翻轉都不變，所以車頭加煤水車這類比角色高大的物件不必多佔格子。
- `slide`：把物件直線移到 `to`，`to` 是物件起始格的新位置，排列方向不變。`time` 是移動秒數，0 以上，省略時 1。搭配 `nowait` 和 `shake` 可以演出列車進站或推車撞上車站。
- `remove`：把物件淡出拿走。

物件跟角色一樣直立、轉向鏡頭，受戰場光線影響，前後遮擋也跟角色一致。寬度剛好蓋住橫跨的格子，高度依圖片比例決定，底邊站在格子上。圖片請畫成物件朝右（朝 `face` 的方向），物件往畫面左方排列時會左右翻轉，旋轉鏡頭後也會跟著翻轉，所以列車的車頭永遠在前進方向。物件不擋路，角色可以站在旁邊或走過去。`face`、`act` 的 `to` 和 `camera` 的 `to` 都可以填物件 `id`，角色會看向物件的中間那格，鏡頭會對準物件。

地圖 JSON 可以用 `objects` 列出一開始就在場上的物件，欄位與 `place` 相同（`face` 只能填格子）。這些物件會出現在這張地圖的每段過場裡，腳本可以直接 `slide` 或 `remove` 它們。加上 `"battle": true` 的物件在戰鬥中也會顯示，只是裝飾，不影響移動、視野或任何規則。

```json
"objects": [{"id": "station", "image": "art/objects/station.png", "at": [8, 2], "cells": 3, "battle": true}]
```

格式不對的物件（缺欄位、找不到圖片、超出地圖、`id` 重複）會發出警告並略過，過場檢查也會指出腳本裡的錯誤。

## 逐鏡景深

過場的景深平常照主題的 `cutscene_focus`（見 [THEME_PACK.md](THEME_PACK.md#過場景深)）。一種設定不一定適合每個鏡頭：拉遠的空景會讓上下兩端糊得像模型，只拍物件的鏡頭又沒有東西在焦點內。腳本可以用 `focus` 指令逐鏡改變：

```json
{"do": "focus", "mode": "off"},
{"do": "say", "line": 0},
{"do": "focus", "on": ["hero", "train"], "time": 0.6},
{"do": "focus", "mode": "cast"}
```

- `mode`：`cast`（全體角色清楚）、`speaker`（只有說話的人清楚）或 `off`（不模糊）。
- `on`：要保持清楚的角色或物件名字，物件以它橫跨的每一格計算。填了 `on` 時以名單為準，不看 `mode`；名單裡的角色離場或物件被拿走後就不算。`on` 不能和 `"mode": "off"` 一起用。
- `mode` 和 `on` 至少填一個。只填 `mode` 會清掉先前的名單。
- `time`：漸變秒數，0 以上，省略時 0.6。填 0 立刻切換；放在腳本第一拍時會在淡入前套好。開啟「減少動態效果」時一律立刻切換。
- `nowait`：設為 `true` 時不等漸變結束就接著演下一拍。

效果持續到下一個 `focus` 或這段過場結束，下一段過場回到主題的設定。玩家在設定裡關閉景深時，這個指令不起作用。沒有用到 `focus` 的過場外觀不變。

## 地圖裝飾

地圖 JSON 可以用 `decor` 在格子頂面貼上裝飾圖，例如一格木箱，或一整條鐵軌、道路、河道：

```json
"decor": [
  {"image": "art/decor/crate.png", "cells": [[4, 2]]},
  {"image": "art/decor/track.png", "cells": [[1, 3], [2, 3], [3, 3], [3, 4]], "connect": true}
]
```

- `image`：主題目錄內的圖片，必填。
- `cells`：要貼的格子，必填，可以列很多格。
- `connect`：設為 `true` 時，同一筆裡相鄰的格子會接成一條線。每格依相鄰的方向自動選用直線、彎道或端點，再以 60° 為單位轉向。省略時每格都貼同一張圖，不轉向。

接成線的裝飾需要在 `image` 旁邊準備四張圖，檔名在原檔名後加上種類，例如 `track.png` 旁邊的 `track_straight.png`、`track_bend.png`、`track_sharp.png`、`track_end.png`。四張圖都是從正上方往下看的正方形，北方（y 減少的方向）朝上，六角形的尖角朝上下，並畫成以下方向，引擎會替你轉到其他方向。正方形的高度等於六角形上下兩個尖角的距離，六角形的寬度是正方形的 86.6%（例如 256 像素的圖，六角形左右兩邊在 x≈17 和 x≈239），接成線的圖要畫到六角形的邊上才接得起來：

- `straight`：連接西邊和東邊。
- `bend`（120° 彎）：連接東邊和西北。
- `sharp`（60° 急彎）：連接東邊和東北。
- `end`：線的盡頭，往東接出去。

只有一格、沒有相鄰格的格子用 `image` 本身。三條以上的岔路還沒有對應的圖，會用 `image` 本身並發出一次警告；缺少某種圖時也會改用 `image` 並警告。

裝飾貼在格子頂面，戰鬥和過場都會顯示，不受「場景裝飾」設定影響，也不影響移動、視野或任何規則。有裝飾的格子不會再放主題場景組的 `props` 道具。格式不對的項目（找不到圖片、沒有格子、格子超出地圖）會發出警告並略過。地圖編輯器目前還不能編輯裝飾，請直接修改地圖 JSON。

## 指定場上的其他單位

地圖 `units` 裡預先擺放的單位可以加上 `id`，例如 `{"side":1,"creature":"earth_3","x":6,"y":2,"id":"gatekeeper"}`。ID 須為關卡內唯一的非空字串，不能使用陣師 ID、`hero`、`advisor` 或 `narrator`。對話條件中原本填陣師的欄位（`target`、`by`、`a`、`b`）都可以改填這個 ID。

每段對話還可加上 `"camera": "gatekeeper"`，讓鏡頭先看向指定的陣師或擺放單位，而不是觸發條件的位置。

## 觸發條件與順序

- `{"type":"master_hp","target":"master_01","at_most":3}` 在指定陣師仍然存活且 HP 不高於門檻時觸發。`at_most` 為整數 1–9。也可沿用 `side` 指定我方（0）或敵方（1），與 `target` 擇一。
- `{"type":"death","target":"master_01"}` 只在本次行動造成指定陣師陣亡時觸發。致命一擊會略過該人物的低血量對話，播完陣亡對話才進入戰役結果畫面。
- `pylon` 的 `by` 使用 0（我方）或 1（敵方）。只在本次行動由指定一方佔領 `pos` 所在的水晶時觸發。座標為地圖的 `[x,y]`，從 0 起算。
- `{"type":"attack","by":"hero","target":"master_01","melee":true}` 在移動完成、傷害結算前播放。普攻或傷害法術涵蓋目標即符合，包含範圍法術。`melee` 為 true 時限定兩人距離為 1，省略時不限。互換 `by` 和 `target` 即可指定敵方出手。
- `{"type":"adjacent","a":"hero","b":"master_01"}` 在行動後檢查兩名陣師是否存活且相鄰，順序不限。指定人物時使用當關出場的陣師 ID。若雙方 ID 相同，請改用 `side` 判斷低血量，其他指定人物的條件無法區分雙方。`hero` 指 `master_00`，客座陣師帶隊時請填該角色的 ID。
- 玩家與 CPU 都可觸發對話。除 `attack` 外，各條件均在結算與動畫結束後檢查。每個時點依陣列順序播放，期間暫停時間軸。按 Enter、空白鍵或點擊畫面前進，按 Esc 或「跳過」只略過當前段落。
- 同一場戰鬥每段最多觸發一次。已觸發 ID 存在 `payload.battle.dialogue_fired`，舊檔省略時視為空陣列，重開戰局即清空。這些演出資料由遊戲層管理，不會寫入核心快照或重播雜湊。重播一律略過對話。

### 試玩時如何判斷順序

讓主角移動到敵方陣師身旁並近戰攻擊。若移動後符合 `duel`，先播放交手對話再扣血。對手若剩 1–3 HP，且兩人相鄰，依範例陣列順序先播 `hp_low` 再播 `meet`。若對手直接陣亡，則略過這兩段，播放 `farewell` 後進入戰役結果。以上假設各段尚未播放，且本次未佔領指定水晶。

## 收藏冊與結局

[extended 範例](../tests/extended/campaign.json) 示範通過青蘆渡後取得石印，以及留下或遠行兩種結局。以下欄位皆可省略。

- 關卡的 `collectibles` 陣列列出首次過關獎勵；只靠劇情取得的收藏品放在 `collectibles.json`，見「劇情中解鎖」。每件填入 `creature`（全戰役唯一的陣獸 ID）、`name`、`description`（中英文）與 `image`（主題 UI 圖片名，不含副檔名）。收藏品與召喚清單分開設定。取得時會在選關畫面提示，點「收藏冊」可翻閱圖片、說明與取得關卡。獨立主題請在 `terms.json` 提供 `album` 按鈕文字。
- 最後一關可加入 `endings` 陣列。各選項提供唯一 `id`、中英文 `name` 和非空的 `lines`。全部通關後，選項會出現在通關畫面。選定時自動存檔並播放對話，讀回後可重看選定的結局。
- 每行對話可加 `"speaker_alias": {"zh":"渡船人","en":"Ferryman"}`，只替換該行和紀錄中的顯示名稱。立繪、場上演出及觸發條件仍使用 `speaker`。
- 每行對話可加 `"portrait": "worried"`（小寫英數字和底線，最多 32 字），換成這一行的表情立繪 `portraits/<speaker>_worried.png`，主角用自己的立繪名稱。嚮導讀 `<嚮導前綴>worried`，和它的 `calm`、`tip`、`warn` 放在一起。找不到圖時用平常的立繪，不會報錯。

## 劇情狀態：旗標、結果與分支

戰役可以記住事件的結果，例如誰投靠了誰、哪位將領戰死、哪一關打贏，再依這些狀態決定之後的劇情。狀態只存在戰役層，所有受影響的內容（關卡、對話、援軍、結局）都在開戰前決定好，戰鬥規則、重播和數值指紋都不受影響。沒有 `story.json`、也沒有用到 `requires` 和 `sets` 的戰役，行為和舊存檔都與以前相同。

**宣告旗標**：在主題根目錄放選用的 `story.json`。值可以是布林、整數或字串，型別以預設值為準。

```json
{"flags": {"guan_yu_with_cao": false, "zhang_fei_dead": false, "alliance": "none"}}
```

**條件（`requires`）**：

```json
{"flag": "zhang_fei_dead", "is": false}
{"outcome": "xuzhou", "is": "won"}
{"all": [ ... ]}   {"any": [ ... ]}   {"not": { ... }}
```

`outcome` 的值是 `won` 或 `lost`。打贏記錄 `won`；關卡設了 `on_defeat.continue` 時，打輸也算過關並記錄 `lost`，見下方「打輸也能推進」。

**效果（`sets`）**：`[{"flag": "guan_yu_with_cao", "to": true}]`，值的型別要和預設值相同。

效果在這些時點生效：
- **關卡第一次打贏時**：關卡的 `"on_win": {"sets": [...]}`，同時記錄這一關的結果為 `won`。
- **打輸但劇情繼續時**：關卡的 `on_defeat.sets`，同時記錄結果為 `lost`。
- **戰鬥中的對話**：`battle` 的每段對話可以加 `sets`。效果先暫存，打贏這一關時才寫入。中途重來、打輸或讀取開戰前的存檔重打時，暫存的效果都不算。
- **對話選項**：見下方「對話選項」。戰前的選擇和戰鬥中的對話一樣，打贏時才寫入；戰後的選擇立刻算數。
- **重玩已通關的關卡**只是重看劇情，不改變旗標和結果。

同一次通關裡的效果依發生順序寫入：關卡的 `on_win.sets`（打輸過關時是 `on_defeat.sets`）、戰前的選擇、戰鬥中的對話、戰後或敗戰後的選擇，後寫的蓋過先寫的。

條件可以用在：
- **關卡**：`"requires": {...}`。輪到某一關時條件不成立，這一關就被跳過，之後就算條件變成成立也不會再出現，劇情不會倒序。被跳過的關卡在選關畫面和還沒開放的關卡一樣，存檔欄位的進度也不把它算進總關卡數。
- **對話**：戰前、戰後、敗戰和敗戰後（`post_defeat`）的單行台詞，`battle` 的每段對話和其中的單行台詞都可以加 `requires`。過場腳本裡 `say` 到不成立的台詞時，這一句不顯示，其他演出照常。
- **第三方援軍**：地圖 `third_parties` 的每支隊伍可以加 `requires`，條件不成立的隊伍不會出場。
- **結局**：每個結局選項可以加 `requires`，只列出成立的選項。

多視角可以用連續幾關不同的 `player_master` 做出來，分陣營路線則用互斥的 `requires`。

**存檔**：`progress` 多了 `flags`（只存跟預設值不同的旗標）、`outcomes` 和 `skipped_ids`，存檔版本仍是 v1，舊存檔缺少這些欄位時視為預設值。存檔裡有 `story.json` 已經不再宣告、或型別改變的旗標時，載入會忽略它並發出警告。

**檢查**：啟動時和 `python3 tools/scenes.py --check` 都會擋下未宣告的旗標、型別不符的值、不存在的關卡 ID，以及格式錯誤的條件、效果和對話選項。

### 對話選項

戰前（`pre`）、戰後（`post`）、敗戰（`defeat`）和敗戰後劇情繼續（`post_defeat`）對話的單行台詞可以加 `choices`，讓玩家選一項，選項的 `sets` 改變旗標：

```json
{"speaker": "hero", "text": {"zh": "……", "en": "…"},
 "choices": [
   {"text": {"zh": "放他走", "en": "Let him go"}, "sets": [{"flag": "spared_guard", "to": true}]},
   {"text": {"zh": "交給衛兵", "en": "Hand him over"}, "sets": [{"flag": "spared_guard", "to": false}],
    "requires": {"flag": "met_captain", "is": true}}
 ]}
```

- 每個選項要有中英文 `text`，`sets` 可省略（只是回答，不改旗標）。
- 選項可以加 `requires`，條件不成立的選項不顯示。至少要有一個選項沒有 `requires`，確保永遠有選項可選。
- 台詞先完整顯示，選項列在對話框上方。可以用滑鼠點選，或用方向鍵、手把十字鍵移動，再按 Enter、空白鍵或手把確認鍵選定；數字鍵 1 到 9 直接選對應的選項。預設停在第一個選項，沒有時間限制。
- 略過、自動播放和快轉都會停在選項前等玩家選。過場裡按略過時，如果後面還有選項，會快速演到那一句停下；後面沒有選項才直接結束。
- 對話紀錄會在那句台詞下記下玩家選的選項。

**分支**：選擇後面的台詞照常用 `requires` 決定要不要說，選定後的台詞立刻看得到剛選的結果，例如「放他走」之後接一句 `"requires": {"flag": "spared_guard", "is": true}` 的道別。過場腳本裡被略過的台詞不顯示，其他演出照常，所以分支台詞前後的走位要兩條路線都說得通。

**生效時點**：
- **戰前的選擇**在這一關打贏時才寫入，和戰鬥中的對話一樣。打輸、重來或讀檔都會捨棄，重來時會重新看到戰前對話並重新選擇。開戰後的戰鬥對話已經看得到這個選擇。
- **戰後的選擇**立刻算數，因為這一關已經打贏，通關存檔裡就有。
- **敗戰對話的選擇**只影響這段敗戰對話接下來的台詞，不寫入存檔。關卡設了 `on_defeat.continue` 時，敗戰和 `post_defeat` 對話的選擇在劇情繼續時寫入，戰前的選擇也一樣算數。
- **重玩已通關的關卡**會照常顯示選項，接下來的台詞也跟著選擇走，但不改變存檔裡的旗標。

`battle` 對話不能有 `choices`，啟動檢查和 `tools/scenes.py --check` 會擋下；也會擋下空的選項列表、缺少文字、未宣告的旗標、型別不符的值，以及每個選項都有 `requires` 的情況。

### 打輸也能推進（`on_defeat`）

長坂坡這類照劇情會輸的仗，可以在關卡加選用的 `on_defeat`，打輸以後劇情照樣往下走。沒有這個欄位的關卡和以前一樣，打輸就回到敗戰畫面重打。

```json
{
  "id": "changban",
  "on_defeat": {
    "continue": true,
    "must_lose": true,
    "sets": [{"flag": "fled_south", "to": true}],
    "unlock_creatures": [],
    "collectibles": []
  }
}
```

- **`continue`**：打輸也算過關。這一關加進 `progress.cleared_ids`，結果記為 `lost`，寫入 `on_defeat.sets`、戰前的選擇和這場戰鬥裡播過的戰鬥對話效果，再照 `requires` 找下一關。輸了以後走哪條路線，一律用關卡和對話的 `requires` 判斷，例如 `{"outcome": "changban", "is": "lost"}`，沒有另外的 `next` 欄位。
- **敗戰後的台詞**：對話檔可以另外寫 `post_defeat`，在劇情繼續時播放，和「輸了要重來」的 `defeat` 分開。沒有 `post_defeat` 時改播 `defeat`。過場腳本也可以為 `post_defeat` 寫一段演出。台詞裡的 `requires` 已經看得到這次的 `lost` 和 `on_defeat.sets`。
- **獎勵**：打輸過關不會發放關卡本身的 `unlock_creatures` 和 `collectibles`，改發 `on_defeat` 裡的同名欄位，預設都是空的。要不要給、給什麼由關卡自己決定；想和打贏一樣，就把同樣的內容抄一份到 `on_defeat`。收藏冊只列出實際發到的收藏品。
- **選關畫面和收藏冊**不另外標示敗戰過關。需要標示的話，可以讀 `progress.outcomes`。
- **`must_lose`**（需要 `continue`）：劇情設定一定要輸的關卡。玩家就算打贏，也照打輸的劇情演出：播 `post_defeat`（沒有時播 `defeat`）、寫入 `on_defeat` 的效果和獎勵、結果記為 `lost`，關卡的 `on_win` 和 `post` 都不會用到。劇情和這一關實際的輸贏無關，但仍建議把這種關卡的難度調到不合理地高（例如 `opponent_adjustment` 設高、己方陣獸給少），讓玩家照劇情輸掉。

**敗戰畫面的選項**：

```json
"on_defeat": {"retry": true, "easier": {"opponent_adjustment": 8}}
```

- **`retry`**：敗戰畫面要不要提供「再戰」。一般關卡預設 `true`，和以前一樣；設了 `continue` 的關卡預設 `false`。
- **`easier`**：提供「降低難度再戰」，這次重打改用這裡的 `player_adjustment`、`opponent_adjustment`（0 到 39，至少寫一個，沒寫的一方照關卡原本的設定）。只用在按下這個按鈕的那一次挑戰，再按一般的「再戰」或回到選關就恢復原本難度。數值怎麼調、算不算「比較簡單」，由關卡自己決定，引擎不檢查。
- 設了 `continue` 的關卡，敗戰畫面另外有「繼續劇情」。如果 `retry` 和 `easier` 都沒有，打輸就不經過敗戰畫面，直接播敗戰後的台詞並推進。有其他選項時，先播 `defeat` 台詞再出現敗戰畫面，選「繼續劇情」才播 `post_defeat`；選「返回」則不推進，之後仍可從選關畫面重打。

**存檔**：`outcomes` 原本就能存 `lost`，存檔版本仍是 v1。舊存檔沒有 `outcomes` 時，已通關的關卡都當作打贏。

**檢查**：啟動時會擋下不是物件的 `on_defeat`、不認得的欄位、不是布林值的 `continue`/`must_lose`/`retry`、沒有 `continue` 卻寫了 `must_lose`、`sets`、`unlock_creatures` 或 `collectibles`，以及格式錯誤的效果、陣獸、收藏品和 `easier` 數值。`on_defeat.collectibles` 可以和同一關打贏的收藏品相同，但不能和其他關卡重複。`tools/scenes.py --check` 也會檢查 `on_defeat.sets` 和 `post_defeat` 對話。

### 劇情中解鎖（`unlocks`）

過場或對話進行到一半，可以因劇情需要解鎖陣獸或收藏品，例如某角色把陣獸或信物交給主角。在台詞（`pre`、`post`、`defeat`、`post_defeat`）、對話選項或 `battle` 對話的整段加上：

```json
{"speaker": "master_01", "text": {"zh": "這枚石印就交給你了。", "en": "Take this seal."},
 "unlocks": {"creatures": ["fire_1"], "collectibles": ["earth_7"], "notice": true}}
```

- `creatures` 是陣獸 ID，`collectibles` 是收藏品的 ID（也就是收藏品的 `creature` 欄位），至少要寫一個。
- **生效時點**：台詞在對話頁顯示或過場播到那一句時立刻寫入，戰前對話也一樣，不等打贏。用「略過」或過場的略過跳過的台詞照樣生效；`requires` 不成立而沒說出口的台詞不會發。選項在選定時生效。戰鬥對話在觸發時生效，新的陣獸從下一場戰鬥起出現在召喚清單。
- **不重複**：已經有的陣獸或收藏品不會再發，所以打輸重來、重玩已通關的關卡都不會重複取得。之後過關時，關卡本身已經拿到的收藏品也不會再算一次。
- **收藏品從哪來**：可以指名任何關卡 `collectibles`（或 `on_defeat.collectibles`）裡的收藏品，也可以在主題根目錄放選用的 `collectibles.json`，列出只靠劇情取得的收藏品，格式和關卡的 `collectibles` 相同，ID 不能和關卡的重複。收藏冊會把取得的關卡標在劇情收藏品上。
- **演出由主題決定**：引擎不加任何預設演出。要怎麼表現（例如「某角色給予主角」）就寫在台詞和過場裡。`theme.json` 的 `unlock_notice` 設為 `true` 時，那句台詞旁會顯示「解鎖・名稱」「收藏冊・名稱」；個別 `unlocks` 的 `notice` 可以覆蓋，預設不顯示。選項帶提示時，選完會停在那句台詞讓玩家看到提示。程式碼可以接 `Campaign` 的 `unlocked` 訊號，自己做演出。
- **過關後的彙整**和以前一樣，只列出過關獎勵。
- **存檔**：陣獸寫進 `progress.unlocked`；劇情取得的收藏品記在 `progress.collected`（收藏品 ID 對應取得的關卡 ID）。存檔版本仍是 v1，舊存檔沒有這欄時視為空；主題已經拿掉的收藏品在讀檔時略過並發出警告。

**檢查**：啟動時和 `tools/scenes.py --check` 都會擋下不是物件的 `unlocks`、不認得的欄位、未知或重複的 ID、空的解鎖和不是布林值的 `notice`；`battle` 對話的單行台詞不能帶 `unlocks`，請寫在整段上。

## 關卡 ID 與舊存檔

啟動時會檢查關卡 ID 是否唯一、角色與陣獸是否存在、文字與獎勵設定是否完整。發佈後請保留關卡與結局 ID。新版存檔用 `stage_id` 記錄選取的關卡，`progress.cleared_ids` 和 `progress.next_id` 記錄已完成與下一關，`progress.ending` 記錄結局。調整順序後會保留原先選擇，下一次過關再依新順序找第一個未完成的關卡。已通關存檔也能接著挑戰新增關卡。已記錄的 ID 不存在時拒絕載入。

只有索引的早期 v1 存檔會依目前順序轉換，無法推回先前的排序。建議在調整關卡順序前，先用新版引擎讀取並另存。
