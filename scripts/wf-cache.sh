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
    WS="$(cd "$(dirname "$0")/.." && pwd)"
    read -r TC PKG <<EOF
$(python3 - "$ROOT" "$WS" <<'PY'
import hashlib, os, sys
root, ws = sys.argv[1], sys.argv[2]

def dir_hash(base, skip=()):
    h = hashlib.sha256()
    for dp, dns, fns in os.walk(base):
        dns[:] = sorted(d for d in dns if d not in skip)
        for fn in sorted(fns):
            p = os.path.join(dp, fn)
            rel = os.path.relpath(p, base)
            h.update(rel.encode())
            try:
                with open(p, 'rb') as fh:
                    h.update(hashlib.sha256(fh.read()).digest())
            except OSError:
                pass
    return h.hexdigest()

# 1) 工具链/host 缓存键：tools/ + toolchain/ 目录内容 + 版本相关包含文件
tc = hashlib.sha256()
for d in ('tools', 'toolchain'):
    p = os.path.join(root, d)
    if os.path.isdir(p):
        tc.update(d.encode()); tc.update(dir_hash(p).encode())
for rel in ('include/gcc-version.mk', 'include/kernel-defaults.mk', 'target/linux/airoha/Makefile'):
    p = os.path.join(root, rel)
    if os.path.isfile(p):
        tc.update(rel.encode())
        with open(p, 'rb') as fh:
            tc.update(hashlib.sha256(fh.read()).digest())

# 2) target 包构建缓存键：上游源码 SHA + 本仓配置/脚本/首启文件 + xxmesh 输入
pkg = hashlib.sha256()
pkg.update(os.environ.get('SOURCE_HASH', 'unknown').encode())
pkg.update(('overlay_hash=' + os.environ.get('OVERLAY_HASH', '')).encode())
pkg.update(('enable_xxmesh=' + (os.environ.get('ENABLE_XXMESH') or 'true')).encode())
pkg.update(('xxmesh_hash=' + os.environ.get('XXMESH_HASH', '')).encode())
pkg.update(('npu_hash=' + os.environ.get('NPU_HASH', '')).encode())

# feed 仓库跟随滚动 HEAD，必须把各 feed 实际 commit 计入 key，否则 feed 更新后
# 旧 target 缓存会被误复用（mtime 已被 prepare 调旧，make 不会察觉变更）
import subprocess
feeds_dir = os.path.join(root, 'feeds')
if os.path.isdir(feeds_dir):
    for name in sorted(os.listdir(feeds_dir)):
        d = os.path.join(feeds_dir, name)
        if os.path.isdir(os.path.join(d, '.git')):
            try:
                rev = subprocess.check_output(['git', '-C', d, 'rev-parse', 'HEAD'],
                                              stderr=subprocess.DEVNULL, timeout=10).decode().strip()
                pkg.update(f'feed:{name}={rev}'.encode())
            except Exception:
                pass
for rel in ('configs/hg5585f-ct.config', 'packages-required.txt',
            'scripts/diy-part1.sh', 'scripts/diy-part2.sh', 'scripts/wf-configure.sh'):
    p = os.path.join(ws, rel)
    if os.path.isfile(p):
        pkg.update(rel.encode())
        with open(p, 'rb') as fh:
            pkg.update(hashlib.sha256(fh.read()).digest())
# 仅 files/ 与构建输入受影响；wf-build.sh 等 CI 脚本不参与 key，避免改断言就全量重编
p = os.path.join(ws, 'files')
if os.path.isdir(p):
    pkg.update(b'files'); pkg.update(dir_hash(p).encode())

print(tc.hexdigest()[:12], pkg.hexdigest()[:12])
PY
)
EOF
    emit KEY "hg5585f-ct-tc-${TC}"
    emit PREFIX "hg5585f-ct-tc-${TC}-"
    emit PKG_KEY "hg5585f-ct-pkg-${PKG}"
    emit PKG_PREFIX "hg5585f-ct-pkg-${PKG}-"
    emit CCACHE_KEY "hg5585f-ct-ccache-${TC}"
    emit CCACHE_PREFIX "hg5585f-ct-ccache-"
    emit DL_KEY "hg5585f-ct-dl-$(date -u +%Y%W)"
    emit DL_PREFIX "hg5585f-ct-dl-"
    ;;

  prepare)
    # 只把本次新检出源码/feeds 的 mtime 调旧到早于缓存产物；
    # 缓存恢复出来的 build_dir/staging_dir 保留原相对时序（stamp 晚于产物），make 才会判定增量。
    # 切勿再统一 touch 缓存里的 stamp，否则 staging 的 *_installed 会晚于 build 的 .built，整条链重编。
    OLD="2020-01-01 00:00:00 UTC"
    find "$ROOT" \
         -path "$ROOT/.git" -prune -o \
         -path "$ROOT/build_dir" -prune -o \
         -path "$ROOT/staging_dir" -prune -o \
         -exec touch -d "$OLD" {} + 2>/dev/null || true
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
# 每类缓存保留代数：仓库缓存配额 10GB，控制总量避免被 GitHub 自动淘汰
keep = {'hg5585f-ct-tc-': 1, 'hg5585f-ct-pkg-': 1,
        'hg5585f-ct-ccache-': 1, 'hg5585f-ct-dl-': 1,
        'hg5585f-ct-build-': 0}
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
