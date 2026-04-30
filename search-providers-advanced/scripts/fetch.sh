#!/bin/bash
# fetch.sh — 沙箱内直连 wrapper(GET only)
#
# 用法:
#   bash fetch.sh <category> <url> <max_length> <retries> <follow_redirect>
#
# 参数:
#   category         — text | binary | json
#                       text: HTML/纯文本，输出到 stdout
#                       binary: PDF/图片/二进制流，存 /tmp/fetch_<ts>_<hash>.bin，stdout 返路径
#                       json: JSON 响应，pretty print 到 stdout
#   url              — 完整 URL（带 scheme）
#   max_length       — 输出最大字符数（text/json 截断）；binary 忽略
#                       0 = 不限
#   retries          — 业务级重试次数（针对非 503 错误，整数 N 上限）
#                       0 = 不重试
#   follow_redirect  — yes | no
#
# 沙箱级 503 DNS cache retry 内置（5 次有限上限 ~22s），不受用户参数影响。
#
# 能力边界（来自 SKILL.md，仅 GET + 503 retry）:
#   POST / cookie / 自定义 headers / stream 大文件 → 直接用 Python requests + req_with_retry 模板
#   不要凑合用本脚本

set -uo pipefail

# ---------- 参数检查 ----------
if [ $# -ne 5 ]; then
    echo "error: expected 5 arguments, got $#"
    echo "usage: fetch.sh <text|binary|json> <url> <max_length> <retries> <yes|no>"
    exit 1
fi

CATEGORY="$1"
URL="$2"
MAX_LENGTH="$3"
RETRIES="$4"
FOLLOW="$5"

case "$CATEGORY" in
    text|binary|json) ;;
    *) echo "error: invalid category '$CATEGORY' (expected text|binary|json)"; exit 1 ;;
esac

case "$FOLLOW" in
    yes|no) ;;
    *) echo "error: invalid follow_redirect '$FOLLOW' (expected yes|no)"; exit 1 ;;
esac

if ! [[ "$MAX_LENGTH" =~ ^[0-9]+$ ]]; then
    echo "error: max_length must be non-negative integer, got: $MAX_LENGTH"; exit 1
fi
if ! [[ "$RETRIES" =~ ^[0-9]+$ ]]; then
    echo "error: retries must be non-negative integer, got: $RETRIES"; exit 1
fi

# ---------- 调 Python 实现核心逻辑 ----------
python3 << PYEOF
import sys, requests, time, hashlib, json
from datetime import datetime

CATEGORY = "$CATEGORY"
URL = "$URL"
MAX_LENGTH = int("$MAX_LENGTH")
RETRIES = int("$RETRIES")
FOLLOW = "$FOLLOW" == "yes"

SANDBOX_503_RETRIES = 5  # 沙箱级 503 DNS cache 上限,固定不可改
SANDBOX_503_BASE_DELAY = 1.5

def fetch_with_503_retry(url, follow):
    """沙箱级 503 DNS cache 重试,5 次有限上限 ~22s"""
    last = None
    for i in range(SANDBOX_503_RETRIES):
        try:
            r = requests.get(
                url,
                timeout=30,
                allow_redirects=follow,
                headers={"User-Agent": "Mozilla/5.0 (compatible; SkillFetch/1.0)"},
            )
            if r.status_code == 503 and "DNS cache" in r.text[:200]:
                time.sleep(SANDBOX_503_BASE_DELAY * (i + 1))
                last = r
                continue
            return r
        except requests.exceptions.RequestException as e:
            last = e
            time.sleep(SANDBOX_503_BASE_DELAY)
    return last

def fetch_with_business_retry(url, follow, retries):
    """业务级重试: 非 503 的其他错误"""
    for attempt in range(retries + 1):
        result = fetch_with_503_retry(url, follow)
        if isinstance(result, requests.Response):
            if result.status_code < 400:
                return result
            # 4xx/5xx 视情况重试
            if attempt < retries:
                time.sleep(1.0 + attempt)
                continue
            return result
        # exception 也重试
        if attempt < retries:
            time.sleep(1.0 + attempt)
            continue
        return result
    return result

result = fetch_with_business_retry(URL, FOLLOW, RETRIES)

# ---------- 输出 ----------
if not isinstance(result, requests.Response):
    print(f"error: request failed: {type(result).__name__}: {result}", file=sys.stderr)
    sys.exit(2)

if result.status_code >= 400:
    body_preview = result.text[:300] if result.text else ""
    print(f"error: HTTP {result.status_code}", file=sys.stderr)
    print(f"body preview: {body_preview}", file=sys.stderr)
    sys.exit(3)

if CATEGORY == "binary":
    ts = datetime.now().strftime("%Y%m%d_%H%M%S")
    url_hash = hashlib.md5(URL.encode()).hexdigest()[:8]
    path = f"/tmp/fetch_{ts}_{url_hash}.bin"
    with open(path, "wb") as f:
        f.write(result.content)
    print(path)
elif CATEGORY == "json":
    try:
        data = result.json()
        text = json.dumps(data, indent=2, ensure_ascii=False)
    except Exception as e:
        print(f"error: response is not valid JSON: {e}", file=sys.stderr)
        print(f"raw text preview: {result.text[:300]}", file=sys.stderr)
        sys.exit(4)
    if MAX_LENGTH > 0:
        text = text[:MAX_LENGTH]
    print(text)
else:  # text
    text = result.text
    if MAX_LENGTH > 0:
        text = text[:MAX_LENGTH]
    print(text)
PYEOF
