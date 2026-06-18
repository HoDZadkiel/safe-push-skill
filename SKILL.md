---
name: safe-push
description: >
  在執行 git push 前進行完整安全審查，防止機密資訊、私鑰、硬編碼 IP、
  過時 README 或超大檔案意外推送至遠端儲存庫。
  當使用者說「push 到 github」「push 到 gitlab」「幫我 push」「上傳到 github」
  「git push」「推送到遠端」「push 這個專案」「幫我送出去」「push 上去」
  「我要推送」「推到 remote」「上傳程式碼」「提交到 github/gitlab」
  「把這個推上去」「送到遠端」時觸發。
  即使使用者沒有主動提到安全檢查，只要涉及 git push 操作就應使用此 skill。
---

## 為什麼需要 safe-push

一旦機密（API key、私鑰、資料庫連線字串）進入公開儲存庫，即便立刻刪除也可能被已爬取的服務記錄。
這個 skill 的目的是在推送前多一道防線，把「事後補救」變成「事前阻止」。

---

## 工作流程

### 步驟 1：確認推送目標

先確認：
- `git remote -v` — Remote URL（判斷是 GitHub / GitLab / 其他）
- `git branch --show-current` — 目前 branch
- `git status` — 是否有未 commit 的變更需要提醒

### 步驟 2：執行六項安全檢查

依序執行，**任何一項出現 ❌ 就立即停下來回報**，不繼續推進。
這樣設計是因為愈後面的問題成本愈高，前置攔截效率最好。

| # | 項目 | 參考 |
|---|------|------|
| 2a | .gitignore 完整性 | `references/checklist.md §1` |
| 2b | .env / 機密檔案未被追蹤 | `references/checklist.md §2` |
| 2c | 程式碼機密字串掃描 | `references/checklist.md §3` |
| 2d | README 新鮮度 | `references/checklist.md §4` |
| 2e | 大型檔案 / Binary | `references/checklist.md §5` |
| 2f | .env 與 .env.example 同步 | `references/checklist.md §6` |

#### 快速執行腳本

```bash
# 掃描 staged 變更中的機密字串（標準，每次 push 前必跑）
bash scripts/check_secrets.sh --staged

# 掃描全部 tracked 檔案（首次推送或懷疑有歷史問題時使用）
bash scripts/check_secrets.sh --full

# 比對 .env 與 .env.example 的 key 同步狀態
bash scripts/check_env_sync.sh
```

### 步驟 3：產出檢查報告

使用 `assets/report-template.md` 格式，每項標示狀態並列出具體問題（檔案路徑、行號、內容摘要）。

狀態說明：
- ✅ 通過
- ⚠️ 警告（有風險但非硬性封鎖，詢問使用者是否繼續）
- ❌ 封鎖（必須修正後才能 push）

### 步驟 4：等待確認

- 若有 ❌：說明問題並拒絕 push，引導使用者修正
- 若只有 ⚠️：列出風險，詢問「是否了解風險並確認繼續？」
- 若全 ✅：直接進入步驟 5

### 步驟 5：執行 push

```bash
git push
```

回報 push 結果（成功 / 失敗原因）。

---

## 邊界情況處理

**使用者說「強制 push」或「跳過檢查」**
告知具體風險（例如「您的 staged 內容包含 .env 檔」），確認後才執行。
安全是護欄，不是牆——使用者的最終決策權優先，但要讓他們帶著完整資訊做決定。

**只有 .env.example 沒有 .env**
這是正常狀態（CI 環境 / 剛 clone），跳過 env 同步檢查，記錄為 ✅。

**大型二進位檔（影片、資料集）**
建議改用 Git LFS，只警告不強制封鎖。

**首次推送新 repo**
建議額外執行 `--full` 全域掃描，確認歷史 commit 沒有遺留問題。

---

## 參考文件

- `references/checklist.md` — 六項檢查的完整指令與判斷邏輯
- `references/secret-patterns.md` — 機密字串偵測 pattern 完整列表
- `assets/report-template.md` — 標準報告格式
