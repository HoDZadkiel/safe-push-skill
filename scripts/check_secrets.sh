#!/bin/bash
# 掃描 staged / 最新 commit / 全部 tracked 檔案是否含機密字串
# 用法：bash check_secrets.sh [--staged | --all | --docs | --full]
#
# 退出碼：0 = 無問題，1 = 發現問題

MODE="${1:---staged}"
FOUND=0
HIGH_FOUND=0

# 私有 IP 排除 pattern（這些不需要警告，不構成洩漏風險）
PRIV_EXCL='localhost|127\.[0-9]|0\.0\.0\.0|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|192\.168\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}|x\.x\.x\.x|<ip>|\[ip\]|your.?ip|example\.com'

# 測試檔與範例檔的假資料不視為機密（與 --full 模式既有的 test_ 排除一致）
# diff 模式無法逐行取得檔名，故改用 git pathspec 從來源排除這些檔案
EXCLUDE_PATHS=(':(exclude)*test_*' ':(exclude)*_test.*' ':(exclude)*.test.*' ':(exclude)*.spec.*' ':(exclude)*.example')

# ── 輸出函式 ─────────────────────────────────────────────────────────────────

print_match() {
  local level="$1" label="$2" matches="$3"
  if [ "$level" = "HIGH" ]; then
    echo "  ❌ [高風險] $label"
    HIGH_FOUND=$((HIGH_FOUND + 1))
  else
    echo "  ⚠️  [警告]  $label"
  fi
  echo "$matches" | head -5 | sed 's/^/      /'
  FOUND=$((FOUND + 1))
}

# ── 差異掃描（--staged / --all 模式）────────────────────────────────────────

check_code_diff() {
  local label="$1" pattern="$2" level="$3" exclude="$4"
  local matches
  matches=$(echo "$DIFF" | grep -E -- "$pattern" | grep "^+" | grep -v "^+++")
  [ -n "$exclude" ] && matches=$(echo "$matches" | grep -vE "$exclude")
  [ -z "$matches" ] && return
  print_match "$level" "$label" "$matches"
}

check_doc_diff() {
  local label="$1" pattern="$2" level="$3"
  local matches
  matches=$(echo "$DOC_DIFF" | grep -E -- "$pattern" | grep "^+" | grep -v "^+++" \
            | grep -vE "$PRIV_EXCL")
  [ -z "$matches" ] && return
  print_match "$level" "$label" "$matches"
}

# ── 全域掃描（--full / --docs 模式）─────────────────────────────────────────

check_code_full() {
  local label="$1" pattern="$2" level="$3" exclude="$4"
  local matches
  matches=$(git ls-files | xargs grep -InE -- "$pattern" 2>/dev/null \
    | grep -vE "test_|\.example|#\s*(TODO|FIXME)|changeme|your_key|xxx|placeholder|localhost|127\.0\.0\.1")
  [ -n "$exclude" ] && matches=$(echo "$matches" | grep -vE "$exclude")
  [ -z "$matches" ] && return
  print_match "$level" "$label" "$matches"
}

check_doc_full() {
  local label="$1" pattern="$2" level="$3"
  local matches
  matches=$(git ls-files | grep -iE '\.(md|txt|rst|yml|yaml|toml|cfg|ini|html|htm|conf|properties)$' \
    | xargs grep -InE -- "$pattern" 2>/dev/null \
    | grep -vE "\.example|changeme|your_key|xxx|placeholder|0\.0\.0\.0" \
    | grep -vE "$PRIV_EXCL")
  [ -z "$matches" ] && return
  print_match "$level" "$label" "$matches"
}

# ── 多行上下文掃描（Python3）─────────────────────────────────────────────────
# 偵測「密碼/credential 標題」後 5 行內出現的裸憑證值
# 可吃 git diff 文字或純檔案文字，兩者均相容

check_credential_context() {
  local text="$1"
  local tmpfile matches
  tmpfile=$(mktemp)
  printf '%s\n' "$text" > "$tmpfile"
  matches=$(python3 - "$tmpfile" 2>/dev/null <<'PYEOF'
import sys, re

path = sys.argv[1]
with open(path, encoding='utf-8', errors='replace') as f:
    lines = f.readlines()

# 密碼標題關鍵字（中英文）
heading = re.compile(
    r'(密碼|帳密|帳號密碼|臨時密碼|password|passwd|credential|secret|api.?key)',
    re.I
)
# 裸值特徵：@ / ! / # 開頭接英數，或純英數 8+ 字元帶特殊符號
bare_val = re.compile(
    r'^[@!#\$%^&*][A-Za-z0-9!@#\$%^&*\-_]{4,}'
    r'|^[A-Za-z0-9]{6,}[!@#\$%^&*\-_][A-Za-z0-9!@#\$%^&*\-_]{2,}'
)

results = []
for i, raw_line in enumerate(lines):
    clean = re.sub(r'^[+\-] ?', '', raw_line).rstrip()
    if heading.search(clean):
        for j in range(i + 1, min(i + 6, len(lines))):
            wclean = re.sub(r'^[+\-] ?', '', lines[j]).strip()
            if bare_val.match(wclean):
                results.append(f'      line ~{j+1}: {wclean[:80]}')

for r in results:
    print(r)
PYEOF
  )
  rm -f "$tmpfile"
  [ -z "$matches" ] && return
  echo "  ❌ [高風險] 密碼標題後接裸值（多行偵測）"
  echo "$matches" | head -5
  HIGH_FOUND=$((HIGH_FOUND + 1))
  FOUND=$((FOUND + 1))
}

# ── 檢查規則集 ───────────────────────────────────────────────────────────────

run_code_checks() {
  local fn="$1"
  $fn "Private Key Block"           '-----BEGIN (RSA|EC|OPENSSH|PGP) PRIVATE KEY'                                              HIGH
  $fn "AWS Access Key ID"           'AKIA[0-9A-Z]{16}'                                                                         HIGH
  $fn "GitHub Token (ghp_)"        'ghp_[A-Za-z0-9]{36}'                                                                      HIGH
  $fn "GitHub App Token (ghs_)"    'ghs_[A-Za-z0-9]{36}'                                                                      HIGH
  $fn "GitLab PAT"                 'glpat-[A-Za-z0-9\-]{20}'                                                                  HIGH
  $fn "Stripe Secret Key"          'sk_live_[0-9a-zA-Z]{24}'                                                                  HIGH
  $fn "Hardcoded password"         '(password|passwd|pwd)\s*=\s*["'"'"'][^"'"'"']{4,}["'"'"']'                                HIGH
  $fn "DB connection w/ password"  '(postgresql|mysql|mongodb)://[^:]+:[^@]+@'                                                HIGH
  $fn "Django SECRET_KEY"          'SECRET_KEY\s*=\s*["'"'"'][^"'"'"']{20,}["'"'"']'                                         HIGH
  $fn "JWT Secret"                 'jwt_secret\s*=\s*["'"'"'][^"'"'"']{8,}["'"'"']'                                          HIGH
  $fn "API Key variable"           '(api_key|apikey|api_secret)\s*=\s*["'"'"'][^"'"'"']{8,}["'"'"']'                          MED
  $fn "Token variable"             '(token|access_token|refresh_token)\s*=\s*["'"'"'][^"'"'"']{16,}["'"'"']'                  MED
  $fn "Basic Auth in URL"          'https?://[^/:@\s]+:[^/@\s]+@[^/\s]'                                                       MED
  $fn "Hardcoded IP"               '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b'                                                         MED "$PRIV_EXCL"
  $fn "IP:PORT 組合"               '\b([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]{2,5}\b'                                             MED "$PRIV_EXCL"
  $fn "os.getenv 含 IP 預設值"      'os\.getenv\([^,]+,\s*["'"'"'][0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}["'"'"']\)' MED "$PRIV_EXCL"
  $fn "os.getenv 含非標準 PORT"     'os\.getenv\([^,]+,\s*["'"'"'][0-9]{4,5}["'"'"']\)'                                      MED
  $fn "Base64 長字串"               '["'"'"'][A-Za-z0-9+/]{60,}={0,2}["'"'"']'                                               MED
}

run_doc_checks() {
  local fn="$1"
  # ── 高風險 ──────────────────────────────────────────────────────────────────
  $fn "文件含公網 IP"               '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b'                                                        HIGH
  $fn "文件含 IP:PORT"              '\b([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]{2,5}\b'                                             HIGH
  # 閾值從 {12,} 降至 {6,}，新增中文關鍵字與中文冒號
  $fn "文件含密碼/憑證字串"         '(token|api_key|secret|password|passwd|密碼|帳密|憑證|credential)\s*[:：=]\s*\S{6,}'      HIGH
  $fn "文件含已知 Token 前綴"       '(AKIA|ghp_|ghs_|glpat-)[A-Za-z0-9_\-]{16,}'                                             HIGH
  # 網域帳號格式 DOMAIN\User（如 Tymetro\T01479）
  # 要求 domain 部分至少 5 個字母（排除 regex 描述文件裡的 key\s、pwd\s 等短序列）
  $fn "文件含 Domain\\User 帳號"    '[A-Za-z][A-Za-z]{4,}\\[A-Za-z0-9]{2,}'                                                  HIGH
  # ── 警告 ────────────────────────────────────────────────────────────────────
  # 內部主機名（.local / .internal / .corp / .intranet）
  $fn "文件含內部主機名"            '[a-zA-Z0-9\-]+(\.local|\.internal|\.corp|\.intranet)\b'                                  MED
  $fn "文件含連線字串"              '(postgresql|mysql|mongodb|redis)://[^\s]+'                                               MED
}

# ── 主流程 ───────────────────────────────────────────────────────────────────

case "$MODE" in
  --staged)
    DIFF=$(git diff --cached -- . "${EXCLUDE_PATHS[@]}")
    DOC_DIFF=$(git diff --cached -- \
      '*.md' '*.txt' '*.rst' '*.yml' '*.yaml' '*.toml' \
      '*.cfg' '*.ini' '*.html' '*.htm' '*.conf' '*.properties' 2>/dev/null)
    if [ -z "$DIFF" ] && [ -z "$DOC_DIFF" ]; then
      echo "✅ 沒有 staged 內容可掃描"
      exit 0
    fi
    echo "=== 機密掃描（staged 變更）==="
    echo ""
    echo "── 程式碼檔案 ──────────────────────────────────"
    run_code_checks check_code_diff
    echo ""
    echo "── 文件類型檔案 (.md / .yml / .txt …) ─────────"
    if [ -n "$DOC_DIFF" ]; then
      run_doc_checks check_doc_diff
      check_credential_context "$DOC_DIFF"
    else
      echo "  （無文件類型變更）"
    fi
    ;;

  --all)
    DIFF=$(git diff HEAD~1 HEAD -- . "${EXCLUDE_PATHS[@]}" 2>/dev/null \
      || git diff HEAD -- . "${EXCLUDE_PATHS[@]}")
    DOC_DIFF=$(git diff HEAD~1 HEAD -- \
      '*.md' '*.txt' '*.rst' '*.yml' '*.yaml' '*.toml' \
      '*.cfg' '*.ini' '*.html' '*.htm' '*.conf' '*.properties' 2>/dev/null \
      || git diff HEAD -- \
      '*.md' '*.txt' '*.rst' '*.yml' '*.yaml' '*.toml' \
      '*.cfg' '*.ini' '*.html' '*.htm' '*.conf' '*.properties' 2>/dev/null)
    if [ -z "$DIFF" ] && [ -z "$DOC_DIFF" ]; then
      echo "✅ 沒有 diff 內容可掃描"
      exit 0
    fi
    echo "=== 機密掃描（最新 commit diff）==="
    echo ""
    echo "── 程式碼檔案 ──────────────────────────────────"
    run_code_checks check_code_diff
    echo ""
    echo "── 文件類型檔案 ────────────────────────────────"
    if [ -n "$DOC_DIFF" ]; then
      run_doc_checks check_doc_diff
      check_credential_context "$DOC_DIFF"
    else
      echo "  （無文件類型變更）"
    fi
    ;;

  --docs)
    echo "=== 文件掃描（全部 tracked 文件類型）==="
    run_doc_checks check_doc_full
    while read -r f; do
      check_credential_context "$(cat "$f" 2>/dev/null)"
    done < <(git ls-files | grep -iE '\.(md|txt|rst|yml|yaml|toml|cfg|ini|html|htm|conf|properties)$')
    ;;

  --full)
    echo "=== 機密掃描（全部 tracked 檔案）==="
    echo ""
    echo "── 程式碼檔案 ──────────────────────────────────"
    run_code_checks check_code_full
    echo ""
    echo "── 文件類型檔案 (.md / .yml / .txt …) ─────────"
    run_doc_checks check_doc_full
    while read -r f; do
      check_credential_context "$(cat "$f" 2>/dev/null)"
    done < <(git ls-files | grep -iE '\.(md|txt|rst|yml|yaml|toml|cfg|ini|html|htm|conf|properties)$')
    ;;

  *)
    echo "用法：bash check_secrets.sh [--staged | --all | --docs | --full]"
    echo ""
    echo "  --staged  掃描 git staged 的變更（程式碼 + 文件，預設）"
    echo "  --all     掃描最新一個 commit 的 diff"
    echo "  --docs    掃描全部 tracked 文件類型"
    echo "  --full    掃描全部 tracked 檔案（含歷史硬編碼）"
    exit 1
    ;;
esac

echo ""
if [ "$FOUND" -eq 0 ]; then
  echo "✅ 未發現已知機密 pattern"
  exit 0
elif [ "$HIGH_FOUND" -gt 0 ]; then
  echo "共發現 $FOUND 項問題（其中 $HIGH_FOUND 項為高風險 ❌），推送前必須修正"
  exit 1
else
  echo "共發現 $FOUND 項警告 ⚠️，請確認後決定是否繼續 push"
  exit 1
fi
