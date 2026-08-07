cat << 'INNEREOF' > /usr/local/bin/mp-core
#!/bin/bash
set -euo pipefail

# ╔══════════════════════════════════════════════════════════════╗
# ║             MP-CORE NEXUS — Ultra Edition (PATCHED)          ║
# ║  Optimizer · SSH VPN · 3x-ui · Smart MTU · Brutal Anti-DPI   ║
# ╚══════════════════════════════════════════════════════════════╝

trap 'echo -e "\n${RED}✗ Non-fatal error trapped on line ${LINENO}${NC}" >&2' ERR

CYAN='\033[0;96m'
WHITE='\033[1;37m'
GRAY='\033[0;90m'
GREEN='\033[0;92m'
RED='\033[0;91m'
YELLOW='\033[1;33m'
NC='\033[0m'
LOG_FILE="/var/log/mp-core.log"

ok()   { echo -e "  ${GREEN}✓${NC} $1"; }
fail() { echo -e "  ${RED}✗${NC} $1"; }
info() { echo -e "  ${CYAN}»${NC} $1"; }
warn() { echo -e "  ${YELLOW}!${NC} $1"; }
sep()  { echo -e "  ${GRAY}╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌${NC}"; }
pause(){ echo ""; read -rp "  [ Press Enter to continue ]"; }
log()  { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE" 2>&1 || true; }

# ── Input Validation ─────────────────────────────────────────
validate_username() {
    local u="${1:-}"
    [[ "$u" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]
}

validate_port() {
    local p="${1:-}"
    [[ "$p" =~ ^[0-9]+$ ]] && (( p >= 1 && p <= 65535 ))
}

validate_domain() {
    local d="${1:-}"
    [[ "$d" =~ ^[a-zA-Z0-9]([a-zA-Z0-9_-]*[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9_-]*[a-zA-Z0-9])?)*\.[a-zA-Z]{2,}$ ]] || \
    [[ "$d" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]
}

validate_date() {
    local d="${1:-}"
    [[ "$d" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && date -d "$d" >/dev/null 2>&1
}

if [ "$(id -u)" -ne 0 ]; then
    fail "Root required. Run as root or with sudo."; exit 1
fi

GLOBAL_IP=""
get_server_ip() {
    if [ -z "${GLOBAL_IP:-}" ]; then
        GLOBAL_IP=$(curl -s4 --max-time 5 ifconfig.me 2>/dev/null) || true
        [ -z "$GLOBAL_IP" ] && GLOBAL_IP=$(curl -s4 --max-time 5 api.ipify.org 2>/dev/null) || true
        [ -z "$GLOBAL_IP" ] && GLOBAL_IP=$(ip route get 1.1.1.1 2>/dev/null | awk '{print $7}' | head -1) || true
    fi
    echo "$GLOBAL_IP"
}

get_host() {
    if [ -f /etc/sshvpn_domain ]; then
        cat /etc/sshvpn_domain
    else
        get_server_ip
    fi
}

main_port() {
    local p
    p=$(grep -h "^Port " /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | awk '{print $2}' | head -1) || p=""
    [ -z "$p" ] && echo "22" || echo "$p"
}

ssh_reload() {
    if ! sshd -t 2>/dev/null; then
        fail "sshd config test FAILED. Reload aborted."
        log "ssh_reload: config test failed"
        return 1
    fi
    systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true
}

ssh_restart() {
    if ! sshd -t 2>/dev/null; then
        fail "sshd config test FAILED. Restoring backup..."
        log "ssh_restart: config test failed, restoring backup"
        if [ -f /etc/ssh/sshd_config.bak ]; then
            cp /etc/ssh/sshd_config.bak /etc/ssh/sshd_config
        fi
        rm -f /etc/ssh/sshd_config.d/50-mp-ports.conf /etc/ssh/sshd_config.d/99-mp-sshvpn.conf /etc/ssh/sshd_config.d/98-mp-legacy.conf
        return 1
    fi
    systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || true
}

check_sshvpn() {
    if [ ! -f /etc/sshvpn_installed ]; then
        fail "SSH VPN not installed. Run SSH VPN menu first."
        pause; return 1
    fi
    return 0
}

banner() {
    clear
    echo ""
    echo -e " ${GREEN}01001101 01010000 00101101 01000011 01001111 01010010 01000101${NC}"
    echo -e "${RED} ███╗   ███╗██████╗       ██████╗ ██████╗ ██████╗ ███████╗${NC}"
    echo -e "${RED} ████╗ ████║██╔══██╗     ██╔════╝██╔═══██╗██╔══██╗██╔════╝${NC}"
    echo -e "${RED} ██╔████╔██║██████╔╝█████╗██║     ██║   ██║██████╔╝█████╗  ${NC}"
    echo -e "${RED} ██║╚██╔╝██║██╔═══╝ ╚════╝██║     ██║   ██║██╔══██╗██╔══╝  ${NC}"
    echo -e "${RED} ██║ ╚═╝ ██║██║           ╚██████╗╚██████╔╝██║  ██║███████╗${NC}"
    echo -e "${RED} ╚═╝     ╚═╝╚═╝            ╚═════╝ ╚═════╝ ╚═╝  ╚═╝╚══════╝${NC}"
    echo -e " ${GREEN}01001110 01000101 01011000 01010101 01010011 00100000 00100000${NC}"
    echo ""
    echo -e "  ${GREEN}╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌${NC}"
    echo -e "  ${GREEN}VPS IP${NC}       ${WHITE}$(get_server_ip)${NC}"
    echo -e "  ${GREEN}╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌${NC}"
    echo ""
}

# ══════════════════════════════════════════════════════════════
# 0. CHECK-HOST PING TEST (IRAN PRIORITY)
# ══════════════════════════════════════════════════════════════

do_ping_check() {
    banner
    echo -e "  ${CYAN}Global IP Reachability Check (Check-Host.net)${NC}\n"

    local ip
    ip=$(get_server_ip)
    info "Target VPS IP: ${WHITE}${ip}${NC}"

    export DEBIAN_FRONTEND=noninteractive
    command -v jq >/dev/null 2>&1 || apt-get install -yq jq >/dev/null 2>&1 || true
    command -v curl >/dev/null 2>&1 || apt-get install -yq curl >/dev/null 2>&1 || true

    info "Fetching master list of Iran testing nodes..."
    local nodes_json
    nodes_json=$(curl -s --max-time 10 -H "Accept: application/json" "https://check-host.net/nodes/hosts") || true

    local ir_keys
    ir_keys=$(echo "$nodes_json" | jq -r '.nodes | to_entries[] | select(.value.location[0] == "ir") | .key' 2>/dev/null) || true

    if [ -z "$ir_keys" ]; then
        ir_keys="ir1.node.check-host.net ir3.node.check-host.net ir4.node.check-host.net ir5.node.check-host.net ir6.node.check-host.net ir7.node.check-host.net ir8.node.check-host.net"
    fi

    local node_query=""
    local k
    for k in $ir_keys; do
        node_query="${node_query}&node=${k}"
    done

    local int_keys="us1.node.check-host.net de4.node.check-host.net nl1.node.check-host.net sg1.node.check-host.net"
    for k in $int_keys; do
        node_query="${node_query}&node=${k}"
    done

    info "Initiating ping tests (this will take ~10 seconds)..."
    local init_res
    init_res=$(curl -s -H "Accept: application/json" "https://check-host.net/check-ping?host=${ip}${node_query}") || true

    local req_id
    req_id=$(echo "$init_res" | jq -r '.request_id // empty' 2>/dev/null) || true

    if [ -z "$req_id" ]; then
        fail "Could not connect to Check-Host API. Check DNS or API limits."
        pause; return
    fi

    info "Waiting for ping results to populate..."
    sleep 8

    local result
    result=$(curl -s -H "Accept: application/json" "https://check-host.net/check-result/${req_id}") || true

    if [ "$result" == "{}" ] || [ -z "$result" ]; then
        sleep 4
        result=$(curl -s -H "Accept: application/json" "https://check-host.net/check-result/${req_id}") || true
    fi

    echo ""
    sep
    echo -e "  ${YELLOW}🇮🇷 IRAN NETWORKS (PRIORITY)${NC}"
    sep

    local ir_count=0
    for k in $ir_keys; do
        ir_count=$((ir_count+1))
        local city
        city=$(echo "$nodes_json" | jq -r ".nodes[\"$k\"].location[2] // empty" 2>/dev/null) || true
        [ -z "$city" ] && city=$(echo "$k" | cut -d'.' -f1)

        local status ms
        status=$(echo "$result" | jq -r ".\"$k\"[0][0][0]? // \"TIMEOUT\"" 2>/dev/null) || true

        if [ "$status" == "OK" ]; then
            ms=$(echo "$result" | jq -r ".\"$k\"[0][0][1]? * 1000 | round" 2>/dev/null) || true
            ok "${WHITE}Iran, ${city}:${NC} ${GREEN}ONLINE${NC} (${CYAN}${ms} ms${NC})"
        else
            fail "${WHITE}Iran, ${city}:${NC} ${RED}TIMEOUT / BLOCKED${NC}"
        fi
    done

    [ $ir_count -eq 0 ] && warn "No Iran nodes found. API may have changed."

    echo ""
    sep
    echo -e "  ${CYAN}🌐 INTERNATIONAL NODES${NC}"
    sep

    for k in $int_keys; do
        local country city
        country=$(echo "$nodes_json" | jq -r ".nodes[\"$k\"].location[1] // empty" 2>/dev/null) || true
        city=$(echo "$nodes_json" | jq -r ".nodes[\"$k\"].location[2] // empty" 2>/dev/null) || true

        [ -z "$country" ] && country="Global"
        [ -z "$city" ] && city=$(echo "$k" | cut -d'.' -f1)

        local status ms
        status=$(echo "$result" | jq -r ".\"$k\"[0][0][0]? // \"TIMEOUT\"" 2>/dev/null) || true

        if [ "$status" == "OK" ]; then
            ms=$(echo "$result" | jq -r ".\"$k\"[0][0][1]? * 1000 | round" 2>/dev/null) || true
            ok "${WHITE}${country}, ${city}:${NC} ${GREEN}ONLINE${NC} (${CYAN}${ms} ms${NC})"
        else
            fail "${WHITE}${country}, ${city}:${NC} ${RED}TIMEOUT${NC}"
        fi
    done

    sep
    pause
}

# ══════════════════════════════════════════════════════════════
# 1. ULTRA OPTIMIZER (High Performance & Web Browsing)
# ══════════════════════════════════════════════════════════════

do_optimizer() {
    banner
    echo -e "  ${CYAN}Running Ultimate Speed & Browsing VPS Optimizer...${NC}\n"

    export DEBIAN_FRONTEND=noninteractive

    # ── AGGRESSIVE OS DEBLOAT ────────────────────────────────
    info "Purging OS Bloatware (snapd, multipathd, fail2ban)..."
    systemctl stop snapd multipathd fail2ban 2>/dev/null || true
    systemctl disable snapd multipathd fail2ban 2>/dev/null || true
    systemctl mask snapd multipathd fail2ban 2>/dev/null || true
    apt-get purge -y snapd multipathd fail2ban >> "$LOG_FILE" 2>&1 || true
    rm -rf /etc/fail2ban 2>/dev/null || true
    ok "Bloatware purged. Memory reclaimed."

    info "Installing required core packages..."
    apt-get update -y >> "$LOG_FILE" 2>&1 || true
    
    apt-get install -yq --fix-missing \
        ethtool irqbalance iproute2 curl net-tools \
        util-linux ufw iptables iptables-persistent \
        netfilter-persistent bc dkms gcc make zram-tools \
        systemd-resolved linux-headers-$(uname -r) >> "$LOG_FILE" 2>&1 || true
    ok "Packages ready."

    # ── TCP BRUTAL (Anti-DPI Throttling) ──────────────
    info "Installing TCP Brutal (Anti-Throttling Kernel Module)..."
    if curl -fsSL https://tcp.hy2.sh/ | bash >> "$LOG_FILE" 2>&1; then
        ok "TCP Brutal kernel module compiled and loaded."
    else
        warn "TCP Brutal installation failed. See log. (Kernel might be unsupported)"
    fi

    info "Loading BBR + fq_codel modules..."
    modprobe tcp_bbr 2>/dev/null || true
    modprobe nf_conntrack 2>/dev/null || true

    info "Writing max-performance sysctl profile..."
    mkdir -p /etc/sysctl.d
    cat > /etc/sysctl.d/99-mp-optimizer.conf <<'SYSCTL_EOF'
# MP-OPTIMIZER START
net.core.default_qdisc = fq_codel
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_ecn = 1

net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.rmem_default = 262144
net.core.wmem_default = 262144
net.ipv4.tcp_rmem = 4096 87380 16777216
net.ipv4.tcp_wmem = 4096 262144 16777216

net.ipv4.udp_mem = 74430 99240 148860
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192
net.core.optmem_max = 65536

net.core.somaxconn = 65535
net.core.netdev_max_backlog = 50000
net.core.netdev_budget = 50000
net.core.netdev_budget_usecs = 5000
net.ipv4.tcp_max_syn_backlog = 65535
net.ipv4.tcp_max_tw_buckets = 1440000
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
net.ipv4.ip_local_port_range = 1024 65535

net.ipv4.tcp_notsent_lowat = 65536
net.ipv4.tcp_autocorking = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_window_scaling = 1
net.ipv4.tcp_no_metrics_save = 1
net.ipv4.tcp_moderate_rcvbuf = 1
net.ipv4.tcp_timestamps = 1
net.ipv4.tcp_sack = 1
net.ipv4.tcp_dsack = 1
net.ipv4.tcp_mtu_probing = 2
net.ipv4.tcp_base_mss = 1024

net.ipv4.tcp_keepalive_time = 30
net.ipv4.tcp_keepalive_intvl = 5
net.ipv4.tcp_keepalive_probes = 5

net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_max_orphans = 65536
net.ipv4.tcp_retries2 = 8
net.ipv4.tcp_syn_retries = 3
net.ipv4.tcp_synack_retries = 3
net.ipv4.tcp_rto_min = 200

net.netfilter.nf_conntrack_max = 1048576
net.netfilter.nf_conntrack_tcp_timeout_established = 7200
net.netfilter.nf_conntrack_tcp_timeout_time_wait = 30
net.netfilter.nf_conntrack_tcp_timeout_syn_sent = 60
net.netfilter.nf_conntrack_tcp_timeout_syn_recv = 60
net.netfilter.nf_conntrack_udp_timeout = 30
net.netfilter.nf_conntrack_udp_timeout_stream = 60

net.ipv4.ip_forward = 1
net.ipv4.conf.all.forwarding = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0

vm.swappiness = 10
vm.dirty_ratio = 15
vm.dirty_background_ratio = 5
vm.overcommit_memory = 0
vm.vfs_cache_pressure = 50

net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.ipv6.conf.lo.disable_ipv6 = 1
# MP-OPTIMIZER END
SYSCTL_EOF

    sysctl --system >> "$LOG_FILE" 2>&1 || true
    ok "Dynamic Kernel profile applied via sysctl.d."

    # ── FILE DESCRIPTORS ─────────────────────────────────────
    info "Raising file descriptor limits to 1M..."
    mkdir -p /etc/security/limits.d
    cat > /etc/security/limits.d/99-mp-optimizer.conf <<'LIMITS_EOF'
* soft nofile 1048576
* hard nofile 1048576
root soft nofile 1048576
root hard nofile 1048576
* soft nproc 65535
* hard nproc 65535
LIMITS_EOF

    for f in /etc/systemd/system.conf /etc/systemd/user.conf; do
        sed -i '/DefaultLimitNOFILE/d' "$f" 2>/dev/null || true
        echo "DefaultLimitNOFILE=1048576" >> "$f"
    done
    for pf in /etc/pam.d/common-session /etc/pam.d/common-session-noninteractive; do
        grep -q "pam_limits" "$pf" 2>/dev/null || echo "session required pam_limits.so" >> "$pf"
    done
    ok "File descriptors → 1,048,576"

    # ── CPU GOVERNOR ─────────────────────────────────────────
    info "Setting CPU governor to performance..."
    for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
        [ -f "$cpu" ] && echo performance > "$cpu" 2>/dev/null || true
    done
    ok "CPU governor → performance"

    # ── NIC TUNING (Hardware Offloading Active) ──────────────
    info "Tuning network interface & enabling hardware offloads..."
    local IFACE
    IFACE=$(ip route | grep default | awk '{print $5}' | head -1) || IFACE=""
    if [ -n "$IFACE" ]; then
        ip link set "$IFACE" txqueuelen 2000 2>/dev/null || true
        if command -v ethtool >/dev/null 2>&1; then
            ethtool -G "$IFACE" rx 4096 tx 4096 2>/dev/null || true
            ethtool -K "$IFACE" gso on tso on gro on 2>/dev/null || true
            ethtool -K "$IFACE" rx-udp-gro-forward on 2>/dev/null || true
            ethtool -K "$IFACE" udp-gro-forward on 2>/dev/null || true
        fi
        ok "NIC $IFACE → txqueuelen 2000, Hardware Offloads Active"
    fi

    # ── IRQ BALANCE ──────────────────────────────────────────
    systemctl enable irqbalance >> "$LOG_FILE" 2>&1 || true
    systemctl start  irqbalance >> "$LOG_FILE" 2>&1 || true
    ok "IRQ balancing active across all cores."

    # ── RPS / XPS ────────────────────────────────────────────
    info "Enabling RPS/XPS across all cores..."
    for f in /sys/class/net/*/queues/rx-*/rps_cpus; do
        [ -f "$f" ] && echo f > "$f" 2>/dev/null || true
    done
    for f in /sys/class/net/*/queues/tx-*/xps_cpus; do
        [ -f "$f" ] && echo f > "$f" 2>/dev/null || true
    done
    ok "Packet steering active"

    # ── I/O SCHEDULER ────────────────────────────────────────
    info "Optimizing I/O scheduler..."
    local disk DEVNAME
    for disk in /sys/block/*/queue/scheduler; do
        DEVNAME=$(echo "$disk" | awk -F'/' '{print $4}')
        echo "$DEVNAME" | grep -qE '^(loop|ram|dm)' && continue
        if grep -q "none" "$disk" 2>/dev/null; then
            echo none > "$disk" 2>/dev/null || true
        elif grep -q "mq-deadline" "$disk" 2>/dev/null; then
            echo mq-deadline > "$disk" 2>/dev/null || true
        fi
    done
    ok "I/O scheduler → SSD optimized."

    # ── ZRAM ENGINE (Compressed Swap) ────────────────────────
    info "Configuring ZRAM (Compressed RAM Swap)..."
    cat > /etc/default/zramswap <<'ZRAM_EOF'
ALGO=zstd
PERCENT=50
ZRAM_EOF
    systemctl enable zramswap >> "$LOG_FILE" 2>&1 || true
    systemctl restart zramswap >> "$LOG_FILE" 2>&1 || true
    
    if [ -f /swapfile ]; then
        swapoff /swapfile 2>/dev/null || true
        rm -f /swapfile
        sed -i '/\/swapfile/d' /etc/fstab
    fi
    ok "ZRAM active (50% physical memory mapped to zstd compression)."

    # ── BLACKLIST UNUSED PROTOCOLS ───────────────────────────
    mkdir -p /etc/modprobe.d
    cat > /etc/modprobe.d/mp-optimizer-blacklist.conf <<'MOD_EOF'
blacklist dccp
blacklist sctp
blacklist rds
blacklist tipc
blacklist n-hdlc
blacklist ax25
blacklist netrom
blacklist x25
MOD_EOF
    ok "Unused protocols blacklisted."

    # ── JOURNAL CAP ──────────────────────────────────────────
    mkdir -p /etc/systemd/journald.conf.d/
    cat > /etc/systemd/journald.conf.d/mp-optimizer.conf <<'JOURNAL_EOF'
[Journal]
SystemMaxUse=50M
RuntimeMaxUse=50M
MaxRetentionSec=3day
JOURNAL_EOF
    systemctl restart systemd-journald >> "$LOG_FILE" 2>&1 || true
    ok "Journal capped at 50MB."

    # ── DNS CACHE (systemd-resolved + Quad9/ControlD) ────────
    info "Configuring Smart DNS Defaults..."
    systemctl enable systemd-resolved >> "$LOG_FILE" 2>&1 || true
    systemctl start systemd-resolved >> "$LOG_FILE" 2>&1 || true

    mkdir -p /etc/systemd/resolved.conf.d/
    cat > /etc/systemd/resolved.conf.d/mp-optimizer-dns.conf <<'RESOLV_EOF'
[Resolve]
DNS=9.9.9.9 76.76.2.0
FallbackDNS=149.112.112.112 76.76.10.0
DNSStubListener=no
Cache=yes
CacheFromLocalhost=no
DNSSEC=no
DNSOverTLS=opportunistic
RESOLV_EOF

    if [ -L /etc/resolv.conf ]; then
        rm -f /etc/resolv.conf
    else
        chattr -i /etc/resolv.conf 2>/dev/null || true
        rm -f /etc/resolv.conf
    fi
    ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
    systemctl restart systemd-resolved >> "$LOG_FILE" 2>&1 || true
    ok "DNS mapped to Quad9/ControlD → DNSStub disabled for tunnel safety."

    # ── IPTABLES DNS FIREWALL ────────────────────────────────
    info "Applying DNS firewall rules safely..."
    
    iptables -D OUTPUT -o lo -j ACCEPT 2>/dev/null || true
    ip6tables -D OUTPUT -o lo -j ACCEPT 2>/dev/null || true
    
    iptables -I OUTPUT 1 -o lo -j ACCEPT 2>/dev/null || true
    ip6tables -I OUTPUT 1 -o lo -j ACCEPT 2>/dev/null || true

    for priv_sub in "10.0.0.0/8" "172.16.0.0/12" "192.168.0.0/16" "169.254.0.0/16"; do
        iptables -A OUTPUT -p udp --dport 53 -d "$priv_sub" -j ACCEPT 2>/dev/null || true
        iptables -A OUTPUT -p tcp --dport 53 -d "$priv_sub" -j ACCEPT 2>/dev/null || true
    done

    # Allow Smart DNS + Legacy IPv4
    for dns_ip in 9.9.9.9 149.112.112.112 76.76.2.0 76.76.10.0 1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4; do
        iptables -A OUTPUT -p udp --dport 53 -d "$dns_ip" -j ACCEPT 2>/dev/null || true
        iptables -A OUTPUT -p tcp --dport 53 -d "$dns_ip" -j ACCEPT 2>/dev/null || true
    done

    for dns_ip6 in "2606:4700:4700::1111" "2606:4700:4700::1001" "2001:4860:4860::8888" "2001:4860:4860::8844" "2620:fe::fe"; do
        ip6tables -A OUTPUT -p udp --dport 53 -d "$dns_ip6" -j ACCEPT 2>/dev/null || true
        ip6tables -A OUTPUT -p tcp --dport 53 -d "$dns_ip6" -j ACCEPT 2>/dev/null || true
    done

    # Allow incoming Port 53 for tunneling
    iptables -I INPUT 1 -p udp --dport 53 -j ACCEPT 2>/dev/null || true
    iptables -I INPUT 1 -p tcp --dport 53 -j ACCEPT 2>/dev/null || true
    ip6tables -I INPUT 1 -p udp --dport 53 -j ACCEPT 2>/dev/null || true
    ip6tables -I INPUT 1 -p tcp --dport 53 -j ACCEPT 2>/dev/null || true

    iptables -A OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
    iptables -A OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true
    ip6tables -A OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
    ip6tables -A OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true

    # ── INITCWND BOOST ───────────────────────────────────────
    info "Boosting TCP initial congestion window..."
    local DEFAULT_IFACE DEFAULT_GW
    DEFAULT_IFACE=$(ip route | awk '/^default/ {print $5; exit}') || DEFAULT_IFACE=""
    DEFAULT_GW=$(ip route | awk '/^default/ {print $3; exit}') || DEFAULT_GW=""
    if [ -n "$DEFAULT_IFACE" ] && [ -n "$DEFAULT_GW" ]; then
        ip route change default via "$DEFAULT_GW" dev "$DEFAULT_IFACE" initcwnd 30 initrwnd 30 2>/dev/null || true
        ok "initcwnd → 30 segments (faster page starts)"
    fi

    mkdir -p /etc/iptables
    iptables-save  > /etc/iptables/rules.v4 2>/dev/null || true
    ip6tables-save > /etc/iptables/rules.v6 2>/dev/null || true
    netfilter-persistent save >> "$LOG_FILE" 2>&1 || true
    ok "DNS firewall active."

    # ── UFW & ZERO-RAM RATE LIMITING ─────────────────────────
    info "Configuring UFW & SSH Zero-RAM Protection..."
    local SSH_PORT
    SSH_PORT=$(main_port)
    ufw limit "$SSH_PORT/tcp" >> "$LOG_FILE" 2>&1 || true
    ufw allow 53/tcp   >> "$LOG_FILE" 2>&1 || true
    ufw allow 53/udp   >> "$LOG_FILE" 2>&1 || true
    ufw allow 80/tcp   >> "$LOG_FILE" 2>&1 || true
    ufw allow 443/tcp  >> "$LOG_FILE" 2>&1 || true
    ufw allow 2053/tcp >> "$LOG_FILE" 2>&1 || true
    ufw allow 2096/tcp >> "$LOG_FILE" 2>&1 || true
    ufw --force enable >> "$LOG_FILE" 2>&1 || true
    ok "UFW active (Native anti-bruteforce enforced on Port $SSH_PORT)."

    # ── BOOT PERSISTENCE (systemd service) ───────────────────
    cat > /usr/local/bin/mp-optimizer-boot.sh <<'BOOT_EOF'
#!/bin/bash
sysctl --system >/dev/null 2>&1 || true
for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
    [ -f "$cpu" ] && echo performance > "$cpu" 2>/dev/null || true
done
BOOT_IFACE=$(ip route | awk '/^default/{print $5; exit}' 2>/dev/null) || BOOT_IFACE=""
[ -n "$BOOT_IFACE" ] && ip link set "$BOOT_IFACE" txqueuelen 2000 2>/dev/null || true
[ -f /etc/iptables/rules.v4 ] && iptables-restore  < /etc/iptables/rules.v4 2>/dev/null || true
[ -f /etc/iptables/rules.v6 ] && ip6tables-restore < /etc/iptables/rules.v6 2>/dev/null || true
BOOT_EOF
    chmod +x /usr/local/bin/mp-optimizer-boot.sh

    cat > /etc/systemd/system/mp-optimizer-boot.service <<'SERVICE_EOF'
[Unit]
Description=MP-Optimizer Boot Persistence
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/mp-optimizer-boot.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
SERVICE_EOF
    systemctl daemon-reload >> "$LOG_FILE" 2>&1 || true
    systemctl enable mp-optimizer-boot.service >> "$LOG_FILE" 2>&1 || true
    ok "Boot persistence enabled via systemd."

    local BBR
    BBR=$(sysctl net.ipv4.tcp_congestion_control 2>/dev/null | awk '{print $3}') || BBR="unknown"
    echo ""
    sep
    echo -e "  ${GREEN}✓ MAX SPEED & BROWSING OPTIMIZER COMPLETE${NC}"
    sep
    echo -e "  ${WHITE}BBR         ${NC} $BBR"
    echo -e "  ${WHITE}Qdisc       ${NC} fq_codel (AQM active)"
    echo -e "  ${WHITE}TCP Brutal  ${NC} Installed (Combats ISP Throttling)"
    echo -e "  ${WHITE}RAM Logic   ${NC} Debloated + ZRAM Fast Compression Engine"
    echo -e "  ${WHITE}Offloading  ${NC} Hardware GSO/TSO/GRO + UDP GSO"
    echo -e "  ${WHITE}DNS         ${NC} Quad9/ControlD Cache + Open Port 53"
    echo -e "  ${WHITE}Security    ${NC} Zero-RAM Native UFW Anti-Bruteforce"
    echo ""
    echo -e "  ${YELLOW}→ Reboot recommended to reload network driver offloads.${NC}"
    sep
    log "Max Speed Optimizer completed"
    pause
}

# ══════════════════════════════════════════════════════════════
# 2. SMART MTU/MSS SCANNER (IRAN SPECIFIC)
# ══════════════════════════════════════════════════════════════

do_mtu_scanner() {
    banner
    echo -e "  ${CYAN}Smart MTU/MSS Discovery for Iranian ISPs${NC}\n"
    
    local TARGETS=(
        "85.15.1.15"       # Shatel
        "217.218.127.127"  # TCI (Mokhaberat)
        "5.200.200.200"    # Irancell
        "193.189.122.122"  # MCI / Hamrahe Aval
        "78.157.42.100"    # Asiatech
    )
    local LABELS=(
        "Shatel"
        "TCI"
        "Irancell"
        "MCI"
        "Asiatech"
    )

    info "Starting precise MTU packet fragmentation tests..."
    local OVERALL_BEST_MTU=1500
    local REACHABLE=0

    for i in "${!TARGETS[@]}"; do
        local ip="${TARGETS[$i]}"
        local label="${LABELS[$i]}"
        
        if ! ping -c 1 -W 2 "$ip" >/dev/null 2>&1; then
            fail "Testing $label ($ip) ... ${RED}UNREACHABLE${NC}"
            continue
        fi
        
        REACHABLE=$((REACHABLE+1))
        local target_mtu=1500
        for (( mtu=1500; mtu>=1280; mtu-=10 )); do
            local payload=$((mtu - 28))
            if ping -c 1 -W 1 -M do -s "$payload" "$ip" >/dev/null 2>&1; then
                target_mtu=$mtu
                break
            fi
        done
        
        if [ "$target_mtu" -lt "$OVERALL_BEST_MTU" ]; then
            OVERALL_BEST_MTU=$target_mtu
        fi
        
        ok "Testing $label ($ip) ... MTU: ${CYAN}${target_mtu}${NC}"
    done

    echo ""
    if [ "$REACHABLE" -eq 0 ]; then
        fail "All test nodes were unreachable. Cannot determine optimal MTU."
        pause; return
    fi

    local RECOMMENDED_MSS=$((OVERALL_BEST_MTU - 40))
    sep
    echo -e "  ${WHITE}Optimal Universal MTU:${NC}  ${GREEN}${OVERALL_BEST_MTU}${NC}"
    echo -e "  ${WHITE}Optimal TCP MSS:${NC}        ${GREEN}${RECOMMENDED_MSS}${NC}"
    sep
    echo ""
    local yn=""
    read -rp "  Apply this optimal MSS clamping to the firewall? (y/n): " yn || true
    if [[ "$yn" =~ ^[Yy]$ ]]; then
        info "Applying precise new MSS rules cleanly..."
        
        iptables-save | grep -v "TCPMSS" | iptables-restore 2>/dev/null || true
        ip6tables-save | grep -v "TCPMSS" | ip6tables-restore 2>/dev/null || true
        
        iptables -t mangle -A POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss "$RECOMMENDED_MSS" 2>/dev/null || true
        iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss "$RECOMMENDED_MSS" 2>/dev/null || true
        ip6tables -t mangle -A POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss "$RECOMMENDED_MSS" 2>/dev/null || true
        ip6tables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --set-mss "$RECOMMENDED_MSS" 2>/dev/null || true
        
        iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
        ip6tables-save > /etc/iptables/rules.v6 2>/dev/null || true
        netfilter-persistent save >> "$LOG_FILE" 2>&1 || true
        
        ok "Custom MSS Clamping ($RECOMMENDED_MSS) successfully applied and saved!"
    else
        warn "Operation cancelled. Firewall left unchanged."
    fi
    pause
}

# ══════════════════════════════════════════════════════════════
# 3. TOP 20 DNS BENCHMARK & AUTO-APPLY (PATCHED)
# ══════════════════════════════════════════════════════════════

do_dns_benchmark() {
    banner
    echo -e "  ${CYAN}Top 20 Global Public DNS Benchmark${NC}\n"
    info "Testing latency for top 20 global DNS resolvers..."

    local DNS_IPS=(
        "1.1.1.1" "1.0.0.1" "8.8.8.8" "8.8.4.4"
        "9.9.9.9" "149.112.112.112" "208.67.222.222" "208.67.220.220"
        "94.140.14.14" "94.140.15.15" "76.76.2.0" "76.76.10.0"
        "156.154.70.1" "156.154.71.1" "4.2.2.1" "4.2.2.2"
        "185.228.168.9" "64.6.64.6" "8.26.56.26" "84.200.69.80"
    )

    local DNS_NAMES=(
        "Cloudflare Primary" "Cloudflare Secondary" "Google Primary" "Google Secondary"
        "Quad9 Primary" "Quad9 Secondary" "OpenDNS Primary" "OpenDNS Secondary"
        "AdGuard Primary" "AdGuard Secondary" "ControlD Primary" "ControlD Secondary"
        "Neustar Primary" "Neustar Secondary" "Level3 Primary" "Level3 Secondary"
        "CleanBrowsing" "Verisign" "Comodo Secure" "DNS.WATCH"
    )

    local results=()
    echo ""
    sep
    printf "  %-22s %-18s %-12s\n" "DNS Provider" "IP Address" "Latency"
    sep

    for i in "${!DNS_IPS[@]}"; do
        local ip="${DNS_IPS[$i]}"
        local name="${DNS_NAMES[$i]}"
        local ping_out
        ping_out=$(ping -c 2 -W 1 "$ip" 2>/dev/null | awk -F'/' 'END{print $5}') || ping_out=""
        
        if [ -n "$ping_out" ]; then
            local ms
            ms=$(printf "%.0f" "$ping_out" 2>/dev/null || echo "0")
            ok "$(printf "%-20s %-16s ${CYAN}%3d ms${NC}" "$name" "$ip" "$ms")"
            results+=("$ms:$ip:$name")
        else
            fail "$(printf "%-20s %-16s ${RED}TIMEOUT${NC}" "$name" "$ip")"
        fi
    done
    sep

    if [ ${#results[@]} -eq 0 ]; then
        fail "No DNS servers responded. Check network connectivity."
        pause; return
    fi

    IFS=$'\n' sorted_results=($(sort -n <<<"${results[*]}"))
    unset IFS

    local best1_ip=$(echo "${sorted_results[0]}" | cut -d: -f2)
    local best1_name=$(echo "${sorted_results[0]}" | cut -d: -f3)
    local best1_ms=$(echo "${sorted_results[0]}" | cut -d: -f1)

    local best2_ip=""
    local best2_name=""
    local best2_ms=""
    if [ ${#sorted_results[@]} -gt 1 ]; then
        best2_ip=$(echo "${sorted_results[1]}" | cut -d: -f2)
        best2_name=$(echo "${sorted_results[1]}" | cut -d: -f3)
        best2_ms=$(echo "${sorted_results[1]}" | cut -d: -f1)
    fi

    echo ""
    echo -e "  ${GREEN}★ Recommended Fastest DNS Pair:${NC}"
    echo -e "  Primary:   ${WHITE}$best1_name ($best1_ip)${NC} - ${CYAN}${best1_ms} ms${NC}"
    if [ -n "$best2_ip" ]; then
        echo -e "  Secondary: ${WHITE}$best2_name ($best2_ip)${NC} - ${CYAN}${best2_ms} ms${NC}"
    fi
    echo ""

    local yn=""
    read -rp "  Apply these top DNS servers to systemd-resolved and firewall? (y/n): " yn || true
    if [[ "$yn" =~ ^[Yy]$ ]]; then
        info "Applying new DNS configuration..."
        
        cat > /etc/systemd/resolved.conf.d/mp-optimizer-dns.conf <<RESOLV_BENCH_EOF
[Resolve]
DNS=${best1_ip} ${best2_ip}
FallbackDNS=1.1.1.1 8.8.8.8
DNSStubListener=no
Cache=yes
CacheFromLocalhost=no
DNSSEC=no
DNSOverTLS=opportunistic
RESOLV_BENCH_EOF

        if [ -L /etc/resolv.conf ]; then
            rm -f /etc/resolv.conf
        else
            chattr -i /etc/resolv.conf 2>/dev/null || true
            rm -f /etc/resolv.conf
        fi
        ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
        systemctl restart systemd-resolved >> "$LOG_FILE" 2>&1 || true

        info "Syncing iptables firewall rules to allow new DNS..."
        for new_dns in "${best1_ip}" "${best2_ip}"; do
            [ -z "$new_dns" ] && continue
            iptables -I OUTPUT 1 -p udp --dport 53 -d "$new_dns" -j ACCEPT 2>/dev/null || true
            iptables -I OUTPUT 1 -p tcp --dport 53 -d "$new_dns" -j ACCEPT 2>/dev/null || true
        done
        iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
        netfilter-persistent save >> "$LOG_FILE" 2>&1 || true

        ok "System DNS and firewall successfully updated to ${best1_ip} & ${best2_ip}."
    else
        warn "Operation cancelled. DNS left unchanged."
    fi
    pause
}

# ══════════════════════════════════════════════════════════════
# 4. INSTALL 3X-UI
# ══════════════════════════════════════════════════════════════

do_install_3xui() {
    banner
    echo -e "  ${CYAN}Installing latest 3x-ui Core...${NC}\n"
    echo -e "  ${GRAY}Source: github.com/MHSanaei/3x-ui${NC}\n"
    local yn=""
    read -rp "  Confirm install? (y/n): " yn || true
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return

    ufw allow 80/tcp   >> "$LOG_FILE" 2>&1 || true
    ufw allow 443/tcp  >> "$LOG_FILE" 2>&1 || true
    ufw allow 2053/tcp >> "$LOG_FILE" 2>&1 || true
    ufw allow 2096/tcp >> "$LOG_FILE" 2>&1 || true

    apt-get install -yq jq sqlite3 curl bc >> "$LOG_FILE" 2>&1 || true

    local install_script
    install_script=$(mktemp /tmp/3x-ui-install.XXXXXX.sh)
    info "Downloading installer to $install_script ..."
    if ! curl -fsSL -o "$install_script" https://raw.githubusercontent.com/MHSanaei/3x-ui/master/install.sh; then
        fail "Download failed. Check connectivity."
        rm -f "$install_script"
        pause; return
    fi
    chmod +x "$install_script"
    if ! bash "$install_script"; then
        fail "3x-ui installer failed."
        rm -f "$install_script"
        pause; return
    fi
    rm -f "$install_script"

    info "Applying Xray RAM Overload Protections (GOMEMLIMIT & GOGC)..."
    mkdir -p /etc/systemd/system/x-ui.service.d
    cat > /etc/systemd/system/x-ui.service.d/override.conf << 'EOF'
[Service]
Environment="GOMEMLIMIT=400MiB"
Environment="GOGC=30"
EOF
    systemctl daemon-reload >> "$LOG_FILE" 2>&1 || true
    systemctl restart x-ui >> "$LOG_FILE" 2>&1 || true
    ok "Anti-RAM leak protections active."

    sep
    ok "3x-ui installation complete."
    echo -e "  ${WHITE}Panel port  ${NC} 2053 (default)"
    echo -e "  ${WHITE}Sub port    ${NC} 2096 (default)"
    echo -e "  ${WHITE}Management  ${NC} type 'x-ui' to configure"
    sep
    pause
}

# ══════════════════════════════════════════════════════════════
# 5. INBOUND INJECTION
# ══════════════════════════════════════════════════════════════

build_xui_stream() {
    local net=$1 sec=$2 sni=$3 dest=$4 pbk=$5 priv=$6 sid=$7 port=$8 path=$9 sub_addr=${10}
    
    local TFO=false

    if [ "$sec" == "reality" ]; then
        jq -n -c \
            --arg sni "$sni" --arg dest "$dest" --arg pbk "$pbk" \
            --arg priv "$priv" --arg sid "$sid" --arg sub "$sub_addr" \
            --argjson port "$port" --argjson tfo "$TFO" \
        '{network:"tcp",security:"reality",realitySettings:{show:false,xver:0,dest:$dest,serverNames:[$sni],privateKey:$priv,minVersion:"1.2",maxVersion:"1.3",shortIds:[$sid],settings:{publicKey:$pbk,fingerprint:"chrome",spiderX:"/"}},tcpSettings:{acceptProxyProtocol:false,header:{type:"none"}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:30000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"same",dest:$sub,port:$port,remark:""}]}'

    elif [ "$sec" == "tls" ]; then
        if [ "$net" == "ws" ]; then
            jq -n -c \
                --arg sni "$sni" --arg path "$path" \
                --arg sub "$sub_addr" --argjson port "$port" --argjson tfo "$TFO" \
            '{network:"ws",security:"tls",tlsSettings:{serverName:$sni,minVersion:"1.2",maxVersion:"1.3",certificates:[{certificateFile:"/root/cert.crt",keyFile:"/root/private.key"}],alpn:["h2","http/1.1"],settings:{allowInsecure:false,fingerprint:"chrome"}},wsSettings:{acceptProxyProtocol:false,path:$path,host:$sni,headers:{"Host":$sni}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:30000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"tls",dest:$sub,port:$port,remark:""}]}'
        else
            jq -n -c \
                --arg sni "$sni" --arg sub "$sub_addr" \
                --argjson port "$port" --argjson tfo "$TFO" \
            '{network:"tcp",security:"tls",tlsSettings:{serverName:$sni,minVersion:"1.2",maxVersion:"1.3",certificates:[{certificateFile:"/root/cert.crt",keyFile:"/root/private.key"}],alpn:["h2","http/1.1"],settings:{allowInsecure:false,fingerprint:"chrome"}},tcpSettings:{acceptProxyProtocol:false,header:{type:"none"}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:30000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"tls",dest:$sub,port:$port,remark:""}]}'
        fi
    else
        if [ "$net" == "ws" ]; then
            if [ -z "$sni" ]; then
                jq -n -c \
                    --arg path "$path" --arg sub "$sub_addr" \
                    --argjson port "$port" --argjson tfo "$TFO" \
                '{network:"ws",security:"none",wsSettings:{acceptProxyProtocol:false,path:$path,host:"",headers:{}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:30000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"none",dest:$sub,port:$port,remark:""}]}'
            else
                jq -n -c \
                    --arg sni "$sni" --arg path "$path" --arg sub "$sub_addr" \
                    --argjson port "$port" --argjson tfo "$TFO" \
                '{network:"ws",security:"none",wsSettings:{acceptProxyProtocol:false,path:$path,host:$sni,headers:{"Host":$sni}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:30000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"none",dest:$sub,port:$port,remark:""}]}'
            fi
        else
            jq -n -c \
                --arg sub "$sub_addr" --argjson port "$port" --argjson tfo "$TFO" \
            '{network:"tcp",security:"none",tcpSettings:{acceptProxyProtocol:false,header:{type:"none"}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:30000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"none",dest:$sub,port:$port,remark:""}]}'
        fi
    fi
}

build_ss2022_settings() {
    local pass="$1" subid="$2"
    jq -n -c --arg pass "$pass" --arg sub "$subid" \
        '{method:"2022-blake3-aes-256-gcm",password:$pass,clients:[{password:$pass,email:"client",limitIp:0,totalGB:0,expiryTime:0,enable:true,tgId:0,subId:$sub}],network:"tcp,udp"}'
}

build_ss2022_stream() {
    local port="$1" sub_addr="$2"
    local TFO=false
    jq -n -c --arg sub "$sub_addr" --argjson port "$port" --argjson tfo "$TFO" \
        '{network:"tcp",security:"none",tcpSettings:{acceptProxyProtocol:false,header:{type:"none"}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:30000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"none",dest:$sub,port:$port,remark:""}]}'
}

inject_sql() {
    local port=$1 remark=$2 proto=$3 set=$4 stream=$5 sniff=$6
    local tag="inb-${port}"
    local s_set s_stream s_sniff
    s_set=$(echo "$set"       | sed "s/'/''/g")
    s_stream=$(echo "$stream" | sed "s/'/''/g")
    s_sniff=$(echo "$sniff"   | sed "s/'/''/g")
    sqlite3 /etc/x-ui/x-ui.db "DELETE FROM inbounds WHERE port=${port} OR tag='${tag}';" 2>/dev/null || true
    sqlite3 /etc/x-ui/x-ui.db "INSERT INTO inbounds (user_id,up,down,total,remark,enable,expiry_time,listen,port,protocol,settings,stream_settings,tag,sniffing) VALUES (1,0,0,0,'${remark}',1,0,'',${port},'${proto}','${s_set}','${s_stream}','${tag}','${s_sniff}');" 2>/dev/null || true
    ok "Port ${port} → ${remark}"
    ufw allow "${port}/tcp" >> "$LOG_FILE" 2>&1 || true
    ufw allow "${port}/udp" >> "$LOG_FILE" 2>&1 || true
}

do_inject_inbounds() {
    banner
    if [ ! -f /usr/local/x-ui/x-ui ]; then
        fail "3x-ui is not installed. Please run Option 1 from 3x-ui menu first."
        pause; return
    fi

    echo -e "  ${CYAN}Inbound Injection Protocol${NC}"
    echo -e "  ${WHITE}1${NC} Domain Mode (Cloudflare TLS, SS-2022)"
    echo -e "  ${WHITE}2${NC} IP Mode (Raw TCP, VMess-WS, SS-2022)"
    local I_MODE=""
    read -rp "  Choose option: " I_MODE || true

    local MASTER_UUID MASTER_SUBID SS_PASS SNIFF
    MASTER_UUID=$(cat /proc/sys/kernel/random/uuid)
    MASTER_SUBID=$(openssl rand -hex 8)
    SS_PASS=$(openssl rand -base64 32 | tr -d '\n')
    SNIFF=$(jq -n -c '{enabled:true,destOverride:["http","tls","quic"],metadataOnly:false,routeOnly:false}')

    echo ""
    echo -e "  ${CYAN}Configure Your Custom Ports (Press Enter to keep defaults)${NC}"
    local p_main p_fast p_game p_web
    p_main=""; p_fast=""; p_game=""; p_web=""
    read -rp "  VIP-Main Port [443]: " p_main; p_main=${p_main:-443}
    read -rp "  VIP-Fast Port [2095]: " p_fast; p_fast=${p_fast:-2095}
    if [ "$I_MODE" == "1" ]; then
        read -rp "  VIP-Gaming Port [2083]: " p_game; p_game=${p_game:-2083}
    else
        read -rp "  Alt-Gaming Port [2052]: " p_game; p_game=${p_game:-2052}
    fi
    read -rp "  VIP-Web Port [8443]: " p_web;  p_web=${p_web:-8443}

    for pp in "$p_main" "$p_fast" "$p_game" "$p_web"; do
        if ! validate_port "$pp"; then
            fail "Invalid port detected: $pp"; pause; return
        fi
    done

    echo ""
    info "Injecting 4 Ultra-Optimized Nodes..."

    if [ "$I_MODE" == "1" ]; then
        local DOMAIN=""
        read -rp "  Origin Domain (e.g. sub.domain.com): " DOMAIN || true
        [ -z "$DOMAIN" ] && { fail "Domain is required for Domain Mode."; pause; return; }
        validate_domain "$DOMAIN" || { fail "Invalid domain format."; pause; return; }

        if [ ! -f /root/cert.crt ] || [ ! -f /root/private.key ]; then
            info "SSL Certificate files missing in /root! Generating fallback certificates..."
            openssl req -x509 -newkey rsa:2048 -nodes -keyout /root/private.key -out /root/cert.crt -days 3650 -subj "/CN=${DOMAIN}" >/dev/null 2>&1 || true
            ok "Fallback SSL Certificate generated at /root/cert.crt"
        fi

        local VLESS_SET
        VLESS_SET=$(jq -n -c --arg id "$MASTER_UUID" --arg sub "$MASTER_SUBID" '{clients:[{id:$id,email:"client",flow:"",limitIp:0,totalGB:0,expiryTime:0,enable:true,tgId:0,subId:$sub}],decryption:"none",fallbacks:[]}')

        SET="$VLESS_SET"
        STREAM=$(build_xui_stream "ws" "tls" "$DOMAIN" "" "" "" "" "$p_main" "/$(openssl rand -hex 4)" "$DOMAIN")
        inject_sql "$p_main" "VIP-Main" "vless" "$SET" "$STREAM" "$SNIFF"

        SET=$(build_ss2022_settings "$SS_PASS" "$MASTER_SUBID")
        STREAM=$(build_ss2022_stream "$p_fast" "$DOMAIN")
        inject_sql "$p_fast" "VIP-Fast" "shadowsocks" "$SET" "$STREAM" "$SNIFF"

        SET="$VLESS_SET"
        STREAM=$(build_xui_stream "tcp" "tls" "$DOMAIN" "" "" "" "" "$p_game" "" "$DOMAIN")
        inject_sql "$p_game" "VIP-Gaming" "vless" "$SET" "$STREAM" "$SNIFF"

        STREAM=$(build_xui_stream "ws" "tls" "$DOMAIN" "" "" "" "" "$p_web" "/$(openssl rand -hex 4)" "$DOMAIN")
        inject_sql "$p_web" "VIP-Web" "vless" "$SET" "$STREAM" "$SNIFF"

    else
        local VPS_IP
        VPS_IP=$(get_server_ip)

        local SET_RAW SET_VMESS
        SET_RAW=$(jq -n -c --arg id "$MASTER_UUID" --arg sub "$MASTER_SUBID" '{clients:[{id:$id,email:"client",flow:"",limitIp:0,totalGB:0,expiryTime:0,enable:true,tgId:0,subId:$sub}],decryption:"none",fallbacks:[]}')
        SET_VMESS=$(jq -n -c --arg id "$MASTER_UUID" --arg sub "$MASTER_SUBID" '{clients:[{id:$id,alterId:0,email:"client",limitIp:0,totalGB:0,expiryTime:0,enable:true,tgId:0,subId:$sub}],disableInsecureEncryption:false}')

        SET="$SET_RAW"
        STREAM=$(build_xui_stream "tcp" "none" "$VPS_IP" "" "" "" "" "$p_main" "" "$VPS_IP")
        inject_sql "$p_main" "VIP-Main" "vless" "$SET" "$STREAM" "$SNIFF"

        SET=$(build_ss2022_settings "$SS_PASS" "$MASTER_SUBID")
        STREAM=$(build_ss2022_stream "$p_fast" "$VPS_IP")
        inject_sql "$p_fast" "VIP-Fast" "shadowsocks" "$SET" "$STREAM" "$SNIFF"

        SET="$SET_VMESS"
        STREAM=$(build_xui_stream "ws" "none" "" "" "" "" "" "$p_game" "/gaming" "$VPS_IP")
        inject_sql "$p_game" "Alt-Gaming" "vmess" "$SET" "$STREAM" "$SNIFF"

        SET="$SET_RAW"
        STREAM=$(build_xui_stream "tcp" "none" "$VPS_IP" "" "" "" "" "$p_web" "" "$VPS_IP")
        inject_sql "$p_web" "VIP-Web" "vless" "$SET" "$STREAM" "$SNIFF"
    fi

    if systemctl restart x-ui 2>/dev/null; then
        ok "x-ui restarted successfully."
    else
        warn "x-ui restart had issues — check: systemctl status x-ui"
    fi
    echo ""
    sep
    echo -e "  ${GREEN}✓ 4 inbounds injected.${NC}"
    echo -e "  ${WHITE}UUID   ${NC} $MASTER_UUID"
    echo -e "  ${WHITE}Sub ID ${NC} $MASTER_SUBID"
    sep
    pause
}

# ══════════════════════════════════════════════════════════════
# 6. SSH VPN CORE
# ══════════════════════════════════════════════════════════════

do_ssh_vpn() {
    banner
    echo -e "  ${CYAN}Installing SSH VPN...${NC}\n"

    export DEBIAN_FRONTEND=noninteractive
    apt-get install -yq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" openssh-server openssl ufw >> "$LOG_FILE" 2>&1 || true

    groupadd sshvpn 2>/dev/null || true

    sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
    grep -q '^PermitRootLogin' /etc/ssh/sshd_config || sed -i '1i PermitRootLogin yes' /etc/ssh/sshd_config
    cp -f /etc/ssh/sshd_config /etc/ssh/sshd_config.bak

    mkdir -p /etc/ssh/sshd_config.d
    local USE_DROPIN=false
    if echo "Include /etc/ssh/sshd_config.d/*.conf" > /tmp/mp-sshd-test.conf && sshd -t -f /tmp/mp-sshd-test.conf >/dev/null 2>&1; then
        USE_DROPIN=true
        rm -f /tmp/mp-sshd-test.conf
        if ! grep -q "^Include /etc/ssh/sshd_config.d/\*\.conf" /etc/ssh/sshd_config 2>/dev/null; then
            sed -i '1i Include /etc/ssh/sshd_config.d/*.conf' /etc/ssh/sshd_config
        fi
    else
        rm -f /tmp/mp-sshd-test.conf
        warn "OpenSSH does not support Include directive; falling back to inline config."
        sed -i '/# SSHVPN-GLOBAL/,/# SSHVPN-GLOBAL-END/d' /etc/ssh/sshd_config
        {
            printf '# SSHVPN-GLOBAL\n'
            printf 'UseDNS no\n'
            printf 'GSSAPIAuthentication no\n'
            printf 'IPQoS none\n'
            printf 'PrintMotd no\n'
            printf 'PrintLastLog no\n'
            printf 'MaxStartups 500:30:1000\n'
            printf 'MaxSessions 500\n'
            printf 'Compression no\n'
            printf 'TCPKeepAlive yes\n'
            printf 'ClientAliveInterval 60\n'
            printf 'ClientAliveCountMax 5\n'
            printf 'LoginGraceTime 30\n'
            printf 'Match Group sshvpn\n'
            printf '    PasswordAuthentication yes\n'
            printf '    PermitEmptyPasswords no\n'
            printf '    AllowTcpForwarding yes\n'
            printf '    X11Forwarding no\n'
            printf '    PermitTTY no\n'
            printf '# SSHVPN-GLOBAL-END\n'
        } >> /etc/ssh/sshd_config
    fi

    if [ "$USE_DROPIN" = true ]; then
        cat > /etc/ssh/sshd_config.d/99-mp-sshvpn.conf <<'SSHEOF'
# SSHVPN-GLOBAL
UseDNS no
GSSAPIAuthentication no
IPQoS none
PrintMotd no
PrintLastLog no
MaxStartups 500:30:1000
MaxSessions 500
Compression no
TCPKeepAlive yes
ClientAliveInterval 60
ClientAliveCountMax 5
LoginGraceTime 30
Match Group sshvpn
    PasswordAuthentication yes
    PermitEmptyPasswords no
    AllowTcpForwarding yes
    X11Forwarding no
    PermitTTY no
# SSHVPN-GLOBAL-END
SSHEOF
    fi

    local SSHPORT=""
    read -rp "  SSH Port [default 22]: " SSHPORT || true
    [ -z "$SSHPORT" ] && SSHPORT=22
    if ! validate_port "$SSHPORT"; then
        fail "Invalid port. Using 22."
        SSHPORT=22
    fi

    if [ "$USE_DROPIN" = true ]; then
        cat > /etc/ssh/sshd_config.d/50-mp-ports.conf <<SSHP
Port ${SSHPORT}
SSHP
    else
        sed -i '/^Port /d' /etc/ssh/sshd_config
        sed -i "1i Port ${SSHPORT}" /etc/ssh/sshd_config
    fi
    
    ufw limit "$SSHPORT/tcp" >> "$LOG_FILE" 2>&1 || true

    if ! ssh_restart; then
        fail "SSH VPN installation aborted due to config error."
        return
    fi
    touch /etc/sshvpn_installed
    touch /etc/sshvpn_users
    ok "SSH VPN Ready (Zero-RAM Native Anti-Bruteforce Active)."
    pause
}

# ══════════════════════════════════════════════════════════════
# SSH VPN CLIENT MANAGEMENT
# ══════════════════════════════════════════════════════════════

show_users_list() {
    if [ ! -s /etc/sshvpn_users ]; then
        echo -e "  ${GRAY}No clients found.${NC}"
        return
    fi
    local u EX ST
    while IFS= read -r u; do
        [ -z "$u" ] && continue
        EX=$(chage -l "$u" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs) || EX="unknown"
        ST=$(passwd -S "$u" 2>/dev/null | awk '{print $2}') || ST="?"
        [ "$ST" = "L" ] && ST="${RED}locked${NC}" || ST="${GREEN}active${NC}"
        echo -e "  ${WHITE}${u}${NC}  ${GRAY}[Expires: ${EX}]${NC}  ${ST}"
    done < /etc/sshvpn_users
}

do_add_user() {
    check_sshvpn || return
    banner
    echo -e "  ${WHITE}Add SSH Client${NC}\n"
    local uname=""
    read -rp "  Username [b to abort]: " uname || true
    [ -z "$uname" ] || [ "$uname" = "b" ] && return
    if ! validate_username "$uname"; then
        fail "Invalid username. Use a-z, 0-9, _, -. Max 32 chars."; pause; return
    fi
    if grep -qx "$uname" /etc/sshvpn_users 2>/dev/null; then
        fail "User already exists."; pause; return
    fi

    echo -e "\n  ${GRAY}Device Compatibility Mode:${NC}"
    echo -e "  ${CYAN}1${NC} Modern Phones (Fastest & Secure - v2rayNG, Shadowrocket, etc)"
    echo -e "  ${CYAN}2${NC} Old Phones (Enables legacy algorithms for outdated apps like NapsternetV)"
    local dev_opt=""
    read -rp "  Choose option [1/2, default: 1]: " dev_opt || true
    [ "$dev_opt" != "2" ] && dev_opt="1"

    local uport=""
    read -rp "  Port [default: $(main_port)]: " uport || true
    [ -z "$uport" ] && uport=$(main_port)
    if ! validate_port "$uport"; then
        fail "Invalid port."; pause; return
    fi
    if ! grep -q "^Port ${uport}$" /etc/ssh/sshd_config.d/50-mp-ports.conf 2>/dev/null; then
        echo "Port ${uport}" >> /etc/ssh/sshd_config.d/50-mp-ports.conf
        ufw limit "$uport/tcp" >> "$LOG_FILE" 2>&1 || true
    fi
    local upass=""
    read -rsp "  Password [blank = auto-generate]: " upass; echo ""
    if [ -z "$upass" ]; then
        upass=$(openssl rand -base64 15 | tr -dc 'A-Za-z0-9' | head -c 12)
        echo -e "  Auto-generated: ${CYAN}${upass}${NC}"
    fi
    local uexpiry=""
    read -rp "  Expiry date [YYYY-MM-DD / blank = never]: " uexpiry || true

    useradd -m -s /bin/false -G sshvpn -- "$uname" 2>/dev/null || usermod -aG sshvpn -- "$uname" 2>/dev/null || true
    echo "$uname:$upass" | chpasswd
    [ -n "$uexpiry" ] && validate_date "$uexpiry" && chage -E "$uexpiry" "$uname" || warn "Invalid date ignored."
    echo "$uname" >> /etc/sshvpn_users

    if [ "$dev_opt" == "2" ]; then
        local apply_legacy=true
        if grep -q "diffie-hellman-group14-sha1" /etc/ssh/sshd_config.d/98-mp-legacy.conf 2>/dev/null || grep -q "diffie-hellman-group14-sha1" /etc/ssh/sshd_config 2>/dev/null; then
            apply_legacy=false
        fi

        if [ "$apply_legacy" = true ]; then
            info "Applying legacy SSH algorithms globally for older devices..."
            if [ -d /etc/ssh/sshd_config.d ]; then
                cat > /etc/ssh/sshd_config.d/98-mp-legacy.conf << 'LEGACY'
KexAlgorithms +diffie-hellman-group14-sha1,diffie-hellman-group1-sha1
Ciphers +aes128-cbc,aes256-cbc,3des-cbc
MACs +hmac-sha1,hmac-sha1-96
HostKeyAlgorithms +ssh-rsa
LEGACY
            else
                sed -i '1i KexAlgorithms +diffie-hellman-group14-sha1,diffie-hellman-group1-sha1\nCiphers +aes128-cbc,aes256-cbc\nMACs +hmac-sha1\nHostKeyAlgorithms +ssh-rsa' /etc/ssh/sshd_config
            fi
        fi
    fi

    if ! ssh_restart; then
        fail "Failed to apply SSH config for new user."
        return
    fi
    
    local HOST URL
    HOST=$(get_host)
    URL="ssh://${uname}:${upass}@${HOST}:${uport}#${uname}-SSH"
    
    echo ""
    ok "Client created successfully."
    sep
    echo -e "  ${GRAY}Standard URL (For Modern Apps):${NC}"
    echo -e "  ${CYAN}${URL}${NC}\n"
    echo -e "  ${GRAY}Raw Format (For Old Apps / Manual entry):${NC}"
    echo -e "  ${WHITE}IP:Port  ${NC} ${HOST}:${uport}"
    echo -e "  ${WHITE}Username ${NC} ${uname}"
    echo -e "  ${WHITE}Password ${NC} ${upass}"
    sep
    pause
}

do_remove_user() {
    check_sshvpn || return
    banner
    echo -e "  ${WHITE}Remove SSH Client${NC}\n"
    show_users_list; echo ""
    local uname=""
    read -rp "  Username to remove [b to abort]: " uname || true
    [ -z "$uname" ] || [ "$uname" = "b" ] && return
    if ! validate_username "$uname"; then
        fail "Invalid username."; pause; return
    fi
    pkill -u "$uname" 2>/dev/null || true
    userdel -r -- "$uname" 2>/dev/null || true
    sed -i "/^${uname}$/d" /etc/sshvpn_users 2>/dev/null || true
    ssh_reload || true
    ok "Client ${uname} removed."
    pause
}

do_list_users() {
    check_sshvpn || return
    banner
    echo -e "  ${WHITE}SSH Clients${NC}\n"
    show_users_list
    pause
}

do_change_pass() {
    check_sshvpn || return
    banner
    echo -e "  ${WHITE}Change Password${NC}\n"
    show_users_list; echo ""
    local uname=""
    read -rp "  Username [b to abort]: " uname || true
    [ -z "$uname" ] || [ "$uname" = "b" ] && return
    if ! validate_username "$uname"; then
        fail "Invalid username."; pause; return
    fi
    local upass=""
    read -rsp "  New password [blank = auto-generate]: " upass; echo ""
    if [ -z "$upass" ]; then
        upass=$(openssl rand -base64 15 | tr -dc 'A-Za-z0-9' | head -c 12)
        echo -e "  Auto-generated: ${CYAN}${upass}${NC}"
    fi
    echo "$uname:$upass" | chpasswd
    ok "Password updated for ${uname}."
    pause
}

do_lock_user() {
    check_sshvpn || return
    banner
    echo -e "  ${WHITE}Lock / Unlock Client${NC}\n"
    show_users_list; echo ""
    local uname=""
    read -rp "  Username [b to abort]: " uname || true
    [ -z "$uname" ] || [ "$uname" = "b" ] && return
    if ! validate_username "$uname"; then
        fail "Invalid username."; pause; return
    fi
    echo -e "  ${GRAY}1.${NC} Lock   ${GRAY}2.${NC} Unlock"
    local ch=""
    read -rp "  Choose option: " ch || true
    case $ch in
        1) pkill -u "$uname" 2>/dev/null || true; passwd -l -- "$uname"; ok "Locked." ;;
        2) passwd -u -- "$uname"; ok "Unlocked." ;;
        *) fail "Invalid choice." ;;
    esac
    pause
}

do_change_port() {
    check_sshvpn || return
    banner
    echo -e "  ${WHITE}Change SSH Port${NC}\n"
    local cur np
    cur=$(main_port)
    echo -e "  Current port: ${CYAN}${cur}${NC}"
    read -rp "  New port [b to abort]: " np || true
    [ -z "$np" ] || [ "$np" = "b" ] && return
    if ! validate_port "$np"; then
        fail "Invalid port number."; pause; return
    fi
    ufw delete limit "$cur/tcp" 2>/dev/null || true
    ufw limit "$np/tcp" >> "$LOG_FILE" 2>&1 || true
    sed -i '/^Port /d' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/50-mp-ports.conf 2>/dev/null || true
    echo "Port ${np}" > /etc/ssh/sshd_config.d/50-mp-ports.conf
    if ssh_restart; then
        ok "Port changed from ${cur} to ${np}."
    else
        fail "sshd rejected config. Port NOT changed."
    fi
    pause
}

do_change_domain() {
    banner
    echo -e "  ${WHITE}Set Domain / IP Override${NC}\n"
    local d=""
    read -rp "  Domain [blank = use VPS IP]: " d || true
    if [ -n "$d" ]; then
        if validate_domain "$d"; then
            echo "$d" > /etc/sshvpn_domain; ok "Domain set to ${d}."
        else
            fail "Invalid domain format."
        fi
    else
        rm -f /etc/sshvpn_domain; ok "Using VPS IP: $(get_server_ip)"
    fi
    pause
}

# ══════════════════════════════════════════════════════════════
# 7. MASTER DNS VPN CORE
# ══════════════════════════════════════════════════════════════

do_install_masterdnsvpn() {
    banner
    echo -e "  ${CYAN}Installing MasterDnsVPN...${NC}\n"
    echo -e "  ${GRAY}Source: github.com/masterking32/MasterDnsVPN${NC}\n"
    local yn=""
    read -rp "  Confirm install? (y/n): " yn || true
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return

    info "Unbinding local Port 53 and opening firewall..."
    
    mkdir -p /etc/systemd/resolved.conf.d/
    if [ -f /etc/systemd/resolved.conf.d/mp-optimizer-dns.conf ]; then
        sed -i 's/DNSStubListener=yes/DNSStubListener=no/g' /etc/systemd/resolved.conf.d/mp-optimizer-dns.conf
    else
        cat > /etc/systemd/resolved.conf.d/mp-optimizer-dns.conf <<'RESOLV_EOF'
[Resolve]
DNS=9.9.9.9 76.76.2.0
DNSStubListener=no
RESOLV_EOF
    fi
    
    if [ -L /etc/resolv.conf ]; then
        rm -f /etc/resolv.conf
    else
        chattr -i /etc/resolv.conf 2>/dev/null || true
        rm -f /etc/resolv.conf
    fi
    ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
    systemctl restart systemd-resolved >> "$LOG_FILE" 2>&1 || true

    ufw allow 53/udp >> "$LOG_FILE" 2>&1 || true
    ufw allow 53/tcp >> "$LOG_FILE" 2>&1 || true
    iptables -I INPUT 1 -p udp --dport 53 -j ACCEPT 2>/dev/null || true
    iptables -I INPUT 1 -p tcp --dport 53 -j ACCEPT 2>/dev/null || true
    ip6tables -I INPUT 1 -p udp --dport 53 -j ACCEPT 2>/dev/null || true
    ip6tables -I INPUT 1 -p tcp --dport 53 -j ACCEPT 2>/dev/null || true
    iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
    ip6tables-save > /etc/iptables/rules.v6 2>/dev/null || true
    netfilter-persistent save >> "$LOG_FILE" 2>&1 || true

    info "Downloading and executing MasterDnsVPN auto-installer..."
    bash <(curl -Ls https://raw.githubusercontent.com/masterking32/MasterDnsVPN/main/server_linux_install.sh)
    
    echo ""
    sep
    ok "MasterDnsVPN installation script completed."
    echo -e "  ${WHITE}Port 53 is now completely free and handling tunnel traffic.${NC}"
    sep
    pause
}

# ══════════════════════════════════════════════════════════════
# SYSTEM MANAGEMENT & SCHEDULER
# ══════════════════════════════════════════════════════════════

do_auto_reboot() {
    banner
    echo -e "  ${WHITE}Auto-Reboot Scheduler${NC}\n"

    local CURRENT_TIME
    CURRENT_TIME=$(date '+%Y-%m-%d %H:%M:%S %Z')
    echo -e "  ${GRAY}Current VPS Time:${NC} ${CYAN}${CURRENT_TIME}${NC}\n"

    echo -e "  ${GRAY}1.${NC} Set/Update daily auto-reboot time"
    echo -e "  ${GRAY}2.${NC} Disable daily auto-reboot"
    echo -e "  ${GRAY}0.${NC} Cancel"
    echo ""
    local opt=""
    read -rp "  Choose option: " opt || true

    if [ "$opt" == "1" ]; then
        local r_hour r_min tmpfile
        read -rp "  Enter Reboot Hour (0-23): " r_hour || true
        read -rp "  Enter Reboot Minute (0-59): " r_min || true

        if ! [[ "$r_hour" =~ ^[0-9]+$ ]] || ! [[ "$r_min" =~ ^[0-9]+$ ]] || [ "$r_hour" -lt 0 ] || [ "$r_hour" -gt 23 ] || [ "$r_min" -lt 0 ] || [ "$r_min" -gt 59 ]; then
            fail "Invalid time format. Must be numeric."
            pause; return
        fi

        export DEBIAN_FRONTEND=noninteractive
        apt-get install -yq cron >> "$LOG_FILE" 2>&1 || true
        systemctl enable cron >> "$LOG_FILE" 2>&1 || true
        systemctl start cron >> "$LOG_FILE" 2>&1 || true

        tmpfile=$(mktemp /tmp/mp-cron.XXXXXX)
        crontab -l 2>/dev/null | grep -v '/sbin/reboot' | grep -v '/sbin/shutdown -r' > "$tmpfile" || true
        echo "${r_min} ${r_hour} * * * /sbin/reboot" >> "$tmpfile"
        crontab "$tmpfile"
        rm -f "$tmpfile"

        printf -v p_hour "%02d" "$r_hour"
        printf -v p_min  "%02d" "$r_min"

        echo ""
        ok "Auto-reboot scheduled for ${p_hour}:${p_min} server time every day."

    elif [ "$opt" == "2" ]; then
        local tmpfile
        tmpfile=$(mktemp /tmp/mp-cron.XXXXXX)
        crontab -l 2>/dev/null | grep -v '/sbin/reboot' | grep -v '/sbin/shutdown -r' > "$tmpfile" || true
        crontab "$tmpfile"
        rm -f "$tmpfile"
        echo ""
        ok "Daily auto-reboot disabled."
    fi
    pause
}

do_server_info() {
    banner
    echo -e "  ${WHITE}Node Telemetry${NC}\n"
    local BBR ECN QDISC BRUTAL
    BBR=$(sysctl net.ipv4.tcp_congestion_control 2>/dev/null | awk '{print $3}') || BBR="?"
    ECN=$(sysctl net.ipv4.tcp_ecn 2>/dev/null | awk '{print $3}') || ECN="?"
    QDISC=$(sysctl net.core.default_qdisc 2>/dev/null | awk '{print $3}') || QDISC="?"
    if lsmod | grep -q "tcp_brutal"; then BRUTAL="${GREEN}Loaded${NC}"; else BRUTAL="${GRAY}Not Loaded${NC}"; fi

    echo -e "  ${GRAY}VPS IP     ${NC} $(get_server_ip)"
    echo -e "  ${GRAY}Server Time${NC} $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo -e "  ${GRAY}RAM        ${NC} $(free -h | awk '/^Mem:/{print $3" / "$2}')"
    echo -e "  ${GRAY}ZRAM (Swap)${NC} $(free -h | awk '/^Swap:/{print $3" / "$2}')"
    echo -e "  ${GRAY}BBR        ${NC} $BBR"
    echo -e "  ${GRAY}Qdisc      ${NC} $QDISC"
    echo -e "  ${GRAY}TCP Brutal ${NC} $BRUTAL"
    echo -e "  ${GRAY}ECN        ${NC} $ECN  (1=on is correct)"
    echo -e "  ${GRAY}FD Limit   ${NC} $(ulimit -n)"
    echo -e "  ${GRAY}DNS        ${NC} $(grep nameserver /etc/resolv.conf 2>/dev/null | awk '{printf $2" "}')"
    echo -e "  ${GRAY}3x-ui      ${NC} $(systemctl is-active x-ui 2>/dev/null)"
    echo -e "  ${GRAY}SSH VPN    ${NC} $([ -f /etc/sshvpn_installed ] && echo installed || echo 'not installed')"

    if crontab -l 2>/dev/null | grep -q '/sbin/reboot'; then
        local R_JOB R_MIN R_HR PR_HR PR_MIN
        R_JOB=$(crontab -l 2>/dev/null | grep '/sbin/reboot') || R_JOB=""
        R_MIN=$(echo "$R_JOB" | awk '{print $1}')
        R_HR=$(echo "$R_JOB" | awk '{print $2}')
        printf -v PR_HR "%02d" "$R_HR"
        printf -v PR_MIN "%02d" "$R_MIN"
        echo -e "  ${GRAY}Auto-Reboot${NC} Scheduled at ${PR_HR}:${PR_MIN} daily"
    else
        echo -e "  ${GRAY}Auto-Reboot${NC} Disabled"
    fi
    pause
}

do_deep_clean() {
    banner
    echo -e "  ${CYAN}System Deep Clean & Cache Flush${NC}\n"
    
    local before_ram
    before_ram=$(free -m | awk '/^Mem:/{print $3}')
    info "RAM used before: ${before_ram} MB"

    info "Cleaning APT cache and orphaned packages..."
    apt-get autoremove -y >/dev/null 2>&1 || true
    apt-get clean >/dev/null 2>&1 || true

    info "Vacuuming Systemd Journal Logs (keeping last 2 days)..."
    journalctl --vacuum-time=2d >/dev/null 2>&1 || true

    info "Clearing leftover installation temp files..."
    rm -rf /tmp/3x-ui-install.* /tmp/mp-cron.* /tmp/mp-sshd-test.* /tmp/tcp-brutal* 2>/dev/null || true

    info "Flushing RAM Caches..."
    sync; sync; sync
    echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
    
    if [ -b /dev/zram0 ]; then
        info "Resetting ZRAM Engine..."
        systemctl restart zramswap 2>/dev/null || true
    else
        swapoff -a 2>/dev/null && swapon -a 2>/dev/null || true
    fi

    local after_ram
    after_ram=$(free -m | awk '/^Mem:/{print $3}')
    local freed=$((before_ram - after_ram))
    [ "$freed" -lt 0 ] && freed=0

    echo ""
    ok "System Deep Clean completed successfully."
    echo -e "  ${WHITE}RAM Freed: ${GREEN}${freed} MB${NC}"
    pause
}

# ══════════════════════════════════════════════════════════════
# UNINSTALLERS
# ══════════════════════════════════════════════════════════════

do_uninstall_masterdnsvpn() {
    banner
    echo -e "  ${RED}WARNING: Removes MasterDnsVPN and all its data.${NC}\n"
    local yn=""
    read -rp "  Confirm? (y/n): " yn || true
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return
    bash <(curl -Ls https://raw.githubusercontent.com/masterking32/MasterDnsVPN/main/server_linux_install.sh) --uninstall
    ok "MasterDnsVPN fully removed."
    pause
}

do_uninstall_sshvpn() {
    banner
    echo -e "  ${RED}WARNING: Removes all SSH VPN clients and config.${NC}\n"
    local yn=""
    read -rp "  Confirm? (y/n): " yn || true
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return
    if [ -f /etc/sshvpn_users ]; then
        local u
        while IFS= read -r u; do
            [ -z "$u" ] && continue
            pkill -u "$u" 2>/dev/null || true
            userdel -r -- "$u" 2>/dev/null || true
            ok "Removed user: $u"
        done < /etc/sshvpn_users
    fi
    rm -f /etc/ssh/sshd_config.d/99-mp-sshvpn.conf /etc/ssh/sshd_config.d/50-mp-ports.conf /etc/ssh/sshd_config.d/98-mp-legacy.conf
    rm -f /etc/sshvpn_installed /etc/sshvpn_users /etc/sshvpn_domain
    groupdel sshvpn 2>/dev/null || true
    ssh_restart || true
    ok "SSH VPN fully removed."
    pause
}

do_uninstall_3xui() {
    banner
    echo -e "  ${RED}WARNING: Removes 3x-ui and all its data.${NC}\n"
    local yn=""
    read -rp "  Confirm? (y/n): " yn || true
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return
    systemctl stop x-ui 2>/dev/null || true
    systemctl disable x-ui 2>/dev/null || true
    if [ -f /usr/local/x-ui/x-ui ]; then
        /usr/local/x-ui/x-ui uninstall 2>/dev/null || true
    fi
    rm -rf /usr/local/x-ui /etc/x-ui
    rm -f /etc/systemd/system/x-ui.service /usr/bin/x-ui
    systemctl daemon-reload
    ok "3x-ui removed."
    pause
}

do_remove_script() {
    banner
    echo -e "  ${RED}WARNING: This will permanently delete the 'mp-core' tool from your VPS.${NC}\n"
    local yn=""
    read -rp "  Confirm self-destruct? (y/n): " yn || true
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return
    rm -f /usr/local/bin/mp-core
    echo -e "  ${GREEN}✓ mp-core script successfully removed.${NC}"
    exit 0
}

# ══════════════════════════════════════════════════════════════
# FACTORY RESET (PATCHED FLUSH)
# ══════════════════════════════════════════════════════════════

do_factory_reset() {
    banner
    echo -e "  ${RED}WARNING: Wipes ALL users, settings, and components.${NC}"
    local confirm=""
    read -rp "  Type 'RESET' to confirm: " confirm || true
    [ "$confirm" != "RESET" ] && return

    local BACKUP_DIR
    BACKUP_DIR="/root/mp-backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP_DIR"
    cp -a /etc/ssh/sshd_config "$BACKUP_DIR/" 2>/dev/null || true
    cp -a /etc/ssh/sshd_config.d "$BACKUP_DIR/" 2>/dev/null || true
    cp -a /etc/x-ui "$BACKUP_DIR/" 2>/dev/null || true
    cp -a /etc/sshvpn_users "$BACKUP_DIR/" 2>/dev/null || true
    tar czf "${BACKUP_DIR}.tar.gz" -C /root "$(basename "$BACKUP_DIR")" 2>/dev/null || true
    rm -rf "$BACKUP_DIR"
    ok "Pre-wipe backup saved to ${BACKUP_DIR}.tar.gz"

    command -v ufw >/dev/null 2>&1 && ufw --force reset >> "$LOG_FILE" 2>&1 || true
    rm -f /etc/NetworkManager/conf.d/mp-optimizer-dns.conf
    systemctl reload NetworkManager 2>/dev/null || true

    if [ -f /etc/sshvpn_users ]; then
        local u
        while IFS= read -r u; do
            [ -z "$u" ] && continue
            pkill -u "$u" 2>/dev/null || true
            userdel -r -- "$u" 2>/dev/null || true
            ok "Removed user: ${u}"
        done < /etc/sshvpn_users
        rm -f /etc/sshvpn_users
    fi

    rm -f /etc/ssh/sshd_config.d/99-mp-sshvpn.conf /etc/ssh/sshd_config.d/50-mp-ports.conf /etc/ssh/sshd_config.d/98-mp-legacy.conf
    groupdel sshvpn 2>/dev/null || true
    rm -f /etc/sshvpn_installed /etc/sshvpn_domain

    rm -f /etc/sysctl.d/99-mp-optimizer.conf
    rm -f /etc/security/limits.d/99-mp-optimizer.conf
    rm -f /etc/modprobe.d/mp-optimizer-blacklist.conf
    rm -f /etc/systemd/journald.conf.d/mp-optimizer.conf
    rm -f /etc/systemd/resolved.conf.d/mp-optimizer-dns.conf
    rm -f /etc/systemd/system/mp-optimizer-boot.service
    rm -f /usr/local/bin/mp-optimizer-boot.sh

    for f in /etc/systemd/system.conf /etc/systemd/user.conf; do
        sed -i '/DefaultLimitNOFILE/d' "$f" 2>/dev/null || true
    done

    sysctl --system >> "$LOG_FILE" 2>&1 || true

    systemctl stop zramswap 2>/dev/null || true
    apt-get purge -y zram-tools 2>/dev/null || true
    rm -f /etc/default/zramswap
    swapoff /swapfile 2>/dev/null || true
    rm -f /swapfile
    sed -i '/\/swapfile/d' /etc/fstab

    # Dynamic Firewall Flush (Patched)
    for cmd in "iptables" "ip6tables"; do
        $cmd -D OUTPUT -o lo -j ACCEPT 2>/dev/null || true
        
        while $cmd -S OUTPUT 2>/dev/null | grep -q -- "-p udp -m udp --dport 53 -j ACCEPT"; do
            local rule
            rule=$($cmd -S OUTPUT | grep -- "-p udp -m udp --dport 53 -j ACCEPT" | head -n 1 | sed 's/^-A OUTPUT //')
            $cmd -D OUTPUT $rule 2>/dev/null || break
        done
        while $cmd -S OUTPUT 2>/dev/null | grep -q -- "-p tcp -m tcp --dport 53 -j ACCEPT"; do
            local rule
            rule=$($cmd -S OUTPUT | grep -- "-p tcp -m tcp --dport 53 -j ACCEPT" | head -n 1 | sed 's/^-A OUTPUT //')
            $cmd -D OUTPUT $rule 2>/dev/null || break
        done

        $cmd -D OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
        $cmd -D OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true
        $cmd -t mangle -D POSTROUTING -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
    done

    mkdir -p /etc/iptables
    iptables-save  > /etc/iptables/rules.v4 2>/dev/null || true
    ip6tables-save > /etc/iptables/rules.v6 2>/dev/null || true

    if [ -L /etc/resolv.conf ]; then
        rm -f /etc/resolv.conf
    else
        chattr -i /etc/resolv.conf 2>/dev/null || true
        rm -f /etc/resolv.conf
    fi
    {
        printf 'nameserver 8.8.8.8\n'
        printf 'nameserver 1.1.1.1\n'
    } > /etc/resolv.conf
    systemctl enable systemd-resolved 2>/dev/null || true
    systemctl restart systemd-resolved 2>/dev/null || true

    local tmpfile
    tmpfile=$(mktemp /tmp/mp-cron.XXXXXX)
    crontab -l 2>/dev/null | grep -v '/sbin/reboot' | grep -v '/sbin/shutdown -r' > "$tmpfile" || true
    crontab "$tmpfile"
    rm -f "$tmpfile"

    if [ -f /usr/local/x-ui/x-ui ]; then
        systemctl stop x-ui 2>/dev/null || true
        /usr/local/x-ui/x-ui uninstall 2>/dev/null || true
        rm -rf /usr/local/x-ui /etc/x-ui
    fi
    
    bash <(curl -Ls https://raw.githubusercontent.com/masterking32/MasterDnsVPN/main/server_linux_install.sh) --uninstall >/dev/null 2>&1 || true
    
    systemctl daemon-reload
    ok "Factory Reset Complete."
    log "Factory reset performed"
    pause
}

# ══════════════════════════════════════════════════════════════
# MENUS
# ══════════════════════════════════════════════════════════════

menu_3xui() {
    while true; do
        banner
        echo -e "  ${GRAY}3X-UI MANAGEMENT${NC}"
        echo -e "  ${CYAN}1${NC}   Install 3x-ui Core"
        echo -e "  ${CYAN}2${NC}   Inject 4 VIP Inbounds"
        echo ""
        echo -e "  ${GRAY}0   Back to the main page${NC}"
        echo ""
        local ch=""
        read -rp "  Choose option: " ch || true
        case $ch in
            1) do_install_3xui ;;
            2) do_inject_inbounds ;;
            0) return ;;
            *) fail "Invalid command."; sleep 1 ;;
        esac
    done
}

menu_sshvpn() {
    while true; do
        banner
        echo -e "  ${GRAY}SSH VPN MANAGEMENT${NC}"
        echo -e "  ${CYAN}1${NC}   Install SSH VPN"
        echo -e "  ${CYAN}2${NC}   Add Client"
        echo -e "  ${CYAN}3${NC}   Remove Client"
        echo -e "  ${CYAN}4${NC}   List Clients"
        echo -e "  ${CYAN}5${NC}   Lock/Unlock Client"
        echo -e "  ${CYAN}6${NC}   Change Port"
        echo -e "  ${CYAN}7${NC}   Set Domain"
        echo -e "  ${CYAN}8${NC}   Change Password"
        echo ""
        echo -e "  ${GRAY}0   Back to the main page${NC}"
        echo ""
        local ch=""
        read -rp "  Choose option: " ch || true
        case $ch in
            1) do_ssh_vpn ;;
            2) do_add_user ;;
            3) do_remove_user ;;
            4) do_list_users ;;
            5) do_lock_user ;;
            6) do_change_port ;;
            7) do_change_domain ;;
            8) do_change_pass ;;
            0) return ;;
            *) fail "Invalid command."; sleep 1 ;;
        esac
    done
}

menu_masterdnsvpn() {
    while true; do
        banner
        echo -e "  ${GRAY}MASTER DNS VPN MANAGEMENT${NC}"
        echo -e "  ${CYAN}1${NC}   Install MasterDnsVPN"
        echo ""
        echo -e "  ${GRAY}0   Back to the main page${NC}"
        echo ""
        local ch=""
        read -rp "  Choose option: " ch || true
        case $ch in
            1) do_install_masterdnsvpn ;;
            0) return ;;
            *) fail "Invalid command."; sleep 1 ;;
        esac
    done
}

menu_uninstall() {
    while true; do
        banner
        echo -e "  ${GRAY}UNINSTALLERS${NC}"
        echo -e "  ${RED}1${NC}   Uninstall 3x-ui"
        echo -e "  ${RED}2${NC}   Uninstall SSH VPN"
        echo -e "  ${RED}3${NC}   Uninstall MasterDnsVPN"
        echo -e "  ${RED}4${NC}   Remove mp-core Script"
        echo ""
        echo -e "  ${GRAY}DANGER ZONE${NC}"
        echo -e "  ${RED}99${NC}  Factory Reset"
        echo ""
        echo -e "  ${GRAY}0   Back to the main page${NC}"
        echo ""
        local ch=""
        read -rp "  Choose option: " ch || true
        case $ch in
            1)  do_uninstall_3xui ;;
            2)  do_uninstall_sshvpn ;;
            3)  do_uninstall_masterdnsvpn ;;
            4)  do_remove_script ;;
            99) do_factory_reset ;;
            0)  return ;;
            *)  fail "Invalid command."; sleep 1 ;;
        esac
    done
}

run_menu() {
    while true; do
        banner
        echo -e "  ${GRAY}MAIN MENU${NC}"
        echo -e "  ${CYAN}1${NC}   Check IP Reachability (Check-Host Ping)"
        echo -e "  ${CYAN}2${NC}   Ultra Optimizer (BBR · TCP Brutal · DNS · ZRAM)"
        echo -e "  ${CYAN}3${NC}   Smart MTU Auto-Scanner & Applier"
        echo -e "  ${CYAN}4${NC}   Top 20 DNS Benchmark & Auto-Apply"
        echo -e "  ${CYAN}5${NC}   3x-ui Management"
        echo -e "  ${CYAN}6${NC}   SSH VPN Management"
        echo -e "  ${CYAN}7${NC}   MasterDnsVPN Management"
        echo -e "  ${CYAN}8${NC}   Node Telemetry"
        echo -e "  ${CYAN}9${NC}   Auto-Reboot Scheduler"
        echo -e "  ${CYAN}10${NC}  System Deep Clean & Cache Flush"
        echo -e "  ${CYAN}11${NC}  Uninstallers"
        echo ""
        echo -e "  ${GRAY}0   Exit${NC}"
        echo ""
        local ch=""
        read -rp "  Choose option: " ch || true
        case $ch in
            1)  do_ping_check ;;
            2)  do_optimizer ;;
            3)  do_mtu_scanner ;;
            4)  do_dns_benchmark ;;
            5)  menu_3xui ;;
            6)  menu_sshvpn ;;
            7)  menu_masterdnsvpn ;;
            8)  do_server_info ;;
            9)  do_auto_reboot ;;
            10) do_deep_clean ;;
            11) menu_uninstall ;;
            0)  clear; exit 0 ;;
            *)  fail "Invalid command."; sleep 1 ;;
        esac
    done
}

run_menu
INNEREOF

chmod +x /usr/local/bin/mp-core
mp-core
