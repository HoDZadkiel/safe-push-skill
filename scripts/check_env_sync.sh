#!/bin/bash
# 比對 .env 與 .env.example 的 key 是否同步
# 用法：bash check_env_sync.sh [env檔路徑 [example檔路徑]]
#
# 邏輯：
#   - .env 不存在                  → ✅  跳過（CI / 剛 clone）
#   - .env.example 不存在          → 自動從 .env 產生（值清空）
#   - .env 有但 .env.example 沒有  → ⚠️  自動補入缺少的 key
#   - .env.example 有但 .env 沒有  → ℹ️  提示（可能棄用）

ENV_FILE="${1:-.env}"
EXAMPLE_FILE="${2:-.env.example}"

# 沒有 .env 就跳過
if [ ! -f "$ENV_FILE" ]; then
  echo "ℹ️  找不到 $ENV_FILE，跳過 .env 同步檢查"
  exit 0
fi

# 提取 key（支援 KEY=、KEY =、export KEY=，跳過空行與 # 註解）
extract_keys() {
  grep -E '^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=' "$1" \
    | sed -E 's/^[[:space:]]*(export[[:space:]]+)?//' \
    | sed 's/[[:space:]]*=.*//' \
    | sort -u
}

# 從 .env 的一行產生 example 行（保留 # 說明，清空值）
to_example_line() {
  # KEY=value  →  KEY=
  # export KEY=value  →  export KEY=
  sed -E 's/^([[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=).*/\1/'
}

# ── .env.example 不存在：自動產生 ────────────────────────────────
if [ ! -f "$EXAMPLE_FILE" ]; then
  echo "⚠️  找不到 $EXAMPLE_FILE，自動從 $ENV_FILE 產生..."

  # 保留空行與 # 註解結構，僅清空值
  grep -E '^[[:space:]]*(#|$|export[[:space:]]+)?[A-Za-z_]' "$ENV_FILE" \
    | to_example_line > "$EXAMPLE_FILE"

  # 補上空行與純 # 行（保留原始排版）
  while IFS= read -r line; do
    if echo "$line" | grep -qE '^[[:space:]]*(#|$)'; then
      echo "$line"
    fi
  done < "$ENV_FILE" >> "$EXAMPLE_FILE"

  # 重新整理：以 .env 的順序為準，值清空
  awk '
    /^[[:space:]]*(#|$)/ { print; next }
    /^[[:space:]]*(export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=/ {
      sub(/=.*/, "="); print; next
    }
    { print }
  ' "$ENV_FILE" > "$EXAMPLE_FILE"

  echo "✅ 已產生 $EXAMPLE_FILE（共 $(extract_keys "$EXAMPLE_FILE" | wc -l | tr -d ' ') 個 key，值已清空）"
  echo "   請確認 $EXAMPLE_FILE 後將其加入 git commit"
  exit 0
fi

# ── .env.example 已存在：比對差異 ────────────────────────────────
ENV_KEYS=$(extract_keys "$ENV_FILE")
EXAMPLE_KEYS=$(extract_keys "$EXAMPLE_FILE")

MISSING_IN_EXAMPLE=$(comm -23 <(echo "$ENV_KEYS") <(echo "$EXAMPLE_KEYS"))
EXTRA_IN_EXAMPLE=$(comm -13 <(echo "$ENV_KEYS") <(echo "$EXAMPLE_KEYS"))

FOUND=0

if [ -n "$MISSING_IN_EXAMPLE" ]; then
  echo "⚠️  [警告]  以下 key 存在於 $ENV_FILE 但未出現在 $EXAMPLE_FILE，自動補入..."
  echo "$MISSING_IN_EXAMPLE" | sed 's/^/    /'

  # 追加缺少的 key（值清空）
  echo "" >> "$EXAMPLE_FILE"
  echo "# --- auto-synced from $ENV_FILE ---" >> "$EXAMPLE_FILE"
  while IFS= read -r key; do
    echo "${key}=" >> "$EXAMPLE_FILE"
  done <<< "$MISSING_IN_EXAMPLE"

  echo "   已自動補入 $EXAMPLE_FILE，請確認後加入 git commit"
  FOUND=$((FOUND + 1))
fi

if [ -n "$EXTRA_IN_EXAMPLE" ]; then
  echo "ℹ️  以下 key 存在於 $EXAMPLE_FILE 但未出現在 $ENV_FILE（可能已棄用）："
  echo "$EXTRA_IN_EXAMPLE" | sed 's/^/    /'
fi

if [ "$FOUND" -eq 0 ]; then
  echo "✅ $ENV_FILE 與 $EXAMPLE_FILE 的 key 已同步"
  exit 0
else
  exit 0  # 自動修正後視為通過，不封鎖 push
fi
