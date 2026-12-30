#!/usr/bin/env bash
# 在 checkout 出来的 Xray-core 源码上裁剪不需要的协议/功能，以减少编译产物体积。
# 用法: bash scripts/slim-openwrt.sh <xray-src-dir>
# 目标版本: XTLS/Xray-core v26.12.x（上游注册表结构变动时需同步调整本脚本）

set -euo pipefail

SRC="${1:-.}"
cd "$SRC"

echo "[slim] 裁剪目录: $(pwd)"

# 1. 删除配置解析文件（这些文件直接 import 被裁剪的实现包）
rm -f infra/conf/shadowsocks.go \
      infra/conf/tun.go \
      infra/conf/wireguard.go \
      infra/conf/masque.go

# 2. 删除 api 子命令（main/commands/all/api 直接 import shadowsocks / shadowsocks_2022 / masque）
rm -rf main/commands/all/api

python3 - <<'PY'
import pathlib
import re

def remove_blocks(path, start_patterns, end_str='}),'):
    p = pathlib.Path(path)
    lines = p.read_text(encoding='utf-8').splitlines(keepends=True)
    out, skip = [], False
    for line in lines:
        if skip:
            if line.strip() == end_str:
                skip = False
            continue
        if any(re.search(pat, line) for pat in start_patterns):
            skip = True
            continue
        out.append(line)
    if skip:
        raise SystemExit(f'[slim] 未闭合的代码块: {path}')
    p.write_text(''.join(out), encoding='utf-8')

def remove_lines(path, patterns):
    p = pathlib.Path(path)
    lines = p.read_text(encoding='utf-8').splitlines(keepends=True)
    out = [l for l in lines if not any(re.search(pat, l) for pat in patterns)]
    p.write_text(''.join(out), encoding='utf-8')

# core/creators.go: 删除 WireGuard 的多行 map 闭包，再删除其余 import 与 map 条目
remove_blocks('core/creators.go', [r'\(\*wireguard\.DeviceConfig\)\(nil\)'])
remove_lines('core/creators.go', [
    r'"github\.com/xtls/xray-core/proxy/(shadowsocks|shadowsocks_2022|tun|wireguard|masque)"',
    r'\(\*(shadowsocks|shadowsocks_2022|tun|wireguard|masque)\.',
])

# infra/conf/xray.go: 整块删除 MASQUE 传输校验（多行 if 块，不能只删首行），再删 import 与 JSON 协议注册
remove_blocks('infra/conf/xray.go', [r'if _, ok := ts\.\(\*masque\.(Server|Client)Config\);'], end_str='}')
remove_lines('infra/conf/xray.go', [
    r'"github\.com/xtls/xray-core/proxy/masque"',
    r'(ShadowsocksServerConfig|ShadowsocksClientConfig|WireGuardConfig|TunConfig|MasqueServerConfig|MasqueClientConfig)',
    r'\bmasque\.',
    r'the masque transport can only be used by the masque',
])

# main/commands/all/commands.go: 移除 api 子命令
remove_lines('main/commands/all/commands.go', [
    r'"github\.com/xtls/xray-core/main/commands/all/api"',
    r'api\.CmdAPI,',
])
PY

echo "[slim] 校验源码语法..."
gofmt -e -w core/creators.go infra/conf/xray.go main/commands/all/commands.go >/dev/null

echo "[slim] 检查残留引用..."
if grep -rnE 'proxy/(tun|wireguard|shadowsocks|shadowsocks_2022|masque)"' --include='*.go' . \
    | grep -vE '^./(proxy/(tun|wireguard|shadowsocks|shadowsocks_2022|masque)/|testing/|.*_test\.go)'; then
  echo "[slim] 错误：仍有非测试代码引用被裁剪的包" >&2
  exit 1
fi

echo "[slim] 完成：已去除 proxy/tun, proxy/wireguard, proxy/shadowsocks, proxy/shadowsocks_2022"
echo "[slim] 连带去除：proxy/masque（强依赖 tun/wireguard）、main/commands/all/api（强依赖 shadowsocks）"
