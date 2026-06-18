# Safe-Push 完整檢查清單

每項指令可直接在 repo 根目錄執行。

---

## §1 .gitignore 完整性

確認常見高風險項目都已涵蓋：

```bash
cat .gitignore 2>/dev/null || echo "(無 .gitignore)"
```

**必須存在的規則（❌ 缺少即封鎖）：**
- `.env`
- `.env.*`（如 `.env.local`, `.env.production`）
- `*.key`, `*.pem`, `*.p12`, `*.pfx`

**建議存在的規則（⚠️ 缺少為警告）：**
- `__pycache__/`, `*.pyc`
- `.DS_Store`
- `node_modules/`
- `*.log`
- `*.sqlite3`（本地開發資料庫）
- `.venv/`, `venv/`, `env/`
- `dist/`, `build/`

---

## §2 .env / 機密檔案未被追蹤

確認機密檔案沒有被 git 追蹤：

```bash
git ls-files | grep -E '\.env($|\.|/)'
git ls-files | grep -E '\.(key|pem|p12|pfx|crt|cer|jks|keystore)$'
git diff --cached --name-only | grep -E '\.env|\.key|\.pem|\.p12'
```

**❌ 硬性封鎖**：任何 `.env`（非 `.env.example`）、私鑰、憑證被追蹤或 staged

---

## §3 程式碼內容掃描（機密字串偵測）

### 標準掃描（每次 push 前執行）

對 staged 的變更執行 pattern 掃描：

```bash
bash scripts/check_secrets.sh --staged
```

**❌ 硬性封鎖**：高風險 pattern（API key、hardcoded password、private key block）
**⚠️ 警告**：中風險 pattern，包含：
- 任意四段 IP（含公有 IP，如 `219.80.250.102`）
- IP:PORT 組合
- `os.getenv("VAR", "真實IP或PORT")` 的預設值

### 全域掃描（偵測歷史硬編碼，建議定期或首次推送時執行）

掃描全部 tracked 檔案，而非只看 diff：

```bash
bash scripts/check_secrets.sh --full
```

> 若發現 `os.getenv("MQTT_BROKER", "219.x.x.x")` 這類寫法，應改用 `.env` 管理預設值，
> 或在 `.env.example` 提供空白 placeholder，避免真實 IP 進入版本控制。

**偵測 pattern 完整列表**：見 `secret-patterns.md`

---

## §4 README 新鮮度

確認 README 有隨程式碼一起更新：

```bash
git log --oneline -10 --name-only
git log --oneline --follow README.md | head -3
git log --oneline -- '*.py' '*.js' '*.ts' | head -3
```

**判斷邏輯：**
- 若最近 5 個 commits 都有程式碼變更，但 README 上次更新超過 10 個 commits 前 → **⚠️ 警告**
- 詢問：「README 是否需要更新部署方式、環境變數、API 路由等說明？」

---

## §5 大型檔案 / Binary 檔案

```bash
git diff --cached --name-only | xargs -I{} du -sh {} 2>/dev/null | awk -F'\t' '$1 ~ /[0-9]+M/ {print}'
git ls-files | xargs -I{} du -sh {} 2>/dev/null | sort -rh | head -20
```

**❌ 硬性封鎖**：單檔超過 50MB（GitHub 硬限制）
**⚠️ 警告**：單檔超過 5MB（建議改用 Git LFS）

---

## §6 .env 與 .env.example 同步

確認 `.env` 中新增的變數都有同步更新到 `.env.example`：

```bash
bash scripts/check_env_sync.sh
```

**判斷邏輯：**

| 情況 | 結果 |
|------|------|
| `.env.example` 不存在 | ⚠️ 自動從 `.env` 產生，值清空 |
| `.env` 有、`.env.example` 沒有該 key | ⚠️ 自動補入缺少的 key（值清空） |
| `.env.example` 有、`.env` 沒有 | ℹ️ 提示 — example 有棄用的 key |
| `.env` 不存在 | ✅ 跳過 — 正常（CI / 剛 clone） |

> 自動補入後腳本仍視為通過（不封鎖 push），但會提示「請確認後加入 git commit」。

**正確的 `.env.example` 範例：**
```bash
# MQTT Broker
MQTT_BROKER=
MQTT_PORT=

# Redis
REDIS_HOST=localhost
REDIS_PORT=6379
REDIS_TTL=60
```

> 值可以保留無害的預設值（如 `localhost`、`6379`），但真實 IP、token、密碼必須留空或以說明替代。
