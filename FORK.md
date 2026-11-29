# 這個 fork 改了什麼（royalskynet/agentpet）

上游：ntd4996/agentpet。本 fork 把右鍵 HUD 的代幣消耗/費用顯示換成 Mac 記憶體＋磁碟健康可视化，並加上 OpenCode Go 額度條。clawd-bot 造型、照顧/成就/XP 系統不動。

## 平台支援

**MAC HEALTH（記憶體/磁碟額度條與清理面板）僅支援 macOS。** 功能依賴 macOS 端 daemon `resource_guard.py`（讀寫 `~/.resource-guard/status.json`、白名單清理在 Python 端執行），Windows（Tauri）版不含此功能、無對應模組。Windows 版維持上游行為（代幣消耗/費用額度條）。若未來要支援 Windows，方向是先做唯讀的記憶體/磁碟用量顯示，清理白名單另行評估。

## 功能差異

1. **MAC HEALTH 區塊**（右鍵 HUD）：記憶體（free%＋swap）與磁碟（可用 GB）兩條紅黃綠額度條；點健康列先浮出小清理按鈕，再開對應面板。記憶體清理列出可關閉的大型 App 與可重啟的白名單背景服務（預設不勾）；磁碟清理保留輕/重/極端三档方案，hover 可預覽內容，勾選後批次執行。資料與執行全部來自搭配 daemon `resource_guard.py`（ether-projects monorepo，每 60 秒寫 `~/.resource-guard/status.json`）；本 app 只讀快照、把勾選的 id 傳回 `resource_guard.py --apply --ids`，白名單與執行永遠在 Python 端，Swift 繞不過。
2. **選單列圖示圓點**：紅/黃/綠小圓點常駐，不點開就知道 Mac 健康狀態；popover 加兩行精簡健康條。
3. **OpenCode Go quota**：NativeUsageProbe 第三個 provider，打 `opencode.ai/zen/go/v1/usage`（rolling 5h/weekly/monthly 三窗），用 `~/.local/share/opencode/auth.json` 的 opencode-go key。原有 Claude／Codex probe 不變。HUD 折疊上限 2→3。
4. **HUD 移除四格統計**：Today/Streak/Lifetime/Sessions 不再佔 HUD（本來就在 Care tab）；Burn 7 days＋Est. cost 從 HUD 移進 Care tab「Token burn」。

## 防止被上游覆蓋

- **Sparkle 已拔除**：`scripts/AppInfo.plist` 刪掉 `SUFeedURL`、`SUEnableAutomaticChecks` 改 false。沒有 feed 的 Sparkle 是死的，上游發新版不會自動蓋掉本 fork。要恢復：把 feed 加回去重建即可。
- 上游更新只能手動 merge：`git remote add upstream …` 後挑著合。改動刻意集中——新程式全在 `Sources/App/ResourceHealth/`（5 個新檔）＋`ResourceStatusTests.swift`，上游檔只動 5 處小錨點（PetStatsView、CareTabView、MenuBarContentView、StatusBarController、AgentPetApp、NativeUsageProbe），merge 衝突極少。

## 本機建置（無 Xcode、CLT-only 機器）

`swift build -c release`（單架構 arm64；`--arch` universal 會因缺 xcbuild 失敗）→ 照 `scripts/build-app.sh` 手工組裝（copy binary/Info.plist/Sparkle.framework、install_name_tool 加 rpath、ad-hoc codesign）→ ditto 覆蓋 `~/Applications/AgentPet.app` → `open` 重啟。`swift test` 在本機跑不了（CLT 無 XCTest），契約測試用 swiftc 獨立 harness，完整測試靠 CI（macos-15）。

搭配 daemon 安裝：ether-projects monorepo `mac-resource-guard/install.sh`（user launchd，無需 admin）。
