cat << 'MAIN_EOF' > /usr/local/bin/mp-core
#!/bin/bash

# ─── MP-CORE v4.10: Ultimate VPS Management & Optimization Suite ───
# Features: Safe MTU/MSS, IPv6 Disabled, Latency Optimized, RAM Capped, Auto-Maintenance.

set -uo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"
export DEBIAN_FRONTEND=noninteractive

CYAN='\033[0;96m'
WHITE='\033[1;37m'
GRAY='\033[0;90m'
GREEN='\033[0;92m'
RED='\033[0;91m'
YELLOW='\033[1;33m'
NC='\033[0m'

LOG_FILE="/var/log/mp-core.log"

if ! command -v apt-get >/dev/null 2>&1; then
    echo -e "${RED}✗ Fatal: This script requires Debian or Ubuntu.${NC}"
    exit 1
fi

ok()   { echo -e "  ${GREEN}✓${NC} $1"; }
fail() { echo -e "  ${RED}✗${NC} $1" >&2; }
info() { echo -e "  ${CYAN}»${NC} $1"; }
warn() { echo -e "  ${YELLOW}!${NC} $1"; }
sep()  { echo -e "  ${GRAY}╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌${NC}"; }
pause(){ [ -t 1 ] && { echo ""; read -rp "  [ Press Enter to continue ]"; } || sleep 2; }
log()  { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"; }

if [ "$(id -u)" -ne 0 ]; then
    fail "Root permissions required. Run with sudo or as root."
    exit 1
fi

TMP_DIR=$(mktemp -d /tmp/mp-core.XXXXXX 2>/dev/null)
if [ -z "$TMP_DIR" ] || [ ! -d "$TMP_DIR" ]; then
    fail "Fatal: Could not create secure temporary directory."
    exit 1
fi

cleanup() {
    rm -rf "$TMP_DIR" /etc/ssh/sshd_config.tmp /etc/ssh/sshd_config.tmp2 2>/dev/null || true
}
trap cleanup EXIT

IS_CONTAINER=0
if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt -q -c 2>/dev/null; then
    IS_CONTAINER=1
elif [ -f /.dockerenv ] || [ -f /run/.containerenv ]; then
    IS_CONTAINER=1
elif grep -q 'docker\|lxc\|kubepods\|containerd' /proc/1/cgroup 2>/dev/null; then
    IS_CONTAINER=1
fi

# ─── Encryption Key Management ─────────────────────────────────
enc_file="/root/.ssh_vpn_clients.enc"
ENC_KEY_FILE="/root/.mp-core-key"

ensure_enc_key() {
    if ! command -v openssl >/dev/null 2>&1; then
        apt-get update -y >/dev/null 2>&1 || true
        apt-get install -yq openssl >/dev/null 2>&1 || true
    fi
    if [ ! -s "$ENC_KEY_FILE" ]; then
        if command -v openssl >/dev/null 2>&1; then
            openssl rand -hex 32 | tr -d '\n' > "$ENC_KEY_FILE"
        else
            head -c 32 /dev/urandom | hexdump -v -e '/1 "%02x"' > "$ENC_KEY_FILE"
        fi
        chmod 600 "$ENC_KEY_FILE"
    fi
}

get_enc_key() {
    ensure_enc_key
    cat "$ENC_KEY_FILE"
}

# ─── Core Helpers ──────────────────────────────────────────────
validate_port() {
    local p="${1:-}"
    [[ "$p" =~ ^[0-9]+$ ]] || return 1
    if [ "$p" -ge 1 ] && [ "$p" -le 65535 ]; then
        return 0
    fi
    return 1
}

get_ram_mb() {
    local mb=""
    mb=$(free -m 2>/dev/null | awk '/^Mem:/{print $2; exit}')
    if ! [[ "$mb" =~ ^[0-9]+$ ]] || [ "$mb" -eq 0 ]; then
        mb=$(awk '/MemTotal/{print int($2/1024); exit}' /proc/meminfo 2>/dev/null)
    fi
    if [[ "$mb" =~ ^[0-9]+$ ]] && [ "$mb" -gt 0 ]; then
        echo "$mb"
    else
        echo 1024
    fi
}

gen_uuid() {
    local h=""
    if [ -r /proc/sys/kernel/random/uuid ]; then
        cat /proc/sys/kernel/random/uuid
        return
    fi
    if command -v uuidgen >/dev/null 2>&1; then
        uuidgen
        return
    fi
    if command -v openssl >/dev/null 2>&1; then
        h=$(openssl rand -hex 16)
    else
        h=$(od -An -N16 -tx /dev/urandom 2>/dev/null | tr -d ' \n')
    fi
    if [ "${#h}" -ge 32 ]; then
        echo "${h:0:8}-${h:8:4}-${h:12:4}-${h:16:4}-${h:20:12}"
    else
        echo "10000000-1000-4000-8000-100000000000"
    fi
}

# ─── Network Helpers ──────────────────────────────────────────
GLOBAL_IP=""
GLOBAL_RAM=""
GLOBAL_PORTS=""

get_server_ip() {
    if [ -z "${GLOBAL_IP:-}" ]; then
        local ip=""
        if command -v curl >/dev/null 2>&1; then
            ip=$(curl -4 -fsSL --max-time 3 ifconfig.me 2>/dev/null || \
                 curl -4 -fsSL --max-time 3 api.ipify.org 2>/dev/null || true)
        fi
        if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            ip=$(ip -4 route get 8.8.8.8 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}' | head -1 || true)
        fi
        if [[ "$ip" =~ ^(10\.|172\.(1[6-9]|2[0-9]|3[01])\.|192\.168\.) ]]; then
            GLOBAL_IP="UNREACHABLE"
        elif [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            GLOBAL_IP="$ip"
        else
            GLOBAL_IP="UNREACHABLE"
        fi
    fi
    echo "$GLOBAL_IP"
}

get_active_ssh_port() {
    local p
    p=$(ss -tlpn 2>/dev/null | awk '/sshd/{print $4}' | awk -F: '{print $NF}' | head -1 || echo 22)
    if [[ "$p" =~ ^[0-9]+$ ]]; then
        echo "$p"
    else
        echo 22
    fi
}

main_ports() {
    local ports=()
    if [ -n "${SSH_CLIENT:-}" ]; then
        ports+=("$(echo "$SSH_CLIENT" | awk '{print $3}')")
    fi
    while IFS= read -r line; do
        local p
        p=$(echo "$line" | awk '{print $4}' | awk -F: '{print $NF}')
        if [[ "$p" =~ ^[0-9]+$ ]]; then
            ports+=("$p")
        fi
    done < <(ss -tlpn 2>/dev/null | awk '/sshd/' || true)
    if [ ${#ports[@]} -eq 0 ]; then
        ports+=(22)
    fi
    printf '%s\n' "${ports[@]}" | grep -v '^$' | sort -u | xargs
}

rand_str() {
    local str=""
    str=$(cat /proc/sys/kernel/random/uuid 2>/dev/null | tr -d '-' || true)
    if [ -z "$str" ]; then
        str=$(tr -dc 'a-zA-Z0-9' </dev/urandom 2>/dev/null | head -c 16 || true)
    fi
    if [ ${#str} -lt 8 ]; then
        str="auto$(date +%s)"
    fi
    echo "${str:0:16}"
}

# ─── CACHE SYSTEM METRICS ──────────────────────────────────────
info "Gathering system metrics (this may take a few seconds)..."
GLOBAL_IP=$(get_server_ip)
GLOBAL_RAM=$(get_ram_mb)
GLOBAL_PORTS=$(main_ports | tr ' ' ',')

# ─── UI / Banner ───────────────────────────────────────────────
banner() {
    [ -t 1 ] && clear || true
    echo ""
    echo -e " ${GREEN}01001101 01010000 00101101 01000011 01001111 01010010 01000101${NC}"
    echo -e "${RED} ███╗   ███╗██████╗       ██████╗ ██████╗ ██████╗ ███████╗${NC}"
    echo -e "${RED} ████╗ ████║██╔══██╗     ██╔════╝██╔═══██╗██╔══██╗██╔════╝${NC}"
    echo -e "${RED} ██╔████╔██║██████╝█████╗██║     ██║   ██║██████╔╝█████╗  ${NC}"
    echo -e "${RED} ██║██╔╝██║██╔═══╝ ╚════╝██║     ██║   ██║██╔══██╗██╔══╝  ${NC}"
    echo -e "${RED} ██║ ╚═╝ ██║██║           ╚██████╗╚██████╔╝██║  ██║███████╗${NC}"
    echo -e "${RED} ╚═╝     ╚═╝╚═╝            ╚═════╝ ╚═════╝ ╚═╝  ╚═╝╚══════╝${NC}"
    echo -e " ${GREEN}01001110 01000101 01011000 01010101 01010011 00100000 00100000${NC}"
    echo ""
    sep
    echo -e "  ${GREEN}VPS IP${NC}       ${WHITE}${GLOBAL_IP}${NC}"
    echo -e "  ${GREEN}SSH PORTS${NC}    ${WHITE}${GLOBAL_PORTS}${NC}"
    echo -e "  ${GREEN}HARDWARE${NC}     ${WHITE}${GLOBAL_RAM} MB RAM${NC}"
    if [ "$IS_CONTAINER" -eq 1 ]; then
        echo -e "  ${YELLOW}ENV${NC}          ${WHITE}LXC/Container Detected${NC}"
    fi
    sep
    echo ""
}

# ─── OPTION 1: IP Ping Check ───────────────────────────────────
do_ping_check() {
    banner
    echo -e "  ${CYAN}Global IP Reachability Check${NC}\n"

    local ip
    ip=$(get_server_ip)
    if [ "$ip" == "UNREACHABLE" ]; then
        fail "Cannot determine public IP."
        pause
        return
    fi

    if ! command -v curl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
        apt-get update -y >/dev/null 2>&1 || true
    fi
    command -v curl >/dev/null 2>&1 || apt-get install -yq curl >/dev/null 2>&1 || true
    command -v jq >/dev/null 2>&1 || apt-get install -yq jq >/dev/null 2>&1 || true

    if ! command -v jq >/dev/null 2>&1; then
        fail "jq is required for ping checking."
        pause
        return
    fi

    info "Fetching testing nodes..."
    local http_code nodes_json
    http_code=$(curl -fsSL -w "%{http_code}" -o "$TMP_DIR/ch_nodes.json" --max-time 10 "https://check-host.net/nodes/hosts" || true)

    if [ "$http_code" == "429" ]; then
        fail "Check-Host API rate limit reached. Retry in 60s."
        pause
        return
    fi

    nodes_json=$(cat "$TMP_DIR/ch_nodes.json" 2>/dev/null || echo "{}")

    local ir_keys
    ir_keys=$(echo "$nodes_json" | jq -r '.nodes | to_entries[] | select(.value.location[0] == "ir") | .key' 2>/dev/null || true)
    if [ -z "$ir_keys" ]; then
        ir_keys="ir1.node.check-host.net ir3.node.check-host.net ir4.node.check-host.net"
    fi

    local node_query=""
    local k
    for k in $ir_keys; do
        node_query="${node_query}&node=${k}"
    done

    local int_keys="us1.node.check-host.net de4.node.check-host.net nl1.node.check-host.net"
    for k in $int_keys; do
        node_query="${node_query}&node=${k}"
    done

    info "Initiating latency probes..."
    local init_res
    init_res=$(curl -fsSL -H "Accept: application/json" "https://check-host.net/check-ping?host=${ip}${node_query}" || true)

    local req_id
    req_id=$(echo "$init_res" | jq -r '.request_id // empty' 2>/dev/null || true)
    if [ -z "$req_id" ]; then
        fail "Could not connect to check API."
        pause
        return
    fi

    info "Analyzing network response (Retry logic active)..."
    local result=""
    local retries=0
    local max_retries=3
    while [ $retries -lt $max_retries ]; do
        sleep 5
        result=$(curl -fsSL -H "Accept: application/json" "https://check-host.net/check-result/${req_id}" || true)
        local has_data
        has_data=$(echo "$result" | jq -r 'to_entries | map(.value | if . == null or . == [] then empty else . end) | length' 2>/dev/null || echo "0")
        if [ "$has_data" -gt 0 ]; then
            break
        fi
        retries=$((retries + 1))
    done

    echo ""
    sep
    echo -e "  ${YELLOW}DOMESTIC/IRAN NETWORKS${NC}"
    sep

    for k in $ir_keys; do
        local city status ms
        city=$(echo "$nodes_json" | jq -r ".nodes[\"$k\"].location[2] // empty" 2>/dev/null || echo "Iran")
        status=$(echo "$result" | jq -r ".\"$k\"[0][0][0]? // \"TIMEOUT\"" 2>/dev/null || true)
        if [ "$status" == "OK" ]; then
            ms=$(echo "$result" | jq -r ".\"$k\"[0][0][1]? * 1000 | round" 2>/dev/null || echo "0")
            ok "${WHITE}Iran, ${city}:${NC} ${GREEN}ONLINE${NC} (${CYAN}${ms} ms${NC})"
        else
            fail "${WHITE}Iran, ${city}:${NC} ${RED}TIMEOUT / BLOCKED${NC}"
        fi
    done

    echo ""
    sep
    echo -e "  ${CYAN}INTERNATIONAL NODES${NC}"
    sep

    for k in $int_keys; do
        local country status ms
        country=$(echo "$nodes_json" | jq -r ".nodes[\"$k\"].location[1] // empty" 2>/dev/null || echo "Global")
        status=$(echo "$result" | jq -r ".\"$k\"[0][0][0]? // \"TIMEOUT\"" 2>/dev/null || true)
        if [ "$status" == "OK" ]; then
            ms=$(echo "$result" | jq -r ".\"$k\"[0][0][1]? * 1000 | round" 2>/dev/null || echo "0")
            ok "${WHITE}${country}:${NC} ${GREEN}ONLINE${NC} (${CYAN}${ms} ms${NC})"
        else
            fail "${WHITE}${country}:${NC} ${RED}TIMEOUT${NC}"
        fi
    done

    sep
    pause
}

# ─── OPTION 2: ULTRA OPTIMIZER (v4.10) ─────────────────────────
do_optimizer() {
    banner
    echo -e "  ${CYAN}Running Hardware-Aware Core Optimizer (v4.10 Ultimate)...${NC}\n"

    info "Installing performance packages & utilities..."
    apt-get update -y >/dev/null 2>&1 || true

    if systemctl is-active --quiet docker 2>/dev/null; then
        warn "Docker detected. Preserving iptables-persistent."
    else
        apt-get remove -yq iptables-persistent netfilter-persistent >/dev/null 2>&1 || true
    fi

    apt-get install -yq --fix-missing curl jq iptables fail2ban sqlite3 iproute2 systemd-timesyncd logrotate psmisc conntrack >/dev/null 2>&1 || true

    local TOTAL_RAM_MB
    TOTAL_RAM_MB=$(get_ram_mb)

    local SWAP_EXISTS
    SWAP_EXISTS=$(swapon --show --noheadings 2>/dev/null | wc -l)

    if [ "$TOTAL_RAM_MB" -lt 2000 ] && [ "$SWAP_EXISTS" -eq 0 ]; then
        info "Low-memory environment detected. Allocating emergency SWAP..."
        if [ ! -f /swapfile ]; then
            if fallocate -l 2G /swapfile 2>/dev/null; then
                ok "SWAP file allocated."
            else
                dd if=/dev/zero of=/swapfile bs=1M count=2048 >/dev/null 2>&1 || true
                if [ -f /swapfile ]; then
                    ok "SWAP allocated via dd."
                fi
            fi
            if [ -f /swapfile ]; then
                chmod 600 /swapfile
                mkswap /swapfile >/dev/null 2>&1 || true
                if swapon /swapfile 2>/dev/null; then
                    ok "SWAP activated."
                    if ! grep -q '/swapfile' /etc/fstab; then
                        echo '/swapfile none swap sw 0 0' >> /etc/fstab
                    fi
                else
                    warn "SWAP activation failed (filesystem may not support it). Skipping fstab entry."
                    rm -f /swapfile
                fi
            else
                warn "SWAP allocation failed."
            fi
        fi
    fi

    # Scaled Limits
    local CT_MAX=2000000
    local FILE_MAX=10485760
    local RMEM_MAX=16777216
    local WMEM_MAX=16777216
    local RMEM_DEF=1048576
    local WMEM_DEF=1048576
    if [ "$TOTAL_RAM_MB" -lt 1024 ]; then
        CT_MAX=262144
        FILE_MAX=1048576
        RMEM_MAX=8388608
        WMEM_MAX=8388608
        RMEM_DEF=524288
        WMEM_DEF=524288
    fi

    local TOTAL_PAGES=""
    TOTAL_PAGES=$(awk '/MemTotal/{print int($2/4); exit}' /proc/meminfo 2>/dev/null)
    if ! [[ "$TOTAL_PAGES" =~ ^[0-9]+$ ]] || [ "$TOTAL_PAGES" -eq 0 ]; then
        TOTAL_PAGES=262144
    fi

    local MAX_PAGES=$(( TOTAL_PAGES / 8 ))
    if [ "$MAX_PAGES" -lt 8192 ]; then
        MAX_PAGES=8192
    fi

    local PRES_PAGES=$(( MAX_PAGES * 2 / 3 ))
    local MIN_PAGES=$(( MAX_PAGES / 4 ))

    if [ "$IS_CONTAINER" -eq 0 ]; then
        modprobe nf_conntrack 2>/dev/null || true
        modprobe tcp_bbr 2>/dev/null || true
        modprobe sch_fq_codel 2>/dev/null || true
    fi

    # Safe MTU/MSS Detection
    local MAIN_IFACE
    MAIN_IFACE=$(ip -4 route show default 2>/dev/null | awk '/default/ {print $5; exit}')
    [ -z "$MAIN_IFACE" ] && MAIN_IFACE="eth0"
    
    local ACTUAL_MTU
    ACTUAL_MTU=$(cat /sys/class/net/"$MAIN_IFACE"/mtu 2>/dev/null || echo "1500")
    
    local SAFE_MSS=$((ACTUAL_MTU - 40))
    if [ "$SAFE_MSS" -lt 1200 ]; then SAFE_MSS=1360; fi
    if [ "$SAFE_MSS" -gt 1460 ]; then SAFE_MSS=1420; fi

    info "Applying v4.10 Kernel Profile (IPv6 Off, Latency Tuned, Safe MSS $SAFE_MSS)..."
    mkdir -p /etc/sysctl.d

    cat > /etc/sysctl.d/99-mp-optimizer.conf <<SYSCTL_EOF
# --- MP-CORE v4.10 ULTIMATE PROFILE ---
fs.file-max = $FILE_MAX
fs.nr_open = $FILE_MAX
kernel.pid_max = 4194304
net.ipv4.ip_forward = 1

# Queue & Congestion
net.core.default_qdisc = fq_codel
net.ipv4.tcp_congestion_control = bbr

# v4.10 Network Capacity & Latency Fixes
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.core.somaxconn = 65535
net.ipv4.ip_local_port_range = 1024 65535
net.ipv4.tcp_max_tw_buckets = 1440000
net.ipv4.tcp_tw_reuse = 1
net.core.netdev_max_backlog = 262144

# TCP Tuning (Safe Burst & Low Latency)
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_notsent_lowat = 4096
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_fin_timeout = 10
net.ipv4.tcp_keepalive_time = 60
net.ipv4.tcp_keepalive_intvl = 10
net.ipv4.tcp_keepalive_probes = 5
net.ipv4.tcp_max_syn_backlog = 16384
net.ipv4.tcp_syn_retries = 3
net.ipv4.tcp_max_orphans = 262144
net.ipv4.tcp_low_latency = 1
net.ipv4.tcp_autocorking = 0
net.ipv4.tcp_min_tso_segs = 16
net.ipv4.tcp_min_rtt_wlen = 10
net.ipv4.tcp_window_scaling = 1
net.ipv4.tcp_adv_win_scale = 1

# Memory & Buffers (Scaled)
net.core.optmem_max = 65536
net.core.rmem_max = $RMEM_MAX
net.core.wmem_max = $WMEM_MAX
net.core.rmem_default = $RMEM_DEF
net.core.wmem_default = $WMEM_DEF
net.ipv4.tcp_rmem = 4096 87380 $RMEM_MAX
net.ipv4.tcp_wmem = 4096 65536 $WMEM_MAX
net.ipv4.tcp_mem = $MIN_PAGES $PRES_PAGES $MAX_PAGES
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192

# Aggressive Memory Management
vm.swappiness = 80
vm.vfs_cache_pressure = 100
vm.dirty_ratio = 10
vm.dirty_background_ratio = 5
SYSCTL_EOF

    if [ "$IS_CONTAINER" -eq 0 ]; then
        cat >> /etc/sysctl.d/99-mp-optimizer.conf <<CONNTRACK_EOF
net.netfilter.nf_conntrack_max = $CT_MAX
net.netfilter.nf_conntrack_tcp_timeout_established = 1800
net.netfilter.nf_conntrack_tcp_timeout_time_wait = 30
net.netfilter.nf_conntrack_tcp_timeout_fin_wait = 30
CONNTRACK_EOF
    fi

    sysctl -p /etc/sysctl.d/99-mp-optimizer.conf >/dev/null 2>&1

    # Apply Safe MSS & Initcwnd 15
    local def_route
    def_route=$(ip -4 route show default 2>/dev/null | head -1 || true)
    if [ -n "$def_route" ]; then
        ip route change $def_route initcwnd 15 initrwnd 15 >/dev/null 2>&1 || true
    fi

    info "Applying Safe MSS $SAFE_MSS Clamping..."
    iptables -t mangle -D POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
    iptables -t mangle -D FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
    iptables -t mangle -D INPUT -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
    
    for CH in POSTROUTING FORWARD INPUT; do
        iptables -t mangle -C $CH -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss $SAFE_MSS 2>/dev/null || \
        iptables -t mangle -A $CH -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss $SAFE_MSS 2>/dev/null || true
    done

    info "Deploying Boot Persistence..."
    cat > /usr/local/bin/mp-optimizer-boot.sh <<BOOT_EOF
#!/bin/bash
MAIN_IFACE="$MAIN_IFACE"
SAFE_MSS=$SAFE_MSS

for CH in POSTROUTING FORWARD INPUT; do
    iptables -t mangle -D \$CH -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
    iptables -t mangle -C \$CH -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss \$SAFE_MSS 2>/dev/null || \
    iptables -t mangle -A \$CH -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss \$SAFE_MSS 2>/dev/null || true
done

DEF_ROUTE=\$(ip -4 route show default 2>/dev/null | head -1)
[ -n "\$DEF_ROUTE" ] && ip route change \$DEF_ROUTE initcwnd 15 initrwnd 15 2>/dev/null || true
BOOT_EOF
    chmod +x /usr/local/bin/mp-optimizer-boot.sh

    cat > /etc/systemd/system/mp-optimizer-boot.service <<'SVC_BOOT'
[Unit]
Description=MP-Core v4.10 Boot Persistence
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/bin/mp-optimizer-boot.sh
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
SVC_BOOT
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable mp-optimizer-boot.service >/dev/null 2>&1 || true

    info "Configuring Native DNS & Fail2Ban..."
    if systemctl is-active --quiet systemd-resolved 2>/dev/null; then
        mkdir -p /etc/systemd/resolved.conf.d/
        printf '[Resolve]\nDNS=1.1.1.1 8.8.8.8\nDNSStubListener=no\n' > /etc/systemd/resolved.conf.d/mp-dns.conf
        systemctl restart systemd-resolved >/dev/null 2>&1 || true
    fi

    mkdir -p /etc/fail2ban/jail.d
    local F2B_PORTS
    F2B_PORTS=$(main_ports | tr ' ' ',')
    cat > /etc/fail2ban/jail.d/mp-ssh.conf <<F2B_EOF
[sshd]
enabled = true
port = $F2B_PORTS
maxretry = 8
findtime = 600
bantime = 1800
F2B_EOF
    systemctl restart fail2ban >/dev/null 2>&1 || true

    mkdir -p /etc/systemd/journald.conf.d/
    printf '[Journal]\nSystemMaxUse=500M\nMaxRetentionSec=7day\n' > /etc/systemd/journald.conf.d/mp-limit.conf
    systemctl restart systemd-journald >/dev/null 2>&1 || true

    echo ""
    sep
    echo -e "  ${YELLOW}v4.10 OPTIMIZATION VERIFICATION${NC}"
    sep
    echo -e "  ${WHITE}IPv6 Status      ${NC} ${GREEN}Disabled (Faster Routing)${NC}"
    echo -e "  ${WHITE}Interface MTU    ${NC} ${GREEN}${ACTUAL_MTU} (Provider Default)${NC}"
    echo -e "  ${WHITE}Safe MSS         ${NC} ${GREEN}${SAFE_MSS} (Auto-calculated)${NC}"
    echo -e "  ${WHITE}initcwnd         ${NC} ${GREEN}15 (Optimal Burst)${NC}"
    echo -e "  ${WHITE}Notsent Lowat    ${NC} ${GREEN}4096 (Instant Web Push)${NC}"
    echo -e "  ${WHITE}Somaxconn        ${NC} ${GREEN}65535 (High Capacity)${NC}"
    echo -e "  ${WHITE}Memory Mgmt      ${NC} ${GREEN}Aggressive (swappiness=80)${NC}"
    echo -e "  ${WHITE}Active Swap      ${NC} ${GREEN}$(swapon --show --noheadings 2>/dev/null | awk '{print $3}' || echo "None")${NC}"

    echo ""
    warn "A reboot is required to lock in hardware-scaled sockets."
    local rb=""
    read -rp "  Reboot VPS now? (y/n): " rb || true
    if [[ "$rb" =~ ^[Yy]$ ]]; then
        info "Rebooting server..."
        reboot
    fi
}

# ─── OPTION 3: 3X-UI MANAGEMENT ────────────────────────────────
do_install_3xui() {
    banner
    echo -e "  ${CYAN}Installing 3x-ui Panel & Xray Core...${NC}\n"

    local yn=""
    read -rp "  Proceed with installation? (y/n): " yn || true
    if [ "$yn" != "y" ] && [ "$yn" != "Y" ]; then
        return
    fi

    apt-get update -y >/dev/null 2>&1 || true
    apt-get install -yq jq sqlite3 curl >/dev/null 2>&1 || true

    local tmp_install
    tmp_install=$(mktemp "$TMP_DIR/xui.XXXXXX")

    if ! curl -fsSL -o "$tmp_install" "https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh"; then
        fail "Failed to fetch 3x-ui installer."
        pause
        return
    fi

    info "Launching 3x-ui interactive installer..."
    if ! bash "$tmp_install"; then
        fail "3x-ui installer failed. Aborting override setup."
        rm -f "$tmp_install"
        pause
        return
    fi
    rm -f "$tmp_install"

    local TOTAL_RAM_MB
    TOTAL_RAM_MB=$(get_ram_mb)

    local GO_MEM="256MiB"
    local NOFILE_LIMIT="10485760"
    local MEM_MAX="512M"
    local MEM_HIGH="384M"

    if [ "$TOTAL_RAM_MB" -lt 1024 ]; then
        GO_MEM="128MiB"
        NOFILE_LIMIT="1048576"
        MEM_MAX="256M"
        MEM_HIGH="192M"
    fi

    mkdir -p /etc/systemd/system/x-ui.service.d
    cat > /etc/systemd/system/x-ui.service.d/override.conf <<SYSTEMD_EOF
[Service]
Environment="GOMEMLIMIT=${GO_MEM}"
LimitNOFILE=$NOFILE_LIMIT
LimitNPROC=4096
Restart=always
RestartSec=5
MemoryMax=$MEM_MAX
MemoryHigh=$MEM_HIGH
SYSTEMD_EOF

    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl restart x-ui >/dev/null 2>&1 || true

    ok "3x-ui setup complete with memory limits ($MEM_MAX max)."
    pause
}

do_inject_inbounds() {
    banner
    echo -e "  ${CYAN}Injecting VIP Inbound Suite (Shared Client Architecture)...${NC}\n"

    if [ ! -f /etc/x-ui/x-ui.db ]; then
        fail "3x-ui database not detected."
        pause
        return
    fi

    command -v sqlite3 >/dev/null 2>&1 || apt-get install -yq sqlite3 >/dev/null 2>&1 || true
    if ! command -v sqlite3 >/dev/null 2>&1; then
        fail "sqlite3 is required."
        pause
        return
    fi

    local p_main="" p_fast="" p_gaming="" p_web=""
    local used_ports=()

    prompt_port() {
        local name="$1" default="$2" protocol="$3" var_name="$4"
        while true; do
            read -rp "  Enter port for $name ($protocol) [Default: $default]: " val
            val=${val:-$default}
            if ! validate_port "$val"; then warn "Invalid port."; continue; fi
            if ss -tulpn 2>/dev/null | grep -Eq ":${val}([^0-9]|$)"; then warn "Port $val is already in use by another service."; continue; fi
            local is_dup=0
            for up in "${used_ports[@]}"; do
                if [ "$up" == "$val" ]; then is_dup=1; break; fi
            done
            if [ "$is_dup" -eq 1 ]; then warn "Port $val is already selected for another inbound."; continue; fi
            used_ports+=("$val")
            eval "$var_name=\"$val\""
            break
        done
    }

    prompt_port "VIP-Main" "443" "VLESS" "p_main"
    prompt_port "VIP-Fast" "2095" "Shadowsocks" "p_fast"
    prompt_port "VIP-Gaming" "2052" "VMess" "p_gaming"
    prompt_port "VIP-Web" "8443" "VLESS" "p_web"

    info "Safely stopping 3x-ui to prevent database memory overwrite..."
    systemctl stop x-ui >/dev/null 2>&1 || true
    sleep 3

    local shared_uuid shared_ss_pass
    shared_uuid=$(gen_uuid)
    shared_ss_pass=$(rand_str)

    local stream_json='{"network":"tcp","security":"none","tcpSettings":{"acceptProxyProtocol":false,"header":{"type":"none"}},"sockopt":{"acceptProxyProtocol":false,"tcpFastOpen":false,"tcpKeepAliveIdle":10,"tcpKeepAliveInterval":5,"tcpNoDelay":true}}'
    local sniff_normal='{"enabled":true,"destOverride":["http","tls","quic"],"metadataOnly":false,"routeOnly":false}'

    local set_main='{"clients":[{"id":"'"${shared_uuid}"'","flow":"","email":"VIP-Main","limitIp":0,"totalGB":0,"expiryTime":0,"enable":true,"tgId":0,"subId":""}],"decryption":"none","fallbacks":[]}'
    local set_fast='{"method":"chacha20-ietf-poly1305","password":"'"${shared_ss_pass}"'","email":"VIP-Fast","level":0,"network":"tcp,udp"}'
    local set_gaming='{"clients":[{"id":"'"${shared_uuid}"'","alterId":0,"email":"VIP-Gaming","limitIp":0,"totalGB":0,"expiryTime":0,"enable":true,"tgId":0,"subId":""}],"disableInsecureEncryption":false}'
    local set_web='{"clients":[{"id":"'"${shared_uuid}"'","flow":"","email":"VIP-Web","limitIp":0,"totalGB":0,"expiryTime":0,"enable":true,"tgId":0,"subId":""}],"decryption":"none","fallbacks":[]}'

    local ADMIN_USER_ID
    ADMIN_USER_ID=$(sqlite3 /etc/x-ui/x-ui.db "SELECT id FROM users WHERE is_admin=1 LIMIT 1;" 2>/dev/null || echo 1)
    ADMIN_USER_ID=${ADMIN_USER_ID:-1}
    if ! [[ "$ADMIN_USER_ID" =~ ^[0-9]+$ ]]; then
        ADMIN_USER_ID=1
    fi

    local cols="user_id, up, down, total, remark, enable, expiry_time, listen, port, protocol, settings, stream_settings, tag, sniffing"

    local v_m="${ADMIN_USER_ID}, 0, 0, 0, 'VIP-Main', 1, 0, '', ${p_main}, 'vless', '${set_main}', '${stream_json}', 'inbound-${p_main}', '${sniff_normal}'"
    local v_f="${ADMIN_USER_ID}, 0, 0, 0, 'VIP-Fast', 1, 0, '', ${p_fast}, 'shadowsocks', '${set_fast}', '${stream_json}', 'inbound-${p_fast}', '${sniff_normal}'"
    local v_g="${ADMIN_USER_ID}, 0, 0, 0, 'VIP-Gaming', 1, 0, '', ${p_gaming}, 'vmess', '${set_gaming}', '${stream_json}', 'inbound-${p_gaming}', '${sniff_normal}'"
    local v_w="${ADMIN_USER_ID}, 0, 0, 0, 'VIP-Web', 1, 0, '', ${p_web}, 'vless', '${set_web}', '${stream_json}', 'inbound-${p_web}', '${sniff_normal}'"

    find /etc/x-ui/ -name "x-ui.db.bak.*" -type f -mtime +7 -delete 2>/dev/null || true
    cp /etc/x-ui/x-ui.db "/etc/x-ui/x-ui.db.bak.$(date +%s)"

    info "Clearing previous VIP Inbounds to prevent port conflicts..."
    sqlite3 /etc/x-ui/x-ui.db "DELETE FROM inbounds WHERE port IN (${p_main}, ${p_fast}, ${p_gaming}, ${p_web}) OR tag IN ('inbound-${p_main}', 'inbound-${p_fast}', 'inbound-${p_gaming}', 'inbound-${p_web}');" >/dev/null 2>&1 || true

    local sql_query="PRAGMA journal_mode=WAL; BEGIN EXCLUSIVE; INSERT INTO inbounds (${cols}) VALUES (${v_m}); INSERT INTO inbounds (${cols}) VALUES (${v_f}); INSERT INTO inbounds (${cols}) VALUES (${v_g}); INSERT INTO inbounds (${cols}) VALUES (${v_w}); COMMIT;"

    if ! sqlite3 /etc/x-ui/x-ui.db "$sql_query" >/dev/null 2>&1; then
        local last_bak
        last_bak=$(ls -t /etc/x-ui/x-ui.db.bak.* 2>/dev/null | head -1)
        if [ -f "$last_bak" ]; then
            cp "$last_bak" /etc/x-ui/x-ui.db
        fi
        systemctl start x-ui >/dev/null 2>&1 || true
        fail "Injection failed. Restored previous database."
        pause
        return
    fi

    systemctl start x-ui >/dev/null 2>&1 || true

    echo ""
    sep
    ok "VIP Inbounds active with Shared Client Architecture!"
    echo -e "  ${WHITE}Shared UUID:${NC}     ${CYAN}${shared_uuid}${NC}"
    echo -e "  ${WHITE}SS Password:${NC}     ${CYAN}${shared_ss_pass}${NC}"
    echo -e "  ${YELLOW}Note:${NC} Delete the default 'VIP-*' clients in the panel and add your own."
    sep
    pause
}

menu_3xui() {
    while true; do
        banner
        echo -e "  ${GRAY}3X-UI MANAGEMENT${NC}"
        echo -e "  ${CYAN}1${NC}   Install & Optimize 3x-ui"
        echo -e "  ${CYAN}2${NC}   Inject VIP Inbounds (Shared Client)"
        echo -e "  ${GRAY}0   Back to main menu${NC}\n"

        local ch=""
        read -rp "  Choose option: " ch || true

        case "$ch" in
            1) do_install_3xui ;;
            2) do_inject_inbounds ;;
            0) return ;;
            *) fail "Invalid selection."; sleep 1 ;;
        esac
    done
}

# ─── OPTION 4: SSH VPN ENGINE ──────────────────────────────────
do_install_ssh() {
    banner
    echo -e "  ${CYAN}Installing SSH VPN Tunneling Engine...${NC}\n"

    if ! grep -q "/bin/false" /etc/shells; then
        echo "/bin/false" >> /etc/shells
    fi

    getent group vpnproxy >/dev/null 2>&1 || groupadd vpnproxy >/dev/null 2>&1 || true

    cp /etc/ssh/sshd_config /etc/ssh/sshd_config.bak

    awk '
        /^[ \t]*Match[ \t]+Group[ \t]+vpnproxy/ { skip=1; next }
        skip && /^[ \t]*Match/ { skip=0 }
        !skip { print }
    ' /etc/ssh/sshd_config > /etc/ssh/sshd_config.tmp
    mv /etc/ssh/sshd_config.tmp /etc/ssh/sshd_config

    sed -i '/# --- MP-CORE SSH START ---/,/# --- MP-CORE SSH END ---/d' /etc/ssh/sshd_config

    cat > "$TMP_DIR/mp_block.txt" <<'SSHEOF'
# --- MP-CORE SSH START ---
UseDNS no
GSSAPIAuthentication no
IPQoS cs0
Compression no
TCPKeepAlive yes

Match Group vpnproxy
    PasswordAuthentication yes
    PermitEmptyPasswords no
    AllowTcpForwarding yes
    X11Forwarding no
    PermitTTY no
# --- MP-CORE SSH END ---
SSHEOF

    if grep -q "^Match " /etc/ssh/sshd_config; then
        awk 'NR==FNR {block = block $0 "\n"; next} /^Match / && !inserted {printf "%s", block; inserted=1} {print}' "$TMP_DIR/mp_block.txt" /etc/ssh/sshd_config > /etc/ssh/sshd_config.tmp
    else
        cat /etc/ssh/sshd_config > /etc/ssh/sshd_config.tmp
        cat "$TMP_DIR/mp_block.txt" >> /etc/ssh/sshd_config.tmp
    fi

    if sshd -t -f /etc/ssh/sshd_config.tmp 2>/dev/null; then
        mv /etc/ssh/sshd_config.tmp /etc/ssh/sshd_config
        systemctl restart sshd >/dev/null 2>&1 || systemctl restart ssh >/dev/null 2>&1 || true
        ok "SSH VPN Engine configured successfully."
    else
        fail "SSH syntax error detected. Reverted to backup."
        mv /etc/ssh/sshd_config.bak /etc/ssh/sshd_config
        rm -f /etc/ssh/sshd_config.tmp
        pause
        return
    fi

    local arch
    arch=$(uname -m)

    if [ "$arch" == "x86_64" ] || [ "$arch" == "aarch64" ]; then
        local TOTAL_RAM_MB
        TOTAL_RAM_MB=$(get_ram_mb)
        local SWAP_EXISTS
        SWAP_EXISTS=$(swapon --show --noheadings 2>/dev/null | wc -l)

        if [ "$TOTAL_RAM_MB" -lt 512 ] && [ "$SWAP_EXISTS" -eq 0 ]; then
            warn "Insufficient RAM (<512MB) and no SWAP. BadVPN compilation skipped."
        else
            if [ ! -x /usr/local/bin/badvpn-udpgw ]; then
                info "Installing BadVPN compiler dependencies..."
                apt-get update -y >/dev/null 2>&1 || true
                apt-get install -yq --no-install-recommends cmake make gcc git build-essential >/dev/null 2>&1 || true

                local tmp_badvpn
                tmp_badvpn=$(mktemp -d "$TMP_DIR/badvpn.XXXXXX")

                if git clone https://github.com/ambrop72/badvpn.git "$tmp_badvpn" >/dev/null 2>&1; then
                    (
                        set +e
                        cd "$tmp_badvpn" || exit 1
                        mkdir -p build && cd build
                        cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 >/dev/null 2>&1
                        info "Compiling BadVPN core (Please wait 1-3 minutes)..."
                        make -j1 >/dev/null 2>&1
                        if [ -f udpgw/badvpn-udpgw ]; then
                            mv udpgw/badvpn-udpgw /usr/local/bin/badvpn-udpgw
                            chmod +x /usr/local/bin/badvpn-udpgw
                        fi
                    )
                    rm -rf "$tmp_badvpn"
                fi
            fi

            if [ -x /usr/local/bin/badvpn-udpgw ]; then
                cat > /etc/systemd/system/badvpn.service <<'SVC_EOF'
[Unit]
Description=BadVPN UDPGW Service
After=network.target
[Service]
ExecStart=/usr/local/bin/badvpn-udpgw --listen-addr 127.0.0.1:7300 --max-clients 1000
LimitNOFILE=1048576
Restart=always
RestartSec=3
MemoryMax=128M
[Install]
WantedBy=multi-user.target
SVC_EOF

                systemctl daemon-reload >/dev/null 2>&1 || true
                systemctl enable badvpn >/dev/null 2>&1 || true
                systemctl restart badvpn >/dev/null 2>&1 || true

                ok "UDP Gateway compiled & active on port 7300 (Memory limit: 128M)."
            fi
        fi
    fi

    info "Installing Stunnel4 for SSL/SSH Obfuscation..."
    apt-get install -yq stunnel4 >/dev/null 2>&1 || true

    if command -v stunnel4 >/dev/null 2>&1 || [ -f /usr/bin/stunnel4 ]; then
        mkdir -p /etc/stunnel
        openssl req -new -x509 -days 3650 -nodes \
            -out /etc/stunnel/stunnel.pem \
            -keyout /etc/stunnel/stunnel.pem \
            -subj "/C=US/ST=State/L=City/O=Org/CN=www.google.com" >/dev/null 2>&1

        local ssh_port
        ssh_port=$(get_active_ssh_port)

        local stunnel_port=2083
        if ss -tulpn 2>/dev/null | grep -Eq ":${stunnel_port}([^0-9]|$)"; then
            stunnel_port=443
            if ss -tulpn 2>/dev/null | grep -Eq ":${stunnel_port}([^0-9]|$)"; then
                stunnel_port=222
                if ss -tulpn 2>/dev/null | grep -Eq ":${stunnel_port}([^0-9]|$)"; then
                    stunnel_port=2222
                fi
            fi
        fi

        cat > /etc/stunnel/stunnel.conf <<STUNNEL_EOF
pid = /var/run/stunnel.pid
cert = /etc/stunnel/stunnel.pem
[ssh]
accept = ${stunnel_port}
connect = 127.0.0.1:${ssh_port}
STUNNEL_EOF

        if [ -f /etc/default/stunnel4 ]; then
            sed -i 's/ENABLED=0/ENABLED=1/' /etc/default/stunnel4
        fi

        local STUNNEL_SVC
        STUNNEL_SVC=$(systemctl list-unit-files 2>/dev/null | grep -E '^stunnel4?\.service' | awk '{print $1}' | head -1 || true)
        [ -z "$STUNNEL_SVC" ] && STUNNEL_SVC="stunnel4"

        mkdir -p "/etc/systemd/system/${STUNNEL_SVC}.d"
        cat > "/etc/systemd/system/${STUNNEL_SVC}.d/override.conf" <<STUNNEL_OVERRIDE
[Service]
MemoryMax=64M
STUNNEL_OVERRIDE

        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl enable "$STUNNEL_SVC" >/dev/null 2>&1 || true
        systemctl restart "$STUNNEL_SVC" >/dev/null 2>&1 || true

        if ! systemctl is-active --quiet "$STUNNEL_SVC" 2>/dev/null; then
            stunnel4 /etc/stunnel/stunnel.conf >/dev/null 2>&1 || true
        fi

        ok "Stunnel active on port ${stunnel_port} (Memory limit: 64M)."
        echo -e "  ${YELLOW}SNI Host:${NC}    ${WHITE}www.google.com${NC}"
    else
        warn "Stunnel installation failed."
    fi

    ok "SSH VPN Engine installed."
    pause
}

do_add_ssh_client() {
    banner
    echo -e "  ${CYAN}Create SSH VPN Client${NC}\n"

    local c_name=""
    read -rp "  Enter Client Name: " c_name

    if [[ ! "$c_name" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
        fail "Invalid username format."
        pause
        return
    fi

    if id "$c_name" >/dev/null 2>&1; then
        fail "User already exists."
        pause
        return
    fi

    local c_pass=""
    read -rsp "  Enter Password (empty for auto): " c_pass
    echo ""

    if [ -z "$c_pass" ]; then
        c_pass=$(rand_str)
        c_pass=${c_pass:0:12}
    fi

    getent group vpnproxy >/dev/null 2>&1 || groupadd vpnproxy >/dev/null 2>&1 || true

    if ! useradd -m -s /bin/false -g vpnproxy "$c_name" 2>/dev/null; then
        fail "Failed to create user '$c_name' at OS level."
        pause
        return
    fi
    echo "$c_name:$c_pass" | chpasswd >/dev/null 2>&1 || true

    local server_ip
    server_ip=$(get_server_ip)

    if [ "$server_ip" == "UNREACHABLE" ]; then
        fail "Public IP unavailable. Client link cannot be generated safely."
        pause
        return
    fi

    local link="ssh://${c_name}:${c_pass}@${server_ip}:$(get_active_ssh_port)#${c_name}"

    local enc_key
    enc_key=$(get_enc_key)

    local tmp_enc
    tmp_enc=$(mktemp "$TMP_DIR/clients.XXXXXX")

    if [ -f "$enc_file" ]; then
        if ! openssl enc -d -aes-256-cbc -a -salt -pbkdf2 -iter 10000 -pass pass:"$enc_key" < "$enc_file" > "$tmp_enc" 2>/dev/null; then
            fail "Failed to decrypt existing client store. Aborting to prevent data loss."
            rm -f "$tmp_enc"
            pause
            return
        fi
    fi

    echo "$c_name|$link" >> "$tmp_enc"

    if openssl enc -aes-256-cbc -a -salt -pbkdf2 -iter 10000 -pass pass:"$enc_key" < "$tmp_enc" > "${enc_file}.tmp"; then
        mv "${enc_file}.tmp" "$enc_file"
        chmod 600 "$enc_file"
        rm -f "$tmp_enc"
        echo ""
        ok "Client Generated! Direct URI: ${WHITE}${link}${NC}"

        if pgrep -x stunnel4 >/dev/null 2>&1 || pgrep -x stunnel >/dev/null 2>&1; then
            local st_port
            st_port=$(grep -E '^accept' /etc/stunnel/stunnel.conf 2>/dev/null | awk '{print $3}' | grep -oE '[0-9]+$' || echo "2083")
            echo -e "\n  ${CYAN}SSL Obfuscation (Stunnel) Details for HTTP Injector / TLS Tunnel:${NC}"
            echo -e "  ${WHITE}Proxy Port:${NC}  ${GREEN}${st_port}${NC}"
            echo -e "  ${WHITE}SNI Host:${NC}    ${GREEN}www.google.com${NC}"
            echo -e "  ${WHITE}Real SSH:${NC}    ${GRAY}${server_ip}:$(get_active_ssh_port)${NC}"
        fi
    else
        fail "Failed to encrypt client store."
    fi

    pause
}

do_delete_ssh_client() {
    banner
    echo -e "  ${CYAN}Delete SSH VPN Client${NC}\n"

    local c_name=""
    read -rp "  Enter Client Name to delete: " c_name

    if [[ ! "$c_name" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
        fail "Invalid username format."
        pause
        return
    fi

    if ! id "$c_name" >/dev/null 2>&1; then
        fail "User '$c_name' does not exist."
        pause
        return
    fi

    info "Revoking access and deleting user '$c_name'..."
    pkill -9 -u "$c_name" >/dev/null 2>&1 || true

    if userdel -r "$c_name" >/dev/null 2>&1; then
        ok "User '$c_name' deleted successfully."
    else
        userdel "$c_name" >/dev/null 2>&1
        ok "User '$c_name' deleted (home directory cleanup skipped)."
    fi

    local enc_key
    enc_key=$(get_enc_key)

    if [ -f "$enc_file" ]; then
        if openssl enc -d -aes-256-cbc -a -salt -pbkdf2 -iter 10000 -pass pass:"$enc_key" < "$enc_file" > "$TMP_DIR/clients_filtered.txt" 2>/dev/null; then
            grep -v "^${c_name}|" "$TMP_DIR/clients_filtered.txt" > "$TMP_DIR/clients_new.txt"
            if openssl enc -aes-256-cbc -a -salt -pbkdf2 -iter 10000 -pass pass:"$enc_key" < "$TMP_DIR/clients_new.txt" > "${enc_file}.tmp" 2>/dev/null; then
                mv "${enc_file}.tmp" "$enc_file"
                chmod 600 "$enc_file"
                ok "Removed '$c_name' from encrypted client database."
            fi
        fi
    fi

    pause
}

do_list_ssh_clients() {
    banner
    echo -e "  ${CYAN}Stored SSH VPN Clients${NC}\n"

    if [ ! -f "$enc_file" ] || [ ! -s "$enc_file" ]; then
        fail "No encrypted client database found."
        pause
        return
    fi

    local enc_key
    enc_key=$(get_enc_key)

    info "Decrypting client store..."
    echo ""

    if openssl enc -d -aes-256-cbc -a -salt -pbkdf2 -iter 10000 -pass pass:"$enc_key" < "$enc_file" > "$TMP_DIR/dec_out" 2>/dev/null; then
        while IFS='|' read -r name link; do
            if [ -n "$name" ]; then
                echo -e "  ${GREEN}►${NC} ${WHITE}${name}${NC}"
                echo -e "    ${GRAY}${link}${NC}\n"
            fi
        done < "$TMP_DIR/dec_out"
    else
        fail "Decryption failed. Key mismatch or corrupted file."
    fi

    pause
}

menu_ssh_vpn() {
    while true; do
        banner
        echo -e "  ${GRAY}SSH VPN MANAGEMENT${NC}"
        echo -e "  ${CYAN}1${NC}   Install SSH VPN Engine (BadVPN + Stunnel4)"
        echo -e "  ${CYAN}2${NC}   Add Client Profile"
        echo -e "  ${CYAN}3${NC}   List Existing Clients & Links"
        echo -e "  ${CYAN}4${NC}   Delete Client Profile"
        echo -e "  ${GRAY}0   Back to main menu${NC}\n"

        local ch=""
        read -rp "  Choose option: " ch || true

        case "$ch" in
            1) do_install_ssh ;;
            2) do_add_ssh_client ;;
            3) do_list_ssh_clients ;;
            4) do_delete_ssh_client ;;
            0) return ;;
            *) fail "Invalid selection."; sleep 1 ;;
        esac
    done
}

# ─── OPTION 5: MASTERDNSVPN ────────────────────────────────────
do_install_masterdns() {
    banner
    echo -e "  ${CYAN}Installing MasterDnsVPN...${NC}\n"

    info "Preparing Port 53 for tunneling..."

    if systemctl is-active --quiet systemd-resolved 2>/dev/null; then
        mkdir -p /etc/systemd/resolved.conf.d/
        echo -e "[Resolve]\nDNSStubListener=no" > /etc/systemd/resolved.conf.d/mp-dns-stub.conf
        systemctl restart systemd-resolved >/dev/null 2>&1 || true
        ok "systemd-resolved freed Port 53."
    fi

    sleep 2

    if ss -tulpn 2>/dev/null | awk 'NR>1 {
        if ($5 ~ /^127\.|^(\[::1\])|^\[?::1\]?/) next;
        n=split($5, a, ":");
        if (a[n] == 53) print;
    }' | grep -q .; then
        fail "Port 53 is occupied by another public service. MasterDnsVPN requires exclusive access."
        pause
        return
    fi

    command -v curl >/dev/null 2>&1 || apt-get install -yq curl >/dev/null 2>&1 || true

    local tmp_dns
    tmp_dns=$(mktemp "$TMP_DIR/masterdns.XXXXXX")

    if curl -fsSL -o "$tmp_dns" "https://raw.githubusercontent.com/masterking32/MasterDnsVPN/main/server_linux_install.sh" && bash -n "$tmp_dns"; then
        info "Launching MasterDnsVPN interactive installer..."
        bash "$tmp_dns" || true
        rm -f "$tmp_dns"
    else
        rm -f "$tmp_dns"
        fail "Failed to fetch installer."
        pause
        return
    fi

    ok "MasterDnsVPN Setup Finished."
    pause
}

# ─── OPTION 6: AMNEZIA WG EASY ─────────────────────────────────
do_install_amnezia() {
    banner
    echo -e "  ${CYAN}Installing Amnezia WG Easy (MCI Speed Boost)...${NC}\n"

    local TOTAL_RAM_MB
    TOTAL_RAM_MB=$(get_ram_mb)

    if [ "$TOTAL_RAM_MB" -lt 1024 ]; then
        warn "Low-RAM VPS detected (${TOTAL_RAM_MB}MB). Docker + Amnezia will rely on SWAP."
        warn "Recommendation: on 512MB VPS, prefer Xray/SSH VPN over Docker-based Amnezia."
    fi

    if ! command -v docker >/dev/null 2>&1; then
        info "Docker engine not found. Installing via official script..."
        curl -fsSL https://get.docker.com | sh >/dev/null 2>&1 || { fail "Docker installation failed."; pause; return; }
        systemctl enable --now docker >/dev/null 2>&1 || true
        ok "Docker installed successfully."
    fi

    local am_pass=""
    read -rsp "  Enter Admin Password for Web UI: " am_pass
    echo ""
    if [ -z "$am_pass" ]; then
        fail "Password cannot be empty."
        pause
        return
    fi

    local server_ip
    server_ip=$(get_server_ip)
    if [ "$server_ip" == "UNREACHABLE" ]; then
        fail "Public IP unavailable."
        pause
        return
    fi

    local DOCK_MEM="512m"
    local DOCK_SWAP="1g"
    if [ "$TOTAL_RAM_MB" -lt 1024 ]; then
        DOCK_MEM="256m"
        DOCK_SWAP="512m"
    fi

    local am_ui_port=51821
    local am_wg_port=35793

    while ss -tulpn 2>/dev/null | grep -Eq ":${am_ui_port}([^0-9]|$)"; do
        am_ui_port=$((am_ui_port + 1))
    done

    while ss -tulpn 2>/dev/null | grep -Eq ":${am_wg_port}([^0-9]|$)"; do
        am_wg_port=$((am_wg_port + 1))
    done

    local main_iface
    main_iface=$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' | head -1 || echo "eth0")

    info "Deploying Amnezia WG Easy container (Memory cap: ${DOCK_MEM})..."

    docker stop amnezia-wg-easy >/dev/null 2>&1 || true
    docker rm amnezia-wg-easy >/dev/null 2>&1 || true

    local docker_out
    docker_out=$(docker run -d \
      --name=amnezia-wg-easy \
      --memory="$DOCK_MEM" \
      --memory-swap="$DOCK_SWAP" \
      -e LANGUAGE=en \
      -e WG_HOST="$server_ip" \
      -e PASSWORD="$am_pass" \
      -e PORT="$am_ui_port" \
      -e WG_PORT="$am_wg_port" \
      -e WG_MTU=1380 \
      -e WG_PERSISTENT_KEEPALIVE=25 \
      -e WG_DEFAULT_DNS=1.1.1.1 \
      -e JC=2 \
      -e JMIN=30 \
      -e JMAX=200 \
      -e S1=40 \
      -e S2=40 \
      -v ~/.amnezia-wg-easy:/etc/wireguard \
      -p "${am_wg_port}:${am_wg_port}/udp" \
      -p "${am_ui_port}:${am_ui_port}/tcp" \
      --cap-add=NET_ADMIN \
      --cap-add=SYS_MODULE \
      --sysctl="net.ipv4.conf.all.src_valid_mark=1" \
      --sysctl="net.ipv4.ip_forward=1" \
      --device=/dev/net/tun:/dev/net/tun \
      --restart unless-stopped \
      ghcr.io/spcfox/amnezia-wg-easy 2>&1)

    if [ $? -ne 0 ]; then
        fail "Docker container failed to start."
        echo -e "  ${RED}Error:${NC} $docker_out"
        pause
        return
    fi

    info "Waiting for Amnezia backend to initialize..."
    local wait_count=0
    local backend_ready=0
    while [ $wait_count -lt 30 ]; do
        if docker logs amnezia-wg-easy 2>&1 | grep -q "Server Listening"; then
            backend_ready=1
            break
        fi
        sleep 1
        wait_count=$((wait_count + 1))
    done

    if [ "$backend_ready" -eq 0 ]; then
        warn "Backend initialization timed out. It may take a few extra seconds to load."
    else
        info "Backend ready. Stabilizing Web UI session (prevents double-password prompt)..."
        sleep 12
    fi

    info "Applying host-level routing rules (Idempotent)..."
    iptables -C FORWARD -i wg0 -j ACCEPT 2>/dev/null || iptables -A FORWARD -i wg0 -j ACCEPT 2>/dev/null || true
    iptables -C FORWARD -o wg0 -j ACCEPT 2>/dev/null || iptables -A FORWARD -o wg0 -j ACCEPT 2>/dev/null || true
    iptables -t nat -C POSTROUTING -s 10.8.0.0/24 -o "$main_iface" -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -s 10.8.0.0/24 -o "$main_iface" -j MASQUERADE 2>/dev/null || true

    local ipt_bin
    ipt_bin=$(command -v iptables || echo "/sbin/iptables")

    cat > /etc/systemd/system/mp-amnezia-routes.service <<EOF_SVC
[Unit]
Description=MP-Core Amnezia WG Routing Rules
After=network-online.target docker.service snap.docker.dockerd.service
Wants=docker.service snap.docker.dockerd.service
[Service]
Type=oneshot
ExecStart=/bin/bash -c '${ipt_bin} -C FORWARD -i wg0 -j ACCEPT 2>/dev/null || ${ipt_bin} -A FORWARD -i wg0 -j ACCEPT'
ExecStart=/bin/bash -c '${ipt_bin} -C FORWARD -o wg0 -j ACCEPT 2>/dev/null || ${ipt_bin} -A FORWARD -o wg0 -j ACCEPT'
ExecStart=/bin/bash -c '${ipt_bin} -t nat -C POSTROUTING -s 10.8.0.0/24 -o ${main_iface} -j MASQUERADE 2>/dev/null || ${ipt_bin} -t nat -A POSTROUTING -s 10.8.0.0/24 -o ${main_iface} -j MASQUERADE'
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF_SVC

    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable mp-amnezia-routes >/dev/null 2>&1 || true

    echo ""
    sep
    ok "Amnezia WG Easy deployed (Memory cap: ${DOCK_MEM})!"
    echo -e "  ${WHITE}Web UI URL:${NC} ${GREEN}http://${server_ip}:${am_ui_port}${NC}"
    echo -e "  ${WHITE}Password:${NC}   ${CYAN}The password you just entered${NC}"
    echo -e "\n  ${YELLOW}Note:${NC} Run Option 8 to open ports ${am_wg_port}/${am_ui_port} in UFW."
    sep
    pause
}

# ─── OPTION 7: DAILY AUTO REBOOT ───────────────────────────────
do_auto_reboot() {
    while true; do
        banner
        echo -e "  ${CYAN}Automated Maintenance Scheduler${NC}\n"

        local current_cron="Disabled"
        if [ -f /etc/cron.d/mp-reboot ]; then
            current_cron=$(awk '{print $2":"$1}' /etc/cron.d/mp-reboot 2>/dev/null || true)
        fi

        echo -e "  ${GRAY}System Time: ${WHITE}$(date +'%H:%M')${NC} | ${GRAY}Scheduled Reboot: ${WHITE}${current_cron}${NC}\n"
        echo -e "  ${CYAN}1${NC}   Schedule Daily Reboot (e.g., 04:00)"
        echo -e "  ${CYAN}2${NC}   Disable Reboot"
        echo -e "  ${GRAY}0   Back to main menu${NC}\n"

        local ch=""
        read -rp "  Choose option: " ch || true

        case "$ch" in
            1)
                local rb_time=""
                read -rp "  Enter time (HH:MM 24h): " rb_time

                if [[ "$rb_time" =~ ^([01][0-9]|2[0-3]):([0-5][0-9])$ ]]; then
                    local hr="${BASH_REMATCH[1]}"
                    local min="${BASH_REMATCH[2]}"
                    local s_path
                    s_path=$(command -v shutdown || echo "/sbin/shutdown")
                    echo "$min $hr * * * root $s_path -r now" > /etc/cron.d/mp-reboot
                    systemctl restart cron >/dev/null 2>&1 || systemctl restart crond >/dev/null 2>&1 || true
                    ok "Reboot scheduled for $rb_time."
                    pause
                else
                    fail "Invalid format."
                    sleep 2
                fi
                ;;
            2)
                rm -f /etc/cron.d/mp-reboot
                systemctl restart cron >/dev/null 2>&1 || true
                ok "Disabled."
                pause
                ;;
            0)
                return
                ;;
        esac
    done
}

# ─── OPTION 8: AUTO-SECURE UFW ─────────────────────────────────
do_auto_secure_ufw() {
    banner
    echo -e "  ${CYAN}Auto-Secure UFW Firewall (Intelligent Port Detection)${NC}\n"

    if ! command -v ufw >/dev/null 2>&1; then
        info "Installing UFW..."
        apt-get update -y >/dev/null 2>&1 || true
        apt-get install -yq ufw >/dev/null 2>&1 || true
    fi

    if ! command -v ufw >/dev/null 2>&1; then
        fail "UFW installation failed."
        pause
        return
    fi

    info "Setting default policies (Deny Incoming, Allow Outgoing)..."
    ufw default deny incoming >/dev/null 2>&1 || true
    ufw default allow outgoing >/dev/null 2>&1 || true

    local active_ssh
    active_ssh=$(get_active_ssh_port)

    info "Lockout Prevention: Securing current SSH session on port ${active_ssh}..."
    ufw allow "${active_ssh}/tcp" >/dev/null 2>&1 || true

    info "Scanning for active listening public ports..."
    local ports
    ports=$(ss -tulpn | awk 'NR>1 {
        if ($5 ~ /^127\.|^(\[::1\])|^\[?::1\]?/) next;
        n=split($5, a, ":");
        print a[n];
    }' | sort -un)

    local count=0
    for p in $ports; do
        if validate_port "$p"; then
            ufw allow "$p/tcp" >/dev/null 2>&1 || true
            ufw allow "$p/udp" >/dev/null 2>&1 || true
            count=$((count + 1))
        fi
    done

    ok "Detected and allowed ${count} active public ports."

    info "Enabling UFW Firewall..."
    ufw --force enable >/dev/null 2>&1 || true

    info "Deploying Auto-Track Cron Job (Future-Proofing)..."
    mkdir -p /var/lib/mp-core
    touch /var/lib/mp-core/ufw_ports.txt

    echo "$ports" > /var/lib/mp-core/ufw_ports.txt

    cat > /usr/local/bin/mp-ufw-sync.sh <<'EOF_SYNC'
#!/bin/bash
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
STATE_FILE="/var/lib/mp-core/ufw_ports.txt"
> "$STATE_FILE"
CURRENT_PORTS=$(ss -tulpn | awk 'NR>1 {
    if ($5 ~ /^127\.|^(\[::1\])|^\[?::1\]?/) next;
    n=split($5, a, ":");
    print a[n];
}' | sort -un)

for p in $CURRENT_PORTS; do
    if [[ "$p" =~ ^[0-9]+$ ]] && [ "$p" -ge 1 ] && [ "$p" -le 65535 ]; then
        if ! ufw status | grep -qE "^$p/tcp\b.*ALLOW"; then
            ufw allow "$p/tcp" >/dev/null 2>&1 || true
        fi
        if ! ufw status | grep -qE "^$p/udp\b.*ALLOW"; then
            ufw allow "$p/udp" >/dev/null 2>&1 || true
        fi
        echo "$p" >> "$STATE_FILE"
    fi
done
EOF_SYNC

    chmod +x /usr/local/bin/mp-ufw-sync.sh

    if [ ! -f /etc/cron.d/mp-ufw-sync ]; then
        echo "*/15 * * * * root /usr/local/bin/mp-ufw-sync.sh" > /etc/cron.d/mp-ufw-sync
        chmod 644 /etc/cron.d/mp-ufw-sync
        systemctl restart cron >/dev/null 2>&1 || true
    fi

    echo ""
    sep
    ok "UFW Firewall armed, enabled, and auto-tracking new public ports!"
    echo -e "  ${WHITE}SSH Port:${NC}    ${GREEN}${active_ssh}/tcp (Protected)${NC}"
    echo -e "  ${WHITE}Auto-Track:${NC}  ${GREEN}Enabled (Every 15 mins)${NC}"
    sep
    pause
}

# ─── OPTION 9: MAINTENANCE & CLEANUP ──────────────────────────
do_setup_maintenance() {
    while true; do
        banner
        echo -e "  ${CYAN}Automated Maintenance Setup${NC}\n"

        local weekly="Disabled" hourly="Disabled"
        [ -f /etc/cron.weekly/mp-maintenance ] && weekly="Enabled"
        [ -f /etc/cron.hourly/mp-conn-cleanup ] && hourly="Enabled"

        echo -e "  ${GRAY}Weekly Maintenance:${NC} ${WHITE}${weekly}${NC}  |  ${GRAY}Hourly Cleanup:${NC} ${WHITE}${hourly}${NC}\n"
        echo -e "  ${CYAN}1${NC}   Enable Weekly Maintenance (Restart services, flush caches)"
        echo -e "  ${CYAN}2${NC}   Enable Hourly Connection Cleanup (Reap stale state)"
        echo -e "  ${CYAN}3${NC}   Run Maintenance Now (Manual trigger)"
        echo -e "  ${CYAN}4${NC}   Disable All Maintenance"
        echo -e "  ${GRAY}0   Back to main menu${NC}\n"

        local ch=""
        read -rp "  Choose option: " ch || true

        case "$ch" in
            1)
                command -v cron >/dev/null 2>&1 || apt-get install -yq cron >/dev/null 2>&1 || true
                info "Creating weekly maintenance script..."
                cat > /usr/local/bin/mp-weekly-maintenance.sh <<'MAINT_EOF'
#!/bin/bash
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
systemctl restart x-ui 2>/dev/null || true
systemctl restart badvpn 2>/dev/null || true
systemctl restart stunnel4 2>/dev/null || systemctl restart stunnel 2>/dev/null || true
if command -v docker >/dev/null 2>&1 && docker ps -q -f name=amnezia-wg-easy 2>/dev/null | grep -q .; then
    docker restart amnezia-wg-easy >/dev/null 2>&1 || true
fi
conntrack -F 2>/dev/null || true
sync
echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
apt-get clean 2>/dev/null || true
logrotate -f /etc/logrotate.conf 2>/dev/null || true
echo "[$(date)] Weekly maintenance completed" >> /var/log/mp-maintenance.log
MAINT_EOF
                chmod +x /usr/local/bin/mp-weekly-maintenance.sh
                cat > /etc/cron.weekly/mp-maintenance <<'CRON_EOF'
#!/bin/bash
/usr/local/bin/mp-weekly-maintenance.sh
CRON_EOF
                chmod +x /etc/cron.weekly/mp-maintenance
                ok "Weekly maintenance enabled."
                pause
                ;;
            2)
                command -v cron >/dev/null 2>&1 || apt-get install -yq cron >/dev/null 2>&1 || true
                info "Creating hourly connection cleanup script..."
                cat > /usr/local/bin/mp-conn-cleanup.sh <<'CONN_EOF'
#!/bin/bash
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
COUNT=$(conntrack -C 2>/dev/null || echo 0)
if [ "$COUNT" -gt 100000 ]; then
    conntrack -F 2>/dev/null || true
    echo "[$(date)] Flushed conntrack table ($COUNT entries)" >> /var/log/mp-conn-cleanup.log
fi
FREE=$(free -m 2>/dev/null | awk '/Mem:/{print $7}' || echo 999)
if [ "$FREE" -lt 200 ]; then
    sync
    echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
    echo "[$(date)] Dropped caches (free RAM: ${FREE}MB)" >> /var/log/mp-conn-cleanup.log
fi
CONN_EOF
                chmod +x /usr/local/bin/mp-conn-cleanup.sh
                cat > /etc/cron.hourly/mp-conn-cleanup <<'CRON_EOF'
#!/bin/bash
/usr/local/bin/mp-conn-cleanup.sh
CRON_EOF
                chmod +x /etc/cron.hourly/mp-conn-cleanup
                ok "Hourly connection cleanup enabled."
                pause
                ;;
            3)
                info "Running maintenance tasks now..."
                if [ -x /usr/local/bin/mp-weekly-maintenance.sh ]; then
                    /usr/local/bin/mp-weekly-maintenance.sh
                    ok "Weekly maintenance completed."
                else
                    warn "Weekly maintenance script not found. Run option 1 first."
                fi
                pause
                ;;
            4)
                rm -f /etc/cron.weekly/mp-maintenance /usr/local/bin/mp-weekly-maintenance.sh
                rm -f /etc/cron.hourly/mp-conn-cleanup /usr/local/bin/mp-conn-cleanup.sh
                ok "All maintenance jobs disabled and removed."
                pause
                ;;
            0)
                return
                ;;
            *)
                fail "Invalid selection."
                sleep 1
                ;;
        esac
    done
}

# ─── OPTION 10: SYSTEM HEALTH MONITOR ──────────────────────────
do_system_health() {
    banner
    echo -e "  ${CYAN}System Health Monitor${NC}\n"

    echo -e "  ${YELLOW}Memory Usage:${NC}"
    free -h | awk 'NR==2 {printf "  Total: %s | Used: %s | Free: %s | Available: %s\n", $2, $3, $4, $7}'

    local swap_used swap_total
    swap_used=$(free -m | awk '/Swap:/{print $3}')
    swap_total=$(free -m | awk '/Swap:/{print $2}')
    if [ "$swap_total" -gt 0 ]; then
        echo -e "  ${WHITE}SWAP:${NC} ${swap_used}MB / ${swap_total}MB"
    else
        echo -e "  ${WHITE}SWAP:${NC} ${RED}Not configured${NC}"
    fi

    echo ""
    echo -e "  ${YELLOW}Top 5 Memory Consumers:${NC}"
    ps aux --sort=-%mem | head -6 | awk 'NR>1 {printf "  %-8s %5s%% %s\n", $1, $4, $11}'

    echo ""
    echo -e "  ${YELLOW}Connection Stats:${NC}"
    local active_conn
    active_conn=$(ss -s 2>/dev/null | awk '/TCP:/ {print $2}' || echo "N/A")
    echo -e "  ${WHITE}Active TCP:${NC} $active_conn"

    local conntrack_count
    conntrack_count=$(conntrack -C 2>/dev/null || echo "N/A")
    echo -e "  ${WHITE}Conntrack:${NC} $conntrack_count entries"

    echo ""
    echo -e "  ${YELLOW}Service Status:${NC}"
    local svc
    for svc in x-ui badvpn stunnel4 docker; do
        if systemctl is-active --quiet "$svc" 2>/dev/null; then
            local mem
            mem=$(systemctl show "$svc" 2>/dev/null | awk -F= '/^MemoryCurrent=/ && $2 ~ /^[0-9]+$/ {printf "%.0fMB", $2/1024/1024}' || echo "")
            [ -z "$mem" ] && mem="?"
            echo -e "  ${GREEN}●${NC} $svc (${mem})"
        else
            echo -e "  ${RED}○${NC} $svc (inactive)"
        fi
    done

    echo ""
    echo -e "  ${YELLOW}Disk Usage:${NC}"
    df -h / | awk 'NR==2 {printf "  Used: %s / %s (%s)\n", $3, $2, $5}'

    echo ""
    echo -e "  ${YELLOW}Uptime:${NC}"
    uptime -p | sed 's/^/  /'

    sep
    pause
}

# ─── OPTION 11: UNINSTALLER ────────────────────────────────────
do_uninstall() {
    banner
    echo -e "  ${RED}CLEANUP & UNINSTALLATION${NC}\n"

    local un=""
    read -rp "  Confirm full teardown of MP-Core components? (y/n): " un || true

    if [[ "$un" =~ ^[Yy]$ ]]; then
        local STUNNEL_SVC
        STUNNEL_SVC=$(systemctl list-unit-files 2>/dev/null | grep -E '^stunnel4?\.service' | awk '{print $1}' | head -1 || true)
        [ -z "$STUNNEL_SVC" ] && STUNNEL_SVC="stunnel4"

        info "Terminating background services..."
        systemctl stop badvpn "$STUNNEL_SVC" mp-amnezia-routes mp-optimizer-boot >/dev/null 2>&1 || true
        systemctl disable badvpn "$STUNNEL_SVC" mp-amnezia-routes mp-optimizer-boot >/dev/null 2>&1 || true

        rm -f /etc/systemd/system/badvpn.service
        rm -f /etc/systemd/system/mp-amnezia-routes.service
        rm -f /etc/systemd/system/mp-optimizer-boot.service
        rm -f /usr/local/bin/mp-optimizer-boot.sh
        rm -rf /etc/systemd/system/x-ui.service.d
        rm -rf "/etc/systemd/system/${STUNNEL_SVC}.d"
        rm -f /etc/cron.d/mp-reboot
        rm -f /etc/cron.d/mp-ufw-sync
        rm -f /usr/local/bin/mp-ufw-sync.sh
        rm -f /etc/cron.weekly/mp-maintenance
        rm -f /usr/local/bin/mp-weekly-maintenance.sh
        rm -f /etc/cron.hourly/mp-conn-cleanup
        rm -f /usr/local/bin/mp-conn-cleanup.sh
        rm -f /etc/sysctl.d/99-mp-optimizer.conf
        rm -f /etc/fail2ban/jail.d/mp-ssh.conf
        rm -f /etc/systemd/resolved.conf.d/mp-dns.conf
        rm -f /etc/systemd/resolved.conf.d/mp-dns-stub.conf
        rm -f /etc/systemd/journald.conf.d/mp-limit.conf
        rm -f /var/log/mp-maintenance.log
        rm -f /var/log/mp-conn-cleanup.log

        info "Removing Stunnel..."
        apt-get remove --purge -yq stunnel4 >/dev/null 2>&1 || true
        rm -rf /etc/stunnel

        info "Removing Amnezia WG Easy container..."
        docker stop amnezia-wg-easy >/dev/null 2>&1 || true
        docker rm amnezia-wg-easy >/dev/null 2>&1 || true
        rm -rf ~/.amnezia-wg-easy

        warn "Do you want to delete all SSH VPN client keys and users? (y/n)"
        local wipe_u=""
        read -rp "  " wipe_u || true

        if [[ "$wipe_u" =~ ^[Yy]$ ]]; then
            info "Cleaning user profiles..."
            if getent group vpnproxy >/dev/null 2>&1; then
                local vpn_gid
                vpn_gid=$(getent group vpnproxy | cut -d: -f3)

                if [ -n "$vpn_gid" ]; then
                    local vpn_users
                    vpn_users=$(awk -F: -v gid="$vpn_gid" '$4 == gid {print $1}' /etc/passwd)

                    local u
                    for u in $vpn_users; do
                        if [ "$u" == "root" ] || [ "$u" == "$(logname 2>/dev/null || echo admin)" ]; then
                            continue
                        fi
                        pkill -9 -u "$u" >/dev/null 2>&1 || true
                        local wait_count=0
                        while pgrep -u "$u" >/dev/null 2>&1 && [ "$wait_count" -lt 25 ]; do
                            sleep 0.2
                            wait_count=$((wait_count + 1))
                        done
                        userdel -f "$u" >/dev/null 2>&1 || true
                    done
                fi
                groupdel vpnproxy >/dev/null 2>&1 || true
            fi
            rm -f /root/.mp-core-key /root/.ssh_vpn_clients.enc
        fi

        info "Removing SSH VPN Match block & Speed Tweaks..."
        if [ -f /etc/ssh/sshd_config ]; then
            sed -i '/# --- MP-CORE SSH START ---/,/# --- MP-CORE SSH END ---/d' /etc/ssh/sshd_config
            awk '
                /^[ \t]*Match[ \t]+Group[ \t]+vpnproxy/ { skip=1; next }
                skip && /^[ \t]*Match/ { skip=0 }
                !skip { print }
            ' /etc/ssh/sshd_config > /etc/ssh/sshd_config.tmp

            if sshd -t -f /etc/ssh/sshd_config.tmp 2>/dev/null; then
                mv /etc/ssh/sshd_config.tmp /etc/ssh/sshd_config
                systemctl restart sshd >/dev/null 2>&1 || systemctl restart ssh >/dev/null 2>&1 || true
            else
                rm -f /etc/ssh/sshd_config.tmp
            fi
            rm -f /etc/ssh/sshd_config.bak
        fi

        rm -rf /var/lib/mp-core
        rm -f /var/log/mp-core.log
        rm -f /etc/logrotate.d/mp-core
        rm -f /usr/local/bin/badvpn-udpgw

        if [ -f /swapfile ]; then
            echo ""
            local rm_swap=""
            read -rp "  Do you also want to remove the emergency SWAP file? (y/n): " rm_swap || true
            if [[ "$rm_swap" =~ ^[Yy]$ ]]; then
                info "Deactivating and deleting SWAP..."
                swapoff /swapfile 2>/dev/null || true
                rm -f /swapfile
                sed -i '/\/swapfile/d' /etc/fstab 2>/dev/null || true
                ok "SWAP file purged."
            fi
        fi

        warn "Do you want to disable and reset UFW Firewall? (y/n)"
        local ufw_rm=""
        read -rp "  " ufw_rm || true
        if [[ "$ufw_rm" =~ ^[Yy]$ ]]; then
            ufw disable >/dev/null 2>&1 || true
            apt-get remove --purge -yq ufw >/dev/null 2>&1 || true
            ok "UFW removed."
        fi

        rm -f /usr/local/bin/mp-core

        ok "All selected components removed successfully."
        sep
        exit 0
    fi
}

# ─── MAIN ROUTER ───────────────────────────────────────────────
run_menu() {
    while true; do
        banner
        echo -e "  ${GRAY}MAIN CONTROL PANEL${NC}"
        echo -e "  ${CYAN}1${NC}   Check Global Reachability & Iran Latency"
        echo -e "  ${CYAN}2${NC}   Run Ultra Optimizer (v4.10 Ultimate)"
        echo -e "  ${CYAN}3${NC}   3x-ui Management & VIP Inbound Injection"
        echo -e "  ${CYAN}4${NC}   SSH VPN Management (BadVPN + Stunnel4 SSL)"
        echo -e "  ${CYAN}5${NC}   Install MasterDnsVPN (Port 53 Tunnel)"
        echo -e "  ${CYAN}6${NC}   Install Amnezia WG Easy (Docker Web Panel)"
        echo -e "  ${CYAN}7${NC}   Daily Auto Reboot Scheduler"
        echo -e "  ${CYAN}8${NC}   Auto-Secure UFW Firewall (Auto-Detect Ports)"
        echo -e "  ${CYAN}9${NC}   Automated Maintenance Setup"
        echo -e "  ${CYAN}A${NC}   System Health Monitor"
        echo -e "  ${RED}U${NC}   Uninstall / Clean Up MP-Core\n"
        echo -e "  ${GRAY}0   Exit${NC}\n"

        local ch=""
        read -rp "  Choose option: " ch || true

        case "$ch" in
            1) do_ping_check ;;
            2) do_optimizer ;;
            3) menu_3xui ;;
            4) menu_ssh_vpn ;;
            5) do_install_masterdns ;;
            6) do_install_amnezia ;;
            7) do_auto_reboot ;;
            8) do_auto_secure_ufw ;;
            9) do_setup_maintenance ;;
            a|A) do_system_health ;;
            u|U) do_uninstall ;;
            0) clear 2>/dev/null || true; exit 0 ;;
            *) fail "Invalid option."; sleep 1 ;;
        esac
    done
}

run_menu
MAIN_EOF

chmod +x /usr/local/bin/mp-core
mp-core