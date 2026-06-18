# 機密字串偵測 Pattern

用於 §3 程式碼掃描，以正規表達式比對 git diff 或全域 grep 輸出。

---

## ❌ 高風險（硬性封鎖）

| 類型 | Pattern | 說明 |
|------|---------|------|
| Private Key block | `-----BEGIN (RSA\|EC\|OPENSSH\|PGP) PRIVATE KEY` | SSH / TLS 私鑰 |
| AWS Access Key | `AKIA[0-9A-Z]{16}` | AWS IAM Access Key ID |
| AWS Secret Key | `aws_secret_access_key\s*=\s*["']?[A-Za-z0-9/+=]{40}` | AWS Secret |
| GitHub Token | `ghp_[A-Za-z0-9]{36}` | GitHub PAT |
| GitHub App Token | `ghs_[A-Za-z0-9]{36}` | GitHub App token |
| GitLab Token | `glpat-[A-Za-z0-9\-]{20}` | GitLab PAT |
| Stripe Key | `sk_live_[0-9a-zA-Z]{24}` | Stripe Secret Key |
| Hardcoded password | `(?i)(password\|passwd\|pwd)\s*=\s*["'][^"']{4,}["']` | 直接賦值的密碼 |
| DB Connection String | `(postgresql\|mysql\|mongodb)://[^:]+:[^@]+@` | 含密碼的連線字串 |
| Django SECRET_KEY | `SECRET_KEY\s*=\s*["'][^"']{20,}["']` | Django 設定檔中的真實 key |
| JWT Secret | `(?i)jwt_secret\s*=\s*["'][^"']{8,}["']` | JWT 簽名金鑰 |

---

## ⚠️ 中風險（警告，詢問確認）

| 類型 | Pattern | 說明 |
|------|---------|------|
| API Key 變數名 | `(?i)(api_key\|apikey\|api_secret)\s*=\s*["'][^"']{8,}["']` | 通用 API key |
| Token 變數名 | `(?i)(token\|access_token\|refresh_token)\s*=\s*["'][^"']{16,}["']` | 通用 token |
| Basic Auth in URL | `https?://[^:]+:[^@]+@` | URL 內嵌帳密 |
| Base64 長字串 | `["'][A-Za-z0-9+/]{60,}={0,2}["']` | 可能是 encoded secret |
| **Hardcoded IP（任意）** | `\b([0-9]{1,3}\.){3}[0-9]{1,3}\b` | 公私有 IP 皆警告，含外部 IP |
| **IP:PORT 組合** | `\b([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]{2,5}\b` | 硬編碼的主機位址 |
| **os.getenv 含 IP 預設值** | `os\.getenv\([^,]+,\s*["'][0-9]{1,3}\.[0-9]{1,3}…["']\)` | 環境變數 fallback 為真實 IP |
| **os.getenv 含非標準 PORT** | `os\.getenv\([^,]+,\s*["'][0-9]{4,5}["']\)` | 環境變數 fallback 為非標準 port |

> 粗體為本次新增項目，原版本遺漏。

---

## ✅ 安全（不需警告）

- `.env.example` 中的 placeholder（值為 `your_key_here`、`xxx`、`changeme`、空字串）
- `# TODO` 或 `# FIXME` 備註中的假值
- 測試／範例檔（`test_*`、`*_test.*`、`*.test.*`、`*.spec.*`、`*.example`）中的假資料 — diff 與全域掃描皆自動排除
- 私有網段 IP（`localhost`、`127.x`、`10.x`、`192.168.x`、`172.16–31.x`、`0.0.0.0`）— 無對外洩漏風險，程式碼與文件掃描皆自動排除；僅公網 IP 會警告

---

## 掃描模式

```bash
# staged 變更（push 前標準用法）
bash scripts/check_secrets.sh --staged

# 最新 commit diff
bash scripts/check_secrets.sh --all

# 全部 tracked 檔案（偵測歷史硬編碼）
bash scripts/check_secrets.sh --full
```

> **推薦工具**：若專案長期需要此檢查，建議安裝 `gitleaks` 或 `detect-secrets` 作為 pre-commit hook。
