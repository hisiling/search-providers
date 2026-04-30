#!/bin/bash
# check_allowlist.sh — 沙箱可达性 preflight 检查
#
# 用法: bash check_allowlist.sh <domain>
#   <domain> 必须是纯 domain（无 scheme、无 path），调用方负责从 URL 提取
#   例: arxiv.org / en.wikipedia.org / api.github.com
#
# 输出 (stdout, 单行):
#   "whitelist"            — domain 在 sandbox-allowlist.md
#   "blacklist"            — domain 在 sandbox-egress-limits.md 黑名单
#   "unlisted"             — 两个清单都没匹配（默认保守，不试直连）
#   "error: <reason>"      — 数据文件丢失 / 参数缺失 / 其他
#
# Exit code:
#   0 — whitelist / blacklist / unlisted
#   1 — error
#
# 实现说明:
#   - 输入做 lowercase 规范化
#   - allowlist 行格式: 第一列纯 domain（可带 *. 前缀），后跟 `#` 注释
#   - blacklist 来自 sandbox-egress-limits.md 的表格行 `| ... |`，提 backtick 包裹的 pattern
#   - 匹配语义:
#       * `*.foo.com`  → 匹配 *.foo.com 的所有子域（不含 foo.com 本身）
#       * `foo.com`    → 仅精确匹配 foo.com
#       * `*foo.com/*` (黑名单格式) → 匹配 *.foo.com 全家族（含 foo.com 自己）
#   - 防子串误命中（grep 用 word-boundary）

set -uo pipefail

# ---------- 参数检查 ----------
if [ $# -lt 1 ] || [ -z "${1:-}" ]; then
    echo "error: missing domain argument. usage: check_allowlist.sh <domain>"
    exit 1
fi

DOMAIN="$(echo "$1" | tr '[:upper:]' '[:lower:]' | tr -d ' ')"

# 基本格式校验：不能有 scheme / path / port
if echo "$DOMAIN" | grep -qE '://|/|:'; then
    echo "error: argument must be pure domain (no scheme/path/port). got: $DOMAIN"
    exit 1
fi

# ---------- 数据文件路径 ----------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALLOWLIST="$SCRIPT_DIR/../references/sandbox-allowlist.md"
BLOCKLIST="$SCRIPT_DIR/../references/sandbox-egress-limits.md"

if [ ! -f "$ALLOWLIST" ]; then
    echo "error: allowlist file not found: $ALLOWLIST"
    exit 1
fi
if [ ! -f "$BLOCKLIST" ]; then
    echo "error: blocklist file not found: $BLOCKLIST"
    exit 1
fi

# ---------- 匹配函数 ----------
# match_pattern <pattern> <domain> → exit 0 if match
match_pattern() {
    local pattern="$1"
    local domain="$2"

    # 去除 pattern 末尾的 /* 之类的 path 部分（黑名单格式）
    pattern="${pattern%%/\*}"
    pattern="${pattern%%/}"

    if [[ "$pattern" == \*.* ]]; then
        # *.foo.com 形式：匹配任何 *.foo.com 子域 + foo.com 自身（v3.9 黑名单语义统一）
        local base="${pattern#\*.}"
        if [ "$domain" = "$base" ] || [[ "$domain" == *.${base} ]]; then
            return 0
        fi
    else
        # 精确匹配 + www. 等价（站点 apex 和 www 实务上等同）
        if [ "$domain" = "$pattern" ] || [ "$domain" = "www.$pattern" ] || [ "www.$domain" = "$pattern" ]; then
            return 0
        fi
    fi
    return 1
}

# ---------- 检查 allowlist ----------
# 数据行格式: domain   # comment  [date]
# 跳过 # 开头的注释行和空行
while IFS= read -r line; do
    # 跳过注释和空行
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ -z "${line// }" ]] && continue

    # 提取第一个 token（domain pattern），允许行内有 # 注释
    pattern="$(echo "$line" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')"
    [ -z "$pattern" ] && continue

    if match_pattern "$pattern" "$DOMAIN"; then
        echo "whitelist"
        exit 0
    fi
done < "$ALLOWLIST"

# ---------- 检查 blacklist ----------
# 黑名单数据从 sandbox-egress-limits.md 表格行抽取
# 格式: | `pattern` | ... | egress |
# 提取所有反引号包裹的 pattern,用 mapfile 装进 array(避免 while-pipe subshell 问题)
mapfile -t PATTERNS < <(grep -oE '`[^`]+`' "$BLOCKLIST" | tr -d '`')
for pattern in "${PATTERNS[@]}"; do
    pattern="$(echo "$pattern" | tr '[:upper:]' '[:lower:]' | tr -d ' ')"
    # 跳过明显不是域名的（含 :8000 端口、空格等）
    if echo "$pattern" | grep -qE '[: ]'; then continue; fi
    # 跳过过短的（避免误匹配）
    if [ "${#pattern}" -lt 4 ]; then continue; fi
    if match_pattern "$pattern" "$DOMAIN"; then
        echo "blacklist"
        exit 0
    fi
done

# ---------- 都没匹配 ----------
echo "unlisted"
exit 0
