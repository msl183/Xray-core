#!/usr/bin/env bash
# 在 checkout 出来的 Xray-core 源码上裁剪不需要的协议/功能，以减少编译产物体积。
# 用法: bash scripts/slim-openwrt.sh <xray-src-dir>
# 目标版本: XTLS/Xray-core v26.12.x（上游注册表结构变动时需同步调整本脚本）
#
# 裁剪范围（基线 + 档位 ① + 档位 ②，其余协议与 app 全部保留）：
#   基线: proxy/tun, proxy/wireguard, proxy/shadowsocks, proxy/shadowsocks_2022,
#            proxy/masque, main/commands/all/api
#   ① QUIC 全家桶: proxy/hysteria, transport/internet/hysteria 顶层,
#                   transport/internet/masque
#                   （保留 transport/internet/hysteria/congestion，XHTTP 的 H3 拥塞控制依赖它）
#   ② 旧传输 + gRPC/API: websocket, grpc, httpupgrade, kcp, xdrive, finalmask,
#                   browser_dialer, app/commander, app/*/command, CommandServices,
#                   main/commands/all/* CLI 子命令, TOML/YAML 配置解析
#   保留: 全部其余协议 (vless/vmess/trojan/socks/http/loopback/dns/blackhole/...)、
#         XHTTP/RAW/TLS/REALITY/sockopt、全部 app (dns/router/dispatcher/proxyman/
#         stats/policy/metrics/observatory/geodata/log/version)、JSON 配置解析
#
# 注意: XHTTP 的 HTTP/3 与 app/dns 的 DoQ 仍依赖 github.com/apernet/quic-go，
#       因此 quic-go 库无法彻底移除；本脚本移除的是 Hysteria/MASQUE 协议实现。

set -euo pipefail

SRC="${1:-.}"
cd "$SRC"

echo "[slim] 裁剪目录: $(pwd)"

# ------------------------------------------------------------------
# 1. 删除目录与文件
# ------------------------------------------------------------------

# 删除前记录 infra/conf 中被删文件的包级私有符号，供补丁后检查残留引用
REMOVED_CONF_SYMBOLS="$(mktemp)"
trap 'rm -f "$REMOVED_CONF_SYMBOLS"' EXIT
grep -hE '^(func|type|var|const) [a-z][A-Za-z0-9_]*' \
  infra/conf/shadowsocks.go infra/conf/tun.go infra/conf/wireguard.go \
  infra/conf/masque.go infra/conf/hysteria.go infra/conf/api.go \
  infra/conf/transport_finalmask.go \
  | awk '{print $2}' | sed 's/[(].*//' | sort -u > "$REMOVED_CONF_SYMBOLS" || true

# 基线
rm -f infra/conf/shadowsocks.go \
      infra/conf/tun.go \
      infra/conf/wireguard.go \
      infra/conf/masque.go
rm -rf main/commands/all/api

# ① QUIC 全家桶（保留 transport/internet/hysteria/congestion）
rm -rf proxy/hysteria
rm -f transport/internet/hysteria/config.go \
      transport/internet/hysteria/config.pb.go \
      transport/internet/hysteria/config.proto \
      transport/internet/hysteria/conn.go \
      transport/internet/hysteria/dialer.go \
      transport/internet/hysteria/hub.go \
      transport/internet/hysteria/hysteria_test.go
rm -f infra/conf/hysteria.go

# ② 旧传输 + finalmask + browser_dialer
rm -rf transport/internet/grpc \
      transport/internet/httpupgrade \
      transport/internet/kcp \
      transport/internet/masque \
      transport/internet/websocket \
      transport/internet/xdrive \
      transport/internet/finalmask \
      transport/internet/browser_dialer
rm -f transport/internet/tls/grpc.go \
      transport/internet/splithttp/browser_client.go
rm -f infra/conf/api.go \
      infra/conf/transport_finalmask.go

# ② gRPC API 服务与 CLI 附加子命令
rm -rf app/commander \
      app/log/command \
      app/observatory/command \
      app/proxyman/command \
      app/router/command \
      app/stats/command \
      main/commands/all

# ------------------------------------------------------------------
# 2. 精确修改注册表与解析代码
# ------------------------------------------------------------------

python3 - <<'PY'
import pathlib
import re

MODIFIED = []

def read(path):
    return pathlib.Path(path).read_bytes().decode('utf-8').splitlines(keepends=True)

def write(path, lines):
    p = pathlib.Path(path)
    p.write_bytes(''.join(lines).encode('utf-8'))
    if str(p) not in MODIFIED:
        MODIFIED.append(str(p))

def remove_lines(path, patterns):
    p = pathlib.Path(path)
    lines = read(p)
    out = [l for l in lines if not any(re.search(pat, l) for pat in patterns)]
    if len(out) == len(lines):
        raise SystemExit(f'[slim] 未匹配到任何待删行: {path} :: {patterns}')
    write(p, out)

def remove_go_block(path, start_regex):
    """按 Go gofmt 缩进精确删除起始行所在的整个 {...} 块。"""
    p = pathlib.Path(path)
    lines = read(p)
    start = None
    for i, line in enumerate(lines):
        if re.search(start_regex, line) and '{' in line:
            start = i
            break
    if start is None:
        raise SystemExit(f'[slim] 未找到块起始: {path} :: {start_regex}')
    indent = re.match(r'^[\t ]*', lines[start]).group(0)
    end_tok = indent + '}'
    end = None
    for j in range(start + 1, len(lines)):
        s = lines[j].rstrip('\r\n')
        st = s.strip()
        if st.startswith('//') or st.startswith('/*') or st.startswith('*'):
            continue
        if s == end_tok:
            end = j
            break
    if end is None:
        raise SystemExit(f'[slim] 未找到块结束: {path} :: {start_regex}')
    del lines[start:end + 1]
    write(p, lines)

def remove_until_all(path, start_regex, end_str):
    """反复删除从 start_regex 起始行到首个等于 end_str 的行（含），直到无匹配。"""
    p = pathlib.Path(path)
    count = 0
    while True:
        lines = read(p)
        start = None
        for i, line in enumerate(lines):
            if re.search(start_regex, line):
                start = i
                break
        if start is None:
            break
        end = None
        for j in range(start + 1, len(lines)):
            if lines[j].strip() == end_str:
                end = j
                break
        if end is None:
            raise SystemExit(f'[slim] 未找到结束: {path} :: {end_str}')
        del lines[start:end + 1]
        write(p, lines)
        count += 1
    if count == 0:
        raise SystemExit(f'[slim] 未找到起始: {path} :: {start_regex}')

def remove_range(path, start_regex, end_regex):
    """删除 [start_regex, end_regex) 之间的行（不含 end_regex 行）。"""
    p = pathlib.Path(path)
    lines = read(p)
    start = end = None
    for i, line in enumerate(lines):
        if start is None and re.search(start_regex, line):
            start = i
        elif start is not None and re.search(end_regex, line):
            end = i
            break
    if start is None or end is None:
        raise SystemExit(f'[slim] 未找到范围: {path} :: {start_regex} -> {end_regex}')
    del lines[start:end]
    write(p, lines)

def remove_map_entry(path, key):
    """删除形如 \t"toml": {\n ... \n\t}, 的 map 条目。"""
    p = pathlib.Path(path)
    lines = read(p)
    start = None
    for i, line in enumerate(lines):
        if re.match(r'^[\t ]*"' + re.escape(key) + r'": \{', line):
            start = i
            break
    if start is None:
        raise SystemExit(f'[slim] 未找到 map 条目: {path} :: {key}')
    indent = re.match(r'^[\t ]*', lines[start]).group(0)
    end_tok = indent + '},'
    end = None
    for j in range(start + 1, len(lines)):
        if lines[j].rstrip('\r\n') == end_tok:
            end = j
            break
    if end is None:
        raise SystemExit(f'[slim] 未找到 map 条目结束: {path} :: {key}')
    del lines[start:end + 1]
    write(p, lines)

def remove_go_blocks_all(path, start_regex):
    """反复删除匹配 start_regex 的整个 {...} 块，直到无匹配（至少 1 次）。"""
    count = 0
    while True:
        p = pathlib.Path(path)
        lines = read(p)
        start = None
        for i, line in enumerate(lines):
            if re.search(start_regex, line) and '{' in line:
                start = i
                break
        if start is None:
            break
        indent = re.match(r'^[\t ]*', lines[start]).group(0)
        end_tok = indent + '}'
        end = None
        for j in range(start + 1, len(lines)):
            s = lines[j].rstrip('\r\n')
            st = s.strip()
            if st.startswith('//') or st.startswith('/*') or st.startswith('*'):
                continue
            if s == end_tok:
                end = j
                break
        if end is None:
            raise SystemExit(f'[slim] 未找到块结束: {path} :: {start_regex}')
        del lines[start:end + 1]
        write(p, lines)
        count += 1
    if count == 0:
        raise SystemExit(f'[slim] 未找到块起始: {path} :: {start_regex}')

REMOVED_DIRS = (
    'proxy/hysteria/',
    'transport/internet/grpc/', 'transport/internet/httpupgrade/',
    'transport/internet/kcp/', 'transport/internet/masque/',
    'transport/internet/websocket/', 'transport/internet/xdrive/',
    'transport/internet/finalmask/', 'transport/internet/browser_dialer/',
    'app/commander/', 'app/log/command/', 'app/observatory/command/',
    'app/proxyman/command/', 'app/router/command/', 'app/stats/command/',
    'main/commands/all/',
)

def remove_tail_keep_referenced(path, start_regex):
    """删除从 start_regex 到文件末尾，但自动保留被其它保留文件引用的顶层函数。"""
    p = pathlib.Path(path)
    lines = read(p)
    cut = None
    for i, line in enumerate(lines):
        if re.search(start_regex, line):
            cut = i
            break
    if cut is None:
        raise SystemExit(f'[slim] 未找到尾部起始: {path} :: {start_regex}')
    tail = lines[cut:]
    funcs = []
    i = 0
    while i < len(tail):
        m = re.match(r'^func\s+([A-Za-z0-9_]+)\s*\(', tail[i])
        if m:
            if tail[i].rstrip('\r\n').endswith('}'):
                funcs.append((m.group(1), [tail[i]]))
                i += 1
                continue
            j = i + 1
            while j < len(tail) and tail[j].rstrip('\r\n') != '}':
                j += 1
            if j < len(tail):
                funcs.append((m.group(1), tail[i:j + 1]))
                i = j + 1
                continue
        i += 1
    write(p, lines[:cut])
    others = []
    for src in pathlib.Path('.').rglob('*.go'):
        sp = str(src)
        if sp == str(p) or sp.endswith('_test.go') or sp.startswith(REMOVED_DIRS):
            continue
        others.append(src.read_bytes().decode('utf-8', 'replace'))
    blob = '\n'.join(others)
    kept = 0
    for name, block in funcs:
        if re.search(r'\b' + re.escape(name) + r'\s*\(', blob):
            with open(p, 'a', encoding='utf-8') as fh:
                fh.write('\n' + ''.join(block))
            print(f'[slim] 自动保留被引用函数: {path} :: {name}')
            kept += 1
    return kept

def replace_exact(path, old, new):
    p = pathlib.Path(path)
    text = pathlib.Path(path).read_bytes().decode('utf-8')
    if old not in text:
        raise SystemExit(f'[slim] 未找到替换目标: {path} :: {old}')
    pathlib.Path(path).write_bytes(text.replace(old, new, 1).encode('utf-8'))
    if str(p) not in MODIFIED:
        MODIFIED.append(str(p))

def replace_if_exists(path, old, new):
    """兼容上游版本差异：存在则替换，不存在则跳过。"""
    p = pathlib.Path(path)
    text = pathlib.Path(path).read_bytes().decode('utf-8')
    if old not in text:
        return
    pathlib.Path(path).write_bytes(text.replace(old, new, 1).encode('utf-8'))
    if str(p) not in MODIFIED:
        MODIFIED.append(str(p))

# ---------- core/creators.go ----------
remove_until_all('core/creators.go', r'\(\*wireguard\.DeviceConfig\)\(nil\)', '}),')
remove_lines('core/creators.go', [
    r'CommandServiceCreator\s+=',
    r'\(\*(shadowsocks|shadowsocks_2022|tun|wireguard|masque|hysteria)\.',
])
remove_go_block('core/creators.go', r'^var CommandServices = map')
remove_go_block('core/creators.go', r'^func commandCreator\[')
remove_lines('core/creators.go', [r'// CommandServices maps protobuf message names'])

# ---------- core/transports.go ----------
remove_lines('core/transports.go', [
    r'^\s*"(websocket|httpupgrade|grpc|hysteria|masque|xdrive)":',
    r'^\s*kcp\.ProtocolName:',
])

# ---------- core/xray.go ----------
remove_lines('core/xray.go', [
    r'^\s*commander\s+\*commander\.Config',
    r'case \*commander\.Config:',
    r'apps\.commander = cfg',
])
remove_go_block('core/xray.go', r'if apps\.commander != nil \{')

# ---------- core/config.go ----------
remove_map_entry('core/config.go', 'toml')
remove_map_entry('core/config.go', 'yaml')
# v26.12.22 及更早版本用 supported 白名单；v26.12.31 起改为 serial.ReaderDecoderByFormat 检查
replace_if_exists('core/config.go',
                  'supported := []string{"json", "yaml", "toml"}',
                  'supported := []string{"json"}')

# ---------- infra/conf/serial/loader.go ----------
remove_lines('infra/conf/serial/loader.go', [
    r'// using github\.com/pelletier/go-toml',
    r'// using github\.com/ghodss/yaml',
])
remove_go_block('infra/conf/serial/loader.go', r'^func DecodeTOMLConfig\(')
remove_go_block('infra/conf/serial/loader.go', r'^func LoadTOMLConfig\(')
remove_go_block('infra/conf/serial/loader.go', r'^func DecodeYAMLConfig\(')
remove_go_block('infra/conf/serial/loader.go', r'^func LoadYAMLConfig\(')
remove_lines('infra/conf/serial/loader.go', [r'// Decode(TOML|YAML)Config reads from reader'])

# ---------- infra/conf/serial/builder.go ----------
remove_lines('infra/conf/serial/builder.go', [
    r'^\s*"(yaml|toml)": (DecodeYAMLConfig|DecodeTOMLConfig),',
])

# ---------- infra/conf/transport_internet.go ----------
remove_lines('infra/conf/transport_internet.go', [
    r'^\s*(FinalMask|KCPSettings|GRPCSettings|WSSettings|HTTPUPGRADESettings|HysteriaSettings|MASQUESettings|XDRIVESettings)\s+',
    r'^\s*var xdriveH3 bool$',
    r'^\s*xdriveH3 = ',
])
remove_range('infra/conf/transport_internet.go', r'^\s*case "kcp", "mkcp":', r'^\s*case "h2", "h3", "http":')
remove_range('infra/conf/transport_internet.go', r'^\s*case "hysteria":', r'^\s*default:')
for block in [
    r'if config\.ProtocolName == "xdrive" && tlsSettings\.ALPN != nil && slices\.Equal',
    r'if c\.KCPSettings != nil \{',
    r'if c\.GRPCSettings != nil \{',
    r'if c\.WSSettings != nil \{',
    r'if c\.HTTPUPGRADESettings != nil \{',
    r'if c\.HysteriaSettings != nil \{',
    r'if c\.MASQUESettings != nil \{',
    r'if c\.XDRIVESettings != nil \{',
    r'if c\.FinalMask != nil \{',
    r'if xdriveH3 && c\.FinalMask != nil \{',
    r'if config\.ProtocolName == "xhttp" && config\.QuicParams != nil',
]:
    remove_go_block('infra/conf/transport_internet.go', block)
replace_exact('infra/conf/transport_internet.go',
              'if config.ProtocolName != "raw" && config.ProtocolName != "xhttp" && config.ProtocolName != "grpc"',
              'if config.ProtocolName != "raw" && config.ProtocolName != "xhttp"')

# ---------- infra/conf/transport_method.go ----------
# 截尾并自动保留被其它文件引用的顶层函数（如 TLS 证书加载依赖的 readFileOrString）
remove_tail_keep_referenced('infra/conf/transport_method.go', r'^type KCPConfig struct \{')

# ---------- infra/conf/xray.go ----------
remove_go_blocks_all('infra/conf/xray.go', r'if err := validateXDrive\(')
remove_go_blocks_all('infra/conf/xray.go', r'if _, ok := ts\.\(\*masque\.(Server|Client)Config\);')
remove_go_block('infra/conf/xray.go', r'^func validateXDrive\(')
# transport_finalmask.go 已删除，移除 freedom 出站中依赖 addProxyProtocolMask 的 legacy 分支
remove_go_block('infra/conf/xray.go', r'if legacy := rawConfig\.\(\*FreedomConfig\); legacy\.ProxyProtocol > 0')
remove_go_block('infra/conf/xray.go', r'if o\.API != nil \{')
remove_go_block('infra/conf/xray.go', r'if c\.API != nil \{')
remove_lines('infra/conf/xray.go', [
    r'(ShadowsocksServerConfig|ShadowsocksClientConfig|WireGuardConfig|TunConfig|MasqueServerConfig|MasqueClientConfig|HysteriaServerConfig|HysteriaClientConfig)',
    r'"(tun|hysteria|masque)":\s+func\(\) interface\{',
    r'^\s*API\s+\*APIConfig',
    r'\bmasque\.',
    r'the masque transport can only be used by the masque',
    r'// validateXDrive allows only encrypted VLESS',
])

# ---------- main/main.go ----------
remove_lines('main/main.go', [
    r'base\.RootCommand\.Commands = append\(base\.RootCommand\.Commands, all\.Commands\.\.\.\)',
])

# ---------- transport/internet/splithttp/dialer.go ----------
remove_go_blocks_all('transport/internet/splithttp/dialer.go',
                     r'if browser_dialer\.HasBrowserDialer\(\) && realityConfig2? == nil \{')

# ------------------------------------------------------------------
# 3. 校验未使用的 import（避免 Go 编译阶段才暴露）
# ------------------------------------------------------------------
# 路径末段与 Go 包名不一致的常见依赖
PKG_NAME_MAP = {
    'github.com/apernet/quic-go': 'quic',
    'gopkg.in/yaml.v2': 'yaml',
    'github.com/pelletier/go-toml': 'toml',
    'github.com/ghodss/yaml': 'yaml',
    'github.com/gorilla/websocket': 'websocket',
}
def pkg_ident(alias, pkg):
    return alias or PKG_NAME_MAP.get(pkg) or pkg.rsplit('/', 1)[-1]

for f in MODIFIED:
    lines = read(f)
    imports = []
    in_block = False
    body_start = len(lines)
    for i, line in enumerate(lines):
        s = line.strip()
        if s == 'import (':
            in_block = True
            body_start = i + 1
            continue
        if in_block:
            if s == ')':
                body_start = i + 1
                break
            m = re.match(r'^(?:([A-Za-z0-9_]+)\s+)?"([^"]+)"', s)
            if m:
                imports.append((i, pkg_ident(m.group(1), m.group(2)), m.group(2)))
        else:
            m = re.match(r'^import\s+(?:([A-Za-z0-9_]+)\s+)?"([^"]+)"', s)
            if m:
                imports.append((i, pkg_ident(m.group(1), m.group(2)), m.group(2)))
                body_start = min(body_start, i + 1)
    body = ''.join(lines[body_start:])
    body = re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|`[^`]*`', ' ', body, flags=re.S)
    drop = set()
    for idx, name, pkg in imports:
        if name == '_' or name == '.' or '-' in name or '.' in name:
            # 无法可靠推断 Go 包名时保守跳过
            continue
        if not re.search(r'\b' + re.escape(name) + r'\.', body):
            drop.add(idx)
            print(f'[slim] 清理未使用 import: {f} :: {name} "{pkg}"')
    if drop:
        write(f, [l for i, l in enumerate(lines) if i not in drop])

print('[slim] 修改文件数:', len(MODIFIED))
PY

echo "[slim] 校验源码语法..."
PATCHED_FILES="core/creators.go core/transports.go core/xray.go core/config.go \
  infra/conf/serial/loader.go infra/conf/serial/builder.go \
  infra/conf/transport_internet.go infra/conf/transport_method.go \
  infra/conf/xray.go main/main.go \
  transport/internet/splithttp/dialer.go"
if command -v gofmt >/dev/null 2>&1; then
  gofmt -e -w $PATCHED_FILES >/dev/null
else
  python3 - "$PATCHED_FILES" <<'PY'
import sys, pathlib
for f in sys.argv[1].split():
    s = pathlib.Path(f).read_text(encoding='utf-8')
    # 忽略字符串与注释中的括号后检查配对
    out, i, n = [], 0, len(s)
    while i < n:
        if s.startswith('//', i):
            j = s.find('\n', i); i = n if j < 0 else j
        elif s.startswith('/*', i):
            j = s.find('*/', i + 2); i = n if j < 0 else j + 2
        elif s[i] in '"\'`':
            q = s[i]; i += 1
            while i < n and s[i] != q:
                if s[i] == '\\': i += 1
                i += 1
            i += 1
        else:
            out.append(s[i]); i += 1
    t = ''.join(out)
    pairs = {'}': '{', ')': '(', ']': '['}
    stack = []
    for ch in t:
        if ch in '{([':
            stack.append(ch)
        elif ch in '})]':
            if not stack or stack[-1] != pairs[ch]:
                raise SystemExit(f'[slim] 括号不匹配: {f} :: unexpected {ch}')
            stack.pop()
    if stack:
        raise SystemExit(f'[slim] 括号不平衡: {f} :: 未闭合 {stack[-1]}')
print('[slim] gofmt 不可用，已完成括号平衡校验（Actions 上 will run gofmt）')
PY
fi

echo "[slim] 检查残留包引用..."
REMOVED_PKGS='proxy/(tun|wireguard|shadowsocks|shadowsocks_2022|masque|hysteria)"|transport/internet/(masque|websocket|httpupgrade|kcp|xdrive|finalmask|browser_dialer|grpc)"|transport/internet/hysteria"|transport/internet/hysteria/(config|conn|dialer|hub)\.go|app/(commander|[a-z]+/command)"|app/commander|main/commands/all"|main/commands/all/api|ghodss/yaml|pelletier/go-toml|google\.golang\.org/grpc'
if grep -rnE "$REMOVED_PKGS" --include='*.go' . \
    | grep -v '_test\.go' \
    | grep -vE '^\./proxy/(tun|wireguard|shadowsocks|shadowsocks_2022|masque|hysteria)/' \
    | grep -vE '^\./transport/internet/(masque|websocket|httpupgrade|kcp|xdrive|finalmask|browser_dialer|grpc)/' \
    | grep -vE '^\./transport/internet/hysteria/congestion/' \
    | grep -vE '^\./app/(commander|[a-z]+/command)/' \
    | grep -vE '^\./main/commands/all/'; then
  echo "[slim] 错误：仍有非测试代码引用被裁剪的包" >&2
  exit 1
fi

echo "[slim] 检查已删私有符号残留..."
while read -r sym; do
  [ -z "$sym" ] && continue
  # 保留源码中若另有同名定义，则属于合法同名符号
  if grep -qE "^(func|type|var|const) ${sym}\b" infra/conf/*.go; then
    continue
  fi
  if grep -nE "\b${sym}\b" --include='*.go' infra/conf/*.go | grep -v '_test\.go'; then
    echo "[slim] 错误：infra/conf 仍引用已删私有符号 ${sym}" >&2
    exit 1
  fi
done < "$REMOVED_CONF_SYMBOLS"

echo "[slim] 检查核心组件完整性..."
for p in proxy/vless/inbound proxy/vless/outbound \
         transport/internet/reality transport/internet/splithttp \
         transport/internet/tls transport/internet/raw \
         transport/internet/sockopt.go \
         app/dns app/dispatcher app/proxyman app/router; do
  [ -e "$p" ] || { echo "[slim] 错误：核心组件缺失 $p" >&2; exit 1; }
done
grep -q 'vlessinbound' core/creators.go || { echo "[slim] 错误：VLESS 入站未注册" >&2; exit 1; }
grep -q 'vlessoutbound' core/creators.go || { echo "[slim] 错误：VLESS 出站未注册" >&2; exit 1; }
grep -q 'splithttp' core/transports.go || { echo "[slim] 错误：XHTTP 传输未注册" >&2; exit 1; }

echo "[slim] 完成：基线裁剪 + ① QUIC(hysteria/masque) + ② 旧传输/grpc API/CLI/TOML/YAML 已裁剪"
echo "[slim] 保留：其余全部协议、XHTTP/RAW/TLS/REALITY/sockopt、全部 app、JSON 配置解析"
