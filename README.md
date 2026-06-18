# safe-push-skill

在執行 `git push` 前自動進行安全審查的 [Claude Code](https://docs.claude.com/en/docs/claude-code) skill，防止機密資訊、私鑰、硬編碼公網 IP、過時 README 或超大檔案意外推送到遠端儲存庫。

一旦機密（API key、私鑰、資料庫連線字串）進入公開儲存庫，即便立刻刪除也可能已被爬取服務記錄。這個 skill 的目的是把「事後補救」變成「事前阻止」。

## 功能

push 前依序執行六項檢查，任一項出現 ❌ 即停止並回報：

| # | 檢查項目 |
|---|---------|
| 1 | `.gitignore` 完整性（`.env`、`*.key`、`*.pem` 等高風險規則是否涵蓋） |
| 2 | `.env` / 私鑰 / 憑證是否被 git 追蹤或 staged |
| 3 | 程式碼與文件的機密字串掃描（API key、密碼、token、公網 IP…） |
| 4 | README 新鮮度（程式碼更新但文件落後時提醒） |
| 5 | 大型 / binary 檔案（>50MB 封鎖、>5MB 建議改用 Git LFS） |
| 6 | `.env` 與 `.env.example` 的 key 同步 |

狀態分級：✅ 通過　⚠️ 警告（告知風險後可繼續）　❌ 封鎖（修正後才能 push）。

私有網段 IP（`localhost`、`10.x`、`172.16–31.x`、`192.168.x`）與測試／範例檔（`test_*`、`*.spec.*`、`*.example`）中的假資料不會誤報，只有真正會對外洩漏的內容才攔截。

## 安裝

複製整個資料夾到 Claude Code 的 skills 目錄：

```bash
# macOS / Linux
cp -r safe-push-skill ~/.claude/skills/safe-push

# Windows (PowerShell)
Copy-Item -Recurse safe-push-skill "$env:USERPROFILE\.claude\skills\safe-push"
```

重啟 Claude Code 後即可載入。

### 或：讓 AI agent 幫你安裝

把下面這段直接複製貼給 Claude Code（或其他能操作檔案的 agent），它會自動完成安裝：

```text
請幫我安裝 safe-push 這個 Claude Code skill。
從 https://github.com/HoDZadkiel/safe-push-skill clone 或下載內容，
放到我的 Claude Code skills 目錄底下、資料夾命名為 safe-push
（~/.claude/skills/safe-push，Windows 為 %USERPROFILE%\.claude\skills\safe-push）。
資料夾名稱必須是 safe-push，需與 SKILL.md frontmatter 的 name 一致才會被載入。
完成後提醒我重啟 Claude Code 使其生效。
```

## 使用

安裝後，在 Claude Code 對話中提到 push 相關意圖即會自動觸發，例如：

> 幫我 push 到 github

skill 會跑完六項檢查、產出報告、等你確認後才執行 `git push`。

### 手動執行掃描腳本

腳本也可獨立使用（需 Bash 環境；Windows 可用 Git Bash）：

```bash
# 掃描 staged 變更（push 前標準用法）
bash scripts/check_secrets.sh --staged

# 掃描全部 tracked 檔案（首次推送或懷疑歷史遺留時）
bash scripts/check_secrets.sh --full

# 比對 .env 與 .env.example 的 key 同步狀態
bash scripts/check_env_sync.sh
```

退出碼：`0` = 無問題，`1` = 發現問題。

## 結構

```
safe-push-skill/
├── SKILL.md                      # skill 主流程定義
├── scripts/
│   ├── check_secrets.sh          # 機密字串掃描（staged / all / docs / full）
│   └── check_env_sync.sh         # .env ↔ .env.example key 同步
├── references/
│   ├── checklist.md              # 六項檢查的完整指令與判斷邏輯
│   └── secret-patterns.md        # 機密偵測 pattern 列表
└── assets/
    └── report-template.md        # 標準報告格式
```

## 授權

[MIT](LICENSE)
