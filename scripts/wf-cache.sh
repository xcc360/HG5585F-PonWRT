#!/bin/bash
# CI 缓存键 / 增量编译准备 / 过期缓存清理（单机型）
# Usage:
#   bash scripts/wf-cache.sh key ROOT
#   bash scripts/wf-cache.sh prepare ROOT
#   bash scripts/wf-cache.sh prune
set -e

CMD="${1:-}"; shift || true
ROOT="${1:-.}"; shift || true

emit() {
  printf '%s=%s\n' "$1" "$2"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    printf '%s=%s\n' "$1" "$2" >> "$GITHUB_OUTPUT"
  fi
}

case "$CMD" in
  key)
    T=$(python3 - "$ROOT" <<'PY'
import hashlib, os, sys
root = sys.argv[1]
files = [
    'include/gcc-version.mk',
    'include/kernel-defaults.mk',
    'toolchain/gcc/common.mk',
    'toolchain/gcc/Makefile',
    'toolchain/binutils/Makefile',
    'toolchain/musl/Makefile',
    'target/linux/airoha/Makefile',
]
h = hashlib.sha256()
found = 0
for rel in files:
    p = os.path.join(root, rel)
    if os.path.isfile(p):
        found += 1
        h.update(rel.encode())
        with open(p, 'rb') as fh:
            h.update(hashlib.sha256(fh.read()).digest())
if not found:
    h.update(os.environ.get('SOURCE_HASH', 'unknown').encode())
print(h.hexdigest()[:12])
PY
)
    emit KEY "hg5585f-ct-build-${T}"
    emit PREFIX "hg5585f-ct-build-${T}-"
    emit CCACHE_KEY "hg5585f-ct-ccache-${T}"
    emit CCACHE_PREFIX "hg5585f-ct-ccache-"
    emit DL_KEY "hg5585f-ct-dl-$(date -u +%Y%W)"
    emit DL_PREFIX "hg5585f-ct-dl-"
    ;;

  prepare)
    # 缓存恢复后把新检出源码的 mtime 调旧，避免 make 重建整个工具链
    OLD="2020-01-01 00:00:00 UTC"
    find "$ROOT" \
         -path "$ROOT/.git" -prune -o \
         -path "$ROOT/build_dir" -prune -o \
         -path "$ROOT/staging_dir" -prune -o \
         -exec touch -d "$OLD" {} + 2>/dev/null || true
    find "$ROOT/build_dir/stamp" "$ROOT/staging_dir" -type f -exec touch {} + 2>/dev/null || true
    echo "  OK   cache mtime prepared"
    ;;

  prune)
    : "${GH_TOKEN:?GH_TOKEN required}"
    : "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY required}"
    python3 - "$GITHUB_REPOSITORY" <<'PY'
import json, os, sys, urllib.request
repo = sys.argv[1]
tok = os.environ['GH_TOKEN']
api = 'https://api.github.com'
keep = {'hg5585f-ct-build-': 2, 'hg5585f-ct-ccache-': 2, 'hg5585f-ct-dl-': 1}
caches = []
page = 1
while True:
    req = urllib.request.Request(
        f'{api}/repos/{repo}/actions/caches?per_page=100&page={page}',
        headers={'Authorization': 'Bearer ' + tok,
                 'Accept': 'application/vnd.github+json',
                 'User-Agent': 'workbuddy-cache-prune'})
    with urllib.request.urlopen(req, timeout=60) as r:
        d = json.load(r)
    batch = d.get('actions_caches', [])
    caches.extend(batch)
    if len(batch) < 100:
        break
    page += 1
for pfx, limit in keep.items():
    group = sorted((c for c in caches if c['key'].startswith(pfx)),
                   key=lambda c: c['created_at'], reverse=True)
    for c in group[limit:]:
        req = urllib.request.Request(
            f'{api}/repos/{repo}/actions/caches/{c["id"]}', method='DELETE',
            headers={'Authorization': 'Bearer ' + tok,
                     'Accept': 'application/vnd.github+json',
                     'User-Agent': 'workbuddy-cache-prune'})
        try:
            with urllib.request.urlopen(req, timeout=60):
                print(f'pruned {c["key"]} ({round(c["size_in_bytes"]/1024**3, 2)} GiB)')
        except Exception as e:
            print(f'::warning::failed to prune {c["key"]}: {e}')
PY
    ;;
  *)
    echo "Usage: wf-cache.sh {key|prepare|prune} [ROOT]" >&2
    exit 1
    ;;
esac
