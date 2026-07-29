cat << 'INNEREOF' > /usr/local/bin/mp-core
#!/bin/bash

# ╔══════════════════════════════════════════════════════════════╗
# ║                  MP-CORE NEXUS — Ultra Edition               ║
# ║     Optimizer · SSH VPN · 3x-ui · Inbound Injection          ║
# ╚══════════════════════════════════════════════════════════════╝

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
log()  { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"; }

if [ "$(id -u)" -ne 0 ]; then
    fail "Root required. Run as root or with sudo."; exit 1
fi

GLOBAL_IP=""
get_server_ip() {
    if [ -z "$GLOBAL_IP" ]; then
        GLOBAL_IP=$(curl -s4 --max-time 5 ifconfig.me 2>/dev/null)
        [ -z "$GLOBAL_IP" ] && GLOBAL_IP=$(curl -s4 --max-time 5 api.ipify.org 2>/dev/null)
        [ -z "$GLOBAL_IP" ] && GLOBAL_IP=$(ip route get 1.1.1.1 2>/dev/null | awk '{print $7}' | head -1)
    fi
    echo "$GLOBAL_IP"
}

get_host()  { [ -f /etc/sshvpn_domain ] && cat /etc/sshvpn_domain || get_server_ip; }
main_port() { local p; p=$(grep "^Port " /etc/ssh/sshd_config | awk '{print $2}' | head -1); [ -z "$p" ] && echo "22" || echo "$p"; }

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
        [ -f /etc/ssh/sshd_config.bak ] && cp /etc/ssh/sshd_config.bak /etc/ssh/sshd_config
        return 1
    fi
    systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || true
}

check_sshvpn() {
    if [ ! -f /etc/sshvpn_installed ]; then
        fail "SSH VPN not installed. Run option 4 first."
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
    command -v jq >/dev/null 2>&1 || apt-get install -yq jq >/dev/null 2>&1
    command -v curl >/dev/null 2>&1 || apt-get install -yq curl >/dev/null 2>&1

    info "Fetching master list of Iran testing nodes..."
    local nodes_json
    nodes_json=$(curl -s --max-time 10 -H "Accept: application/json" "https://check-host.net/nodes/hosts")
    
    local ir_keys
    ir_keys=$(echo "$nodes_json" | jq -r '.nodes | to_entries[] | select(.value.location[0] == "ir") | .key' 2>/dev/null)

    if [ -z "$ir_keys" ]; then
        ir_keys="ir1.node.check-host.net ir3.node.check-host.net ir4.node.check-host.net ir5.node.check-host.net ir6.node.check-host.net ir7.node.check-host.net ir8.node.check-host.net"
    fi

    local node_query=""
    for k in $ir_keys; do
        node_query="${node_query}&node=${k}"
    done

    local int_keys="us1.node.check-host.net de4.node.check-host.net nl1.node.check-host.net sg1.node.check-host.net"
    for k in $int_keys; do
        node_query="${node_query}&node=${k}"
    done

    info "Initiating ping tests (this will take ~10 seconds)..."
    local init_res
    init_res=$(curl -s -H "Accept: application/json" "https://check-host.net/check-ping?host=${ip}${node_query}")
    
    local req_id
    req_id=$(echo "$init_res" | jq -r '.request_id // empty' 2>/dev/null)
    
    if [ -z "$req_id" ]; then
        fail "Could not connect to Check-Host API. Check DNS or API limits."
        pause; return
    fi

    info "Waiting for ping results to populate..."
    sleep 8

    local result
    result=$(curl -s -H "Accept: application/json" "https://check-host.net/check-result/${req_id}")

    if [ "$result" == "{}" ] || [ -z "$result" ]; then
        sleep 4
        result=$(curl -s -H "Accept: application/json" "https://check-host.net/check-result/${req_id}")
    fi

    echo ""
    sep
    echo -e "  ${YELLOW}🇮🇷 IRAN NETWORKS (PRIORITY)${NC}"
    sep

    local ir_count=0
    for k in $ir_keys; do
        ir_count=$((ir_count+1))
        local city
        city=$(echo "$nodes_json" | jq -r ".nodes[\"$k\"].location[2] // empty" 2>/dev/null)
        [ -z "$city" ] && city=$(echo "$k" | cut -d'.' -f1)

        local status ms
        status=$(echo "$result" | jq -r ".\"$k\"[0][0][0]? // \"TIMEOUT\"" 2>/dev/null)
        
        if [ "$status" == "OK" ]; then
            ms=$(echo "$result" | jq -r ".\"$k\"[0][0][1]? * 1000 | round" 2>/dev/null)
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
        country=$(echo "$nodes_json" | jq -r ".nodes[\"$k\"].location[1] // empty" 2>/dev/null)
        city=$(echo "$nodes_json" | jq -r ".nodes[\"$k\"].location[2] // empty" 2>/dev/null)
        
        [ -z "$country" ] && country="Global"
        [ -z "$city" ] && city=$(echo "$k" | cut -d'.' -f1)

        local status ms
        status=$(echo "$result" | jq -r ".\"$k\"[0][0][0]? // \"TIMEOUT\"" 2>/dev/null)
        
        if [ "$status" == "OK" ]; then
            ms=$(echo "$result" | jq -r ".\"$k\"[0][0][1]? * 1000 | round" 2>/dev/null)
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

    info "Installing required packages..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y >> "$LOG_FILE" 2>&1
    apt-get install -yq --fix-missing \
        ethtool irqbalance iproute2 curl net-tools \
        util-linux ufw iptables iptables-persistent \
        netfilter-persistent fail2ban bc >> "$LOG_FILE" 2>&1
    ok "Packages ready."

    info "Loading BBR + fq modules..."
    modprobe tcp_bbr 2>/dev/null || true
    modprobe nf_conntrack 2>/dev/null || true

    RAMGB=$(free -m | awk '/Mem/{print int($2/1024)}')
    if   [ "$RAMGB" -ge 4 ]; then CONNTRACK_MAX=1048576
    elif [ "$RAMGB" -ge 2 ]; then CONNTRACK_MAX=524288
    else CONNTRACK_MAX=131072; fi

    info "Writing max-performance sysctl profile..."
    sed -i '/# MP-OPTIMIZER START/,/# MP-OPTIMIZER END/d' /etc/sysctl.conf

    printf '\n# MP-OPTIMIZER START ──────────────────────────────────────────\n' >> /etc/sysctl.conf

    # Core Congestion Control
    printf 'net.core.default_qdisc = fq\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_congestion_control = bbr\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_ecn = 0\n' >> /etc/sysctl.conf

    # Maximum Bandwidth Memory Windows (64MB Max, Dynamic Scaling)
    printf 'net.core.rmem_max = 67108864\n' >> /etc/sysctl.conf
    printf 'net.core.wmem_max = 67108864\n' >> /etc/sysctl.conf
    printf 'net.core.rmem_default = 262144\n' >> /etc/sysctl.conf
    printf 'net.core.wmem_default = 262144\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_rmem = 4096 87380 67108864\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_wmem = 4096 65536 67108864\n' >> /etc/sysctl.conf
    
    # Accelerated UDP Buffers for HTTP/3, QUIC & High-Speed Tunneling
    printf 'net.ipv4.udp_mem = 65536 131072 262144\n' >> /etc/sysctl.conf
    printf 'net.ipv4.udp_rmem_min = 65536\n' >> /etc/sysctl.conf
    printf 'net.ipv4.udp_wmem_min = 65536\n' >> /etc/sysctl.conf
    printf 'net.core.optmem_max = 65536\n' >> /etc/sysctl.conf

    # High Concurrency & Port Reuse
    printf 'net.core.somaxconn = 65535\n' >> /etc/sysctl.conf
    printf 'net.core.netdev_max_backlog = 250000\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_max_syn_backlog = 65535\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_max_tw_buckets = 1440000\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_tw_reuse = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_fin_timeout = 15\n' >> /etc/sysctl.conf
    printf 'net.ipv4.ip_local_port_range = 1024 65535\n' >> /etc/sysctl.conf

    # Web Browsing & Fast Latency Tweaks
    printf 'net.ipv4.tcp_notsent_lowat = 16384\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_autocorking = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_slow_start_after_idle = 0\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_fastopen = 3\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_window_scaling = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_no_metrics_save = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_moderate_rcvbuf = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_timestamps = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_adv_win_scale = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_sack = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_dsack = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_mtu_probing = 1\n' >> /etc/sysctl.conf

    # Keepalive & Security
    printf 'net.ipv4.tcp_syncookies = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_max_orphans = 65536\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_keepalive_time = 60\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_keepalive_intvl = 10\n' >> /etc/sysctl.conf
    printf 'net.ipv4.tcp_keepalive_probes = 6\n' >> /etc/sysctl.conf

    printf "net.netfilter.nf_conntrack_max = %s\n" "$CONNTRACK_MAX" >> /etc/sysctl.conf
    printf 'net.netfilter.nf_conntrack_tcp_timeout_established = 600\n' >> /etc/sysctl.conf
    printf 'net.netfilter.nf_conntrack_tcp_timeout_time_wait = 30\n' >> /etc/sysctl.conf
    printf 'net.netfilter.nf_conntrack_udp_timeout = 30\n' >> /etc/sysctl.conf
    printf 'net.netfilter.nf_conntrack_udp_timeout_stream = 60\n' >> /etc/sysctl.conf

    printf 'net.ipv4.ip_forward = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.conf.all.forwarding = 1\n' >> /etc/sysctl.conf

    printf 'net.ipv4.conf.all.rp_filter = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.conf.default.rp_filter = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.icmp_echo_ignore_broadcasts = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv4.conf.all.accept_redirects = 0\n' >> /etc/sysctl.conf
    printf 'net.ipv4.conf.all.send_redirects = 0\n' >> /etc/sysctl.conf
    printf 'net.ipv4.conf.all.accept_source_route = 0\n' >> /etc/sysctl.conf

    printf 'vm.swappiness = 10\n' >> /etc/sysctl.conf
    printf 'vm.dirty_ratio = 15\n' >> /etc/sysctl.conf
    printf 'vm.dirty_background_ratio = 5\n' >> /etc/sysctl.conf
    printf 'vm.overcommit_memory = 0\n' >> /etc/sysctl.conf

    printf 'net.ipv6.conf.all.disable_ipv6 = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv6.conf.default.disable_ipv6 = 1\n' >> /etc/sysctl.conf
    printf 'net.ipv6.conf.lo.disable_ipv6 = 1\n' >> /etc/sysctl.conf

    printf '# MP-OPTIMIZER END ────────────────────────────────────────────\n' >> /etc/sysctl.conf

    sysctl -p >> "$LOG_FILE" 2>&1
    ok "Dynamic Kernel profile applied."

    # ── FILE DESCRIPTORS ─────────────────────────────────────
    info "Raising file descriptor limits to 1M..."
    sed -i '/# MP-OPTIMIZER FD/,/hard nproc/d' /etc/security/limits.conf
    {
        printf '# MP-OPTIMIZER FD\n'
        printf '* soft nofile 1048576\n'
        printf '* hard nofile 1048576\n'
        printf 'root soft nofile 1048576\n'
        printf 'root hard nofile 1048576\n'
        printf '* soft nproc 65535\n'
        printf '* hard nproc 65535\n'
    } >> /etc/security/limits.conf
    for f in /etc/systemd/system.conf /etc/systemd/user.conf; do
        sed -i '/DefaultLimitNOFILE/d' "$f"
        echo "DefaultLimitNOFILE=1048576" >> "$f"
    done
    for pf in /etc/pam.d/common-session /etc/pam.d/common-session-noninteractive; do
        grep -q "pam_limits" "$pf" 2>/dev/null || echo "session required pam_limits.so" >> "$pf"
    done
    ok "File descriptors → 1,048,576"

    # ── CPU GOVERNOR ─────────────────────────────────────────
    info "Setting CPU governor to performance..."
    for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
        [ -f "$cpu" ] && echo performance > "$cpu" 2>/dev/null
    done
    ok "CPU governor → performance"

    # ── NIC TUNING (Hardware Offloading Active) ──────────────
    info "Tuning network interface & enabling hardware offloads..."
    IFACE=$(ip route | grep default | awk '{print $5}' | head -1)
    if [ -n "$IFACE" ]; then
        ip link set "$IFACE" txqueuelen 2500 2>/dev/null || true
        if command -v ethtool >/dev/null 2>&1; then
            ethtool -G "$IFACE" rx 4096 tx 4096 2>/dev/null || true
            ethtool -K "$IFACE" gso on tso on gro on 2>/dev/null || true
        fi
        ok "NIC $IFACE → txqueuelen 2500, Hardware Offloads Active"
    fi

    # ── IRQ BALANCE ──────────────────────────────────────────
    systemctl enable irqbalance >> "$LOG_FILE" 2>&1
    systemctl start  irqbalance >> "$LOG_FILE" 2>&1
    ok "IRQ balancing active across all cores."

    # ── I/O SCHEDULER ────────────────────────────────────────
    info "Optimizing I/O scheduler..."
    for disk in /sys/block/*/queue/scheduler; do
        DEVNAME=$(echo "$disk" | awk -F'/' '{print $4}')
        echo "$DEVNAME" | grep -qE '^(loop|ram|dm)' && continue
        if grep -q "none" "$disk" 2>/dev/null; then
            echo none > "$disk" 2>/dev/null
        elif grep -q "mq-deadline" "$disk" 2>/dev/null; then
            echo mq-deadline > "$disk" 2>/dev/null
        fi
    done
    ok "I/O scheduler → SSD optimized."

    # ── SWAP ─────────────────────────────────────────────────
    info "Checking swap..."
    SWAP=$(free -m | awk '/Swap/{print $2}')
    if [ ! -f /swapfile ] && [ "$SWAP" = "0" ]; then
        RAM=$(free -m | awk '/Mem/{print $2}')
        DISK_AVAIL=$(df -m / | awk 'NR==2 {print $4}')
        SWAPSIZE=$((RAM * 2))
        [ "$SWAPSIZE" -gt 4096 ] && SWAPSIZE=4096
        [ "$DISK_AVAIL" -lt $((SWAPSIZE + 5000)) ] && SWAPSIZE=1024
        if [ "$DISK_AVAIL" -gt 2048 ]; then
            fallocate -l "${SWAPSIZE}M" /swapfile 2>/dev/null || \
                dd if=/dev/zero of=/swapfile bs=1M count="$SWAPSIZE" >> "$LOG_FILE" 2>&1
            chmod 600 /swapfile
            mkswap /swapfile >> "$LOG_FILE" 2>&1
            swapon /swapfile 2>/dev/null
            grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
            ok "Swap created: ${SWAPSIZE}MB"
        else
            warn "Disk too low. Skipping swap."
        fi
    elif [ -f /swapfile ]; then
        ok "Swapfile already exists. Skipping."
    else
        ok "Swap present: ${SWAP}MB"
    fi

    # ── BLACKLIST UNUSED PROTOCOLS ───────────────────────────
    {
        printf 'blacklist dccp\n'
        printf 'blacklist sctp\n'
        printf 'blacklist rds\n'
        printf 'blacklist tipc\n'
        printf 'blacklist n-hdlc\n'
        printf 'blacklist ax25\n'
        printf 'blacklist netrom\n'
        printf 'blacklist x25\n'
    } > /etc/modprobe.d/mp-optimizer-blacklist.conf
    ok "Unused protocols blacklisted."

    # ── JOURNAL CAP ──────────────────────────────────────────
    mkdir -p /etc/systemd/journald.conf.d/
    {
        printf '[Journal]\n'
        printf 'SystemMaxUse=50M\n'
        printf 'RuntimeMaxUse=50M\n'
        printf 'MaxRetentionSec=3day\n'
    } > /etc/systemd/journald.conf.d/mp-optimizer.conf
    systemctl restart systemd-journald >> "$LOG_FILE" 2>&1 || true
    ok "Journal capped at 50MB."

    # ── DNS LEAK FIX ─────────────────────────────────────────
    info "Locking DNS (anti-leak)..."
    systemctl stop    systemd-resolved 2>/dev/null || true
    systemctl disable systemd-resolved 2>/dev/null || true
    chattr -i /etc/resolv.conf 2>/dev/null || true
    rm -f /etc/resolv.conf
    {
        printf 'nameserver 1.1.1.1\n'
        printf 'nameserver 8.8.8.8\n'
        printf 'nameserver 78.157.42.100\n'
        printf 'nameserver 178.22.122.100\n'
    } > /etc/resolv.conf
    chattr +i /etc/resolv.conf 2>/dev/null || true
    if [ -d /etc/NetworkManager ]; then
        mkdir -p /etc/NetworkManager/conf.d/
        {
            printf '[main]\n'
            printf 'dns=none\n'
            printf 'rc-manager=unmanaged\n'
        } > /etc/NetworkManager/conf.d/mp-optimizer-dns.conf
        systemctl reload NetworkManager 2>/dev/null || true
    fi
    ok "resolv.conf locked → CF + Google + Shecan"

    # ── IPTABLES DNS FIREWALL (Docker-safe) ──────────────────
    info "Applying DNS firewall (Docker-safe)..."
    iptables -D OUTPUT -o lo -j ACCEPT 2>/dev/null || true
    for dns_ip in 1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4 78.157.42.100 178.22.122.100; do
        iptables -D OUTPUT -p udp --dport 53 -d "$dns_ip" -j ACCEPT 2>/dev/null || true
        iptables -D OUTPUT -p tcp --dport 53 -d "$dns_ip" -j ACCEPT 2>/dev/null || true
    done
    iptables -D OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
    iptables -D OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true

    iptables -I OUTPUT 1 -o lo -j ACCEPT 2>/dev/null || true
    POS=2
    for dns_ip in 1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4 78.157.42.100 178.22.122.100; do
        iptables -I OUTPUT $POS -p udp --dport 53 -d "$dns_ip" -j ACCEPT 2>/dev/null || true
        POS=$((POS+1))
        iptables -I OUTPUT $POS -p tcp --dport 53 -d "$dns_ip" -j ACCEPT 2>/dev/null || true
        POS=$((POS+1))
    done
    iptables -A OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
    iptables -A OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true

    ip6tables -D OUTPUT -o lo -j ACCEPT 2>/dev/null || true
    ip6tables -D OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
    ip6tables -D OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true
    ip6tables -I OUTPUT 1 -o lo -j ACCEPT 2>/dev/null || true
    ip6tables -A OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
    ip6tables -A OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true

    mkdir -p /etc/iptables
    iptables-save  > /etc/iptables/rules.v4 2>/dev/null || true
    ip6tables-save > /etc/iptables/rules.v6 2>/dev/null || true
    netfilter-persistent save >> "$LOG_FILE" 2>&1 || true
    ok "DNS firewall active."

    # ── UFW ──────────────────────────────────────────────────
    info "Configuring UFW..."
    SSH_PORT=$(main_port)
    ufw allow "$SSH_PORT/tcp" >> "$LOG_FILE" 2>&1 || true
    ufw allow 80/tcp   >> "$LOG_FILE" 2>&1 || true
    ufw allow 443/tcp  >> "$LOG_FILE" 2>&1 || true
    ufw allow 2053/tcp >> "$LOG_FILE" 2>&1 || true
    ufw allow 2096/tcp >> "$LOG_FILE" 2>&1 || true
    ufw --force enable >> "$LOG_FILE" 2>&1 || true
    ok "UFW active."

    # ── FAIL2BAN ─────────────────────────────────────────────
    info "Configuring fail2ban..."
    {
        printf '[DEFAULT]\n'
        printf 'bantime  = 3600\n'
        printf 'findtime = 600\n'
        printf 'maxretry = 5\n'
    } > /etc/fail2ban/jail.d/mp-defaults.conf
    systemctl enable fail2ban >> "$LOG_FILE" 2>&1
    systemctl restart fail2ban >> "$LOG_FILE" 2>&1
    ok "fail2ban active."

    # ── BOOT PERSISTENCE ─────────────────────────────────────
    [ -f /etc/rc.local ] || printf '#!/bin/bash\nexit 0\n' > /etc/rc.local
    chmod +x /etc/rc.local
    sed -i '/# MP-OPTIMIZER BOOT/,/# MP-OPTIMIZER BOOT END/d' /etc/rc.local
    sed -i '/^exit 0/d' /etc/rc.local
    {
        printf '# MP-OPTIMIZER BOOT\n'
        printf 'sysctl -p /etc/sysctl.conf > /dev/null 2>&1 || true\n'
        printf 'for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do\n'
        printf '    [ -f "$cpu" ] && echo performance > "$cpu" 2>/dev/null\n'
        printf 'done\n'
        printf 'BOOT_IFACE=$(ip route | awk "/^default/{print $5; exit}" 2>/dev/null); [ -n "$BOOT_IFACE" ] && ip link set "$BOOT_IFACE" txqueuelen 2500 2>/dev/null || true\n'
        printf '[ -f /etc/iptables/rules.v4 ] && iptables-restore  < /etc/iptables/rules.v4 2>/dev/null || true\n'
        printf '[ -f /etc/iptables/rules.v6 ] && ip6tables-restore < /etc/iptables/rules.v6 2>/dev/null || true\n'
        printf '# MP-OPTIMIZER BOOT END\n'
        printf 'exit 0\n'
    } >> /etc/rc.local

    BBR=$(sysctl net.ipv4.tcp_congestion_control 2>/dev/null | awk '{print $3}')
    echo ""
    sep
    echo -e "  ${GREEN}✓ MAX SPEED & BROWSING OPTIMIZER COMPLETE${NC}"
    sep
    echo -e "  ${WHITE}BBR         ${NC} $BBR"
    echo -e "  ${WHITE}Offloading  ${NC} Hardware GSO/TSO/GRO Active"
    echo -e "  ${WHITE}Auto-Tuning ${NC} Dynamic Buffer Scaling (tcp_moderate_rcvbuf=1)"
    echo -e "  ${WHITE}UDP/QUIC    ${NC} Enhanced HTTP/3 Browsing Buffers"
    echo -e "  ${WHITE}Queue       ${NC} txqueuelen 2500 (Balanced Throughput & Latency)"
    echo -e "  ${WHITE}DNS         ${NC} Locked + Firewalled"
    echo ""
    echo -e "  ${YELLOW}→ Reboot recommended to reload network driver offloads.${NC}"
    sep
    log "Max Speed Optimizer completed"
    pause
}

# ══════════════════════════════════════════════════════════════
# 2. INSTALL 3X-UI
# ══════════════════════════════════════════════════════════════

do_install_3xui() {
    banner
    echo -e "  ${CYAN}Installing latest 3x-ui Core...${NC}\n"
    echo -e "  ${GRAY}Source: github.com/MHSanaei/3x-ui${NC}\n"
    read -rp "  Confirm install? (y/n): " yn
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return

    ufw allow 80/tcp   >> "$LOG_FILE" 2>&1 || true
    ufw allow 443/tcp  >> "$LOG_FILE" 2>&1 || true
    ufw allow 2053/tcp >> "$LOG_FILE" 2>&1 || true
    ufw allow 2096/tcp >> "$LOG_FILE" 2>&1 || true

    apt-get install -yq jq sqlite3 curl bc >> "$LOG_FILE" 2>&1
    bash <(curl -Ls https://raw.githubusercontent.com/MHSanaei/3x-ui/master/install.sh)

    sep
    ok "3x-ui installation complete."
    echo -e "  ${WHITE}Panel port  ${NC} 2053 (default)"
    echo -e "  ${WHITE}Sub port    ${NC} 2096 (default)"
    echo -e "  ${WHITE}Management  ${NC} type 'x-ui' to configure"
    sep
    pause
}

# ══════════════════════════════════════════════════════════════
# 3. INBOUND INJECTION
# ══════════════════════════════════════════════════════════════

build_xui_stream() {
    local net=$1 sec=$2 sni=$3 dest=$4 pbk=$5 priv=$6 sid=$7 port=$8 path=$9 sub_addr=${10}
    local TFO=true

    if [ "$sec" == "reality" ]; then
        jq -n -c \
            --arg sni "$sni" --arg dest "$dest" --arg pbk "$pbk" \
            --arg priv "$priv" --arg sid "$sid" --arg sub "$sub_addr" \
            --argjson port "$port" --argjson tfo "$TFO" \
        '{network:"tcp",security:"reality",realitySettings:{show:false,xver:0,dest:$dest,serverNames:[$sni],privateKey:$priv,minVersion:"1.2",maxVersion:"1.3",shortIds:[$sid],settings:{publicKey:$pbk,fingerprint:"chrome",spiderX:"/"}},tcpSettings:{acceptProxyProtocol:false,header:{type:"none"}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:10000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"same",dest:$sub,port:$port,remark:""}]}'

    elif [ "$sec" == "tls" ]; then
        if [ "$net" == "ws" ]; then
            jq -n -c \
                --arg sni "$sni" --arg path "$path" \
                --arg sub "$sub_addr" --argjson port "$port" --argjson tfo "$TFO" \
            '{network:"ws",security:"tls",tlsSettings:{serverName:$sni,minVersion:"1.2",maxVersion:"1.3",certificates:[{certificateFile:"/root/cert.crt",keyFile:"/root/private.key"}],alpn:["h2","http/1.1"],settings:{allowInsecure:false,fingerprint:"chrome"}},wsSettings:{acceptProxyProtocol:false,path:$path,host:$sni,headers:{"Host":$sni}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:10000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"tls",dest:$sub,port:$port,remark:""}]}'
        else
            jq -n -c \
                --arg sni "$sni" --arg sub "$sub_addr" \
                --argjson port "$port" --argjson tfo "$TFO" \
            '{network:"tcp",security:"tls",tlsSettings:{serverName:$sni,minVersion:"1.2",maxVersion:"1.3",certificates:[{certificateFile:"/root/cert.crt",keyFile:"/root/private.key"}],alpn:["h2","http/1.1"],settings:{allowInsecure:false,fingerprint:"chrome"}},tcpSettings:{acceptProxyProtocol:false,header:{type:"none"}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:10000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"tls",dest:$sub,port:$port,remark:""}]}'
        fi
    else
        if [ "$net" == "ws" ]; then
            if [ -z "$sni" ]; then
                jq -n -c \
                    --arg path "$path" --arg sub "$sub_addr" \
                    --argjson port "$port" --argjson tfo "$TFO" \
                '{network:"ws",security:"none",wsSettings:{acceptProxyProtocol:false,path:$path,host:"",headers:{}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:10000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"none",dest:$sub,port:$port,remark:""}]}'
            else
                jq -n -c \
                    --arg sni "$sni" --arg path "$path" --arg sub "$sub_addr" \
                    --argjson port "$port" --argjson tfo "$TFO" \
                '{network:"ws",security:"none",wsSettings:{acceptProxyProtocol:false,path:$path,host:$sni,headers:{"Host":$sni}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:10000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"none",dest:$sub,port:$port,remark:""}]}'
            fi
        else
            jq -n -c \
                --arg sub "$sub_addr" --argjson port "$port" --argjson tfo "$TFO" \
            '{network:"tcp",security:"none",tcpSettings:{acceptProxyProtocol:false,header:{type:"none"}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:10000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"none",dest:$sub,port:$port,remark:""}]}'
        fi
    fi
}

build_ss2022() {
    local pass=$1 port=$2 sub_addr=$3
    local TFO=true
    SET=$(jq -n -c --arg pass "$pass" --arg sub "$MASTER_SUBID" \
        '{method:"2022-blake3-aes-256-gcm",password:$pass,clients:[{password:$pass,email:"client",limitIp:0,totalGB:0,expiryTime:0,enable:true,tgId:0,subId:$sub}],network:"tcp,udp"}')
    STREAM=$(jq -n -c --arg sub "$sub_addr" --argjson port "$port" --argjson tfo "$TFO" \
        '{network:"tcp",security:"none",tcpSettings:{acceptProxyProtocol:false,header:{type:"none"}},sockopt:{acceptProxyProtocol:false,tcpFastOpen:$tfo,mark:0,tproxy:"off",tcpMaxSeg:0,tcpMptcp:false,tcpKeepAliveInterval:0,tcpKeepAliveIdle:0,tcpUserTimeout:10000,tcpCongestionControl:"bbr"},externalProxy:[{forceTls:"none",dest:$sub,port:$port,remark:""}]}')
}

inject_sql() {
    local port=$1 remark=$2 proto=$3 set=$4 stream=$5 sniff=$6
    local tag="inb-${port}"
    local s_set s_stream s_sniff
    s_set=$(echo "$set"       | sed "s/'/''/g")
    s_stream=$(echo "$stream" | sed "s/'/''/g")
    s_sniff=$(echo "$sniff"   | sed "s/'/''/g")
    sqlite3 /etc/x-ui/x-ui.db "DELETE FROM inbounds WHERE port=${port} OR tag='${tag}';"
    sqlite3 /etc/x-ui/x-ui.db "INSERT INTO inbounds (user_id,up,down,total,remark,enable,expiry_time,listen,port,protocol,settings,stream_settings,tag,sniffing) VALUES (1,0,0,0,'${remark}',1,0,'',${port},'${proto}','${s_set}','${s_stream}','${tag}','${s_sniff}');"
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
    read -rp "  Choose option: " I_MODE

    MASTER_UUID=$(cat /proc/sys/kernel/random/uuid)
    MASTER_SUBID=$(openssl rand -hex 8)
    SS_PASS=$(openssl rand -base64 32 | tr -d '\n')
    SNIFF=$(jq -n -c '{enabled:true,destOverride:["http","tls","quic"],metadataOnly:false,routeOnly:false}')

    echo ""
    echo -e "  ${CYAN}Configure Your Custom Ports (Press Enter to keep defaults)${NC}"
    read -rp "  VIP-Main Port [443]: "   p_main; p_main=${p_main:-443}
    read -rp "  VIP-Fast Port [2095]: "  p_fast; p_fast=${p_fast:-2095}
    if [ "$I_MODE" == "1" ]; then
        read -rp "  VIP-Gaming Port [2083]: " p_game; p_game=${p_game:-2083}
    else
        read -rp "  Alt-Gaming Port [2052]: " p_game; p_game=${p_game:-2052}
    fi
    read -rp "  VIP-Web Port [8443]: "   p_web;  p_web=${p_web:-8443}

    echo ""
    info "Injecting 4 Ultra-Optimized Nodes..."

    if [ "$I_MODE" == "1" ]; then
        read -rp "  Origin Domain (e.g. sub.domain.com): " DOMAIN

        # 1. VIP-Main (VLESS-WS-TLS)
        SET=$(jq -n -c --arg id "$MASTER_UUID" --arg sub "$MASTER_SUBID" '{clients:[{id:$id,email:"client",flow:"",limitIp:0,totalGB:0,expiryTime:0,enable:true,tgId:0,subId:$sub}],decryption:"none",fallbacks:[]}')
        STREAM=$(build_xui_stream "ws" "tls" "$DOMAIN" "" "" "" "" "$p_main" "/$(openssl rand -hex 4)" "$DOMAIN")
        inject_sql "$p_main" "VIP-Main" "vless" "$SET" "$STREAM" "$SNIFF"

        # 2. VIP-Fast (SS-2022)
        build_ss2022 "$SS_PASS" "$p_fast" "$DOMAIN"
        inject_sql "$p_fast" "VIP-Fast" "shadowsocks" "$SET" "$STREAM" "$SNIFF"

        # 3. VIP-Gaming (VLESS-TCP-TLS)
        SET=$(jq -n -c --arg id "$MASTER_UUID" --arg sub "$MASTER_SUBID" '{clients:[{id:$id,email:"client",flow:"",limitIp:0,totalGB:0,expiryTime:0,enable:true,tgId:0,subId:$sub}],decryption:"none",fallbacks:[]}')
        STREAM=$(build_xui_stream "tcp" "tls" "$DOMAIN" "" "" "" "" "$p_game" "" "$DOMAIN")
        inject_sql "$p_game" "VIP-Gaming" "vless" "$SET" "$STREAM" "$SNIFF"

        # 4. VIP-Web (VLESS-WS-TLS)
        STREAM=$(build_xui_stream "ws" "tls" "$DOMAIN" "" "" "" "" "$p_web" "/$(openssl rand -hex 4)" "$DOMAIN")
        inject_sql "$p_web" "VIP-Web" "vless" "$SET" "$STREAM" "$SNIFF"

    else
        VPS_IP=$(get_server_ip)

        SET_RAW=$(jq -n -c --arg id "$MASTER_UUID" --arg sub "$MASTER_SUBID" '{clients:[{id:$id,email:"client",flow:"",limitIp:0,totalGB:0,expiryTime:0,enable:true,tgId:0,subId:$sub}],decryption:"none",fallbacks:[]}')
        SET_VMESS=$(jq -n -c --arg id "$MASTER_UUID" --arg sub "$MASTER_SUBID" '{clients:[{id:$id,alterId:0,email:"client",limitIp:0,totalGB:0,expiryTime:0,enable:true,tgId:0,subId:$sub}],disableInsecureEncryption:false}')

        # 1. VIP-Main (VLESS-TCP-Raw)
        STREAM=$(build_xui_stream "tcp" "none" "$VPS_IP" "" "" "" "" "$p_main" "" "$VPS_IP")
        inject_sql "$p_main" "VIP-Main" "vless" "$SET_RAW" "$STREAM" "$SNIFF"

        # 2. VIP-Fast (SS-2022)
        build_ss2022 "$SS_PASS" "$p_fast" "$VPS_IP"
        inject_sql "$p_fast" "VIP-Fast" "shadowsocks" "$SET" "$STREAM" "$SNIFF"

        # 3. Alt-Gaming (VMess-WS-Raw)
        STREAM=$(build_xui_stream "ws" "none" "" "" "" "" "" "$p_game" "/gaming" "$VPS_IP")
        inject_sql "$p_game" "Alt-Gaming" "vmess" "$SET_VMESS" "$STREAM" "$SNIFF"

        # 4. VIP-Web (VLESS-TCP-Raw)
        STREAM=$(build_xui_stream "tcp" "none" "$VPS_IP" "" "" "" "" "$p_web" "" "$VPS_IP")
        inject_sql "$p_web" "VIP-Web" "vless" "$SET_RAW" "$STREAM" "$SNIFF"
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
# 4. SSH VPN CORE
# ══════════════════════════════════════════════════════════════

do_ssh_vpn() {
    banner
    echo -e "  ${CYAN}Installing SSH VPN...${NC}\n"
    
    export DEBIAN_FRONTEND=noninteractive
    apt-get install -yq -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" openssh-server openssl ufw fail2ban >> "$LOG_FILE" 2>&1
    
    groupadd sshvpn 2>/dev/null || true

    # Safeguard: ensure root can still SSH before modifying config
    sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
    grep -q '^PermitRootLogin' /etc/ssh/sshd_config || sed -i '1i PermitRootLogin yes' /etc/ssh/sshd_config
    cp -f /etc/ssh/sshd_config /etc/ssh/sshd_config.bak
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

    {
        printf '[sshd]\n'
        printf 'enabled  = true\n'
        printf 'port     = ssh\n'
        printf 'logpath  = /var/log/auth.log\n'
        printf 'maxretry = 4\n'
        printf 'bantime  = 86400\n'
        printf 'findtime = 600\n'
    } > /etc/fail2ban/jail.d/sshvpn.conf

    systemctl enable fail2ban >> "$LOG_FILE" 2>&1
    systemctl restart fail2ban >> "$LOG_FILE" 2>&1

    read -rp "  SSH Port [default 22]: " SSHPORT
    [ -z "$SSHPORT" ] && SSHPORT=22
    if ! grep -q "^Port $SSHPORT$" /etc/ssh/sshd_config; then
        sed -i "1i Port $SSHPORT" /etc/ssh/sshd_config
    fi
    ufw allow "$SSHPORT/tcp" >> "$LOG_FILE" 2>&1 || true

    ssh_restart
    touch /etc/sshvpn_installed
    touch /etc/sshvpn_users
    ok "SSH VPN Ready."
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
    while IFS= read -r u; do
        [ -z "$u" ] && continue
        EX=$(chage -l "$u" 2>/dev/null | grep "Account expires" | cut -d: -f2 | xargs)
        ST=$(passwd -S "$u" 2>/dev/null | awk '{print $2}')
        [ "$ST" = "L" ] && ST="${RED}locked${NC}" || ST="${GREEN}active${NC}"
        echo -e "  ${WHITE}${u}${NC}  ${GRAY}[Expires: ${EX}]${NC}  ${ST}"
    done < /etc/sshvpn_users
}

do_add_user() {
    check_sshvpn || return
    banner
    echo -e "  ${WHITE}Add SSH Client${NC}\n"
    read -rp "  Username [b to abort]: " uname
    [ -z "$uname" ] || [ "$uname" = "b" ] && return
    if grep -qx "$uname" /etc/sshvpn_users 2>/dev/null; then
        fail "User already exists."; pause; return
    fi
    read -rp "  Port [default: $(main_port)]: " uport
    [ -z "$uport" ] && uport=$(main_port)
    if ! grep -q "^Port ${uport}$" /etc/ssh/sshd_config; then
        sed -i "1i Port ${uport}" /etc/ssh/sshd_config
        ufw allow "$uport/tcp" >> "$LOG_FILE" 2>&1 || true
    fi
    read -rsp "  Password [blank = auto-generate]: " upass; echo ""
    if [ -z "$upass" ]; then
        upass=$(openssl rand -base64 15 | tr -dc 'A-Za-z0-9' | head -c 12)
        echo -e "  Auto-generated: ${CYAN}${upass}${NC}"
    fi
    read -rp "  Expiry date [YYYY-MM-DD / blank = never]: " uexpiry

    useradd -m -s /bin/false -G sshvpn "$uname" 2>/dev/null || usermod -aG sshvpn "$uname" 2>/dev/null
    echo "$uname:$upass" | chpasswd
    [ -n "$uexpiry" ] && chage -E "$uexpiry" "$uname"
    echo "$uname" >> /etc/sshvpn_users

    ssh_restart
    HOST=$(get_host)
    URL="ssh://${uname}:${upass}@${HOST}:${uport}#${uname}-SSH"
    echo ""
    ok "Client created."
    sep
    echo -e "  ${CYAN}${URL}${NC}"
    sep
    pause
}

do_remove_user() {
    check_sshvpn || return
    banner
    echo -e "  ${WHITE}Remove SSH Client${NC}\n"
    show_users_list; echo ""
    read -rp "  Username to remove [b to abort]: " uname
    [ -z "$uname" ] || [ "$uname" = "b" ] && return
    pkill -u "$uname" 2>/dev/null || true
    userdel -r "$uname" 2>/dev/null || true
    sed -i "/^${uname}$/d" /etc/sshvpn_users 2>/dev/null || true
    ssh_reload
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
    read -rp "  Username [b to abort]: " uname
    [ -z "$uname" ] || [ "$uname" = "b" ] && return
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
    read -rp "  Username [b to abort]: " uname
    [ -z "$uname" ] || [ "$uname" = "b" ] && return
    echo -e "  ${GRAY}1.${NC} Lock   ${GRAY}2.${NC} Unlock"
    read -rp "  Choose option: " ch
    case $ch in
        1) pkill -u "$uname" 2>/dev/null || true; passwd -l "$uname"; ok "Locked." ;;
        2) passwd -u "$uname"; ok "Unlocked." ;;
        *) fail "Invalid choice." ;;
    esac
    pause
}

do_change_port() {
    check_sshvpn || return
    banner
    echo -e "  ${WHITE}Change SSH Port${NC}\n"
    cur=$(main_port)
    echo -e "  Current port: ${CYAN}${cur}${NC}"
    read -rp "  New port [b to abort]: " np
    [ -z "$np" ] || [ "$np" = "b" ] && return
    if ! [[ "$np" =~ ^[0-9]+$ ]] || [ "$np" -lt 1 ] || [ "$np" -gt 65535 ]; then
        fail "Invalid port number."; pause; return
    fi
    ufw allow "$np/tcp" >> "$LOG_FILE" 2>&1 || true
    sed -i "0,/^Port ${cur}/{s/^Port ${cur}/Port ${np}/}" /etc/ssh/sshd_config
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
    read -rp "  Domain [blank = use VPS IP]: " d
    if [ -n "$d" ]; then
        echo "$d" > /etc/sshvpn_domain; ok "Domain set to ${d}."
    else
        rm -f /etc/sshvpn_domain; ok "Using VPS IP: $(get_server_ip)"
    fi
    pause
}

# ══════════════════════════════════════════════════════════════
# SYSTEM MANAGEMENT & SCHEDULER
# ══════════════════════════════════════════════════════════════

do_auto_reboot() {
    banner
    echo -e "  ${WHITE}Auto-Reboot Scheduler${NC}\n"
    
    CURRENT_TIME=$(date '+%Y-%m-%d %H:%M:%S %Z')
    echo -e "  ${GRAY}Current VPS Time:${NC} ${CYAN}${CURRENT_TIME}${NC}\n"
    
    echo -e "  ${GRAY}1.${NC} Set/Update daily auto-reboot time"
    echo -e "  ${GRAY}2.${NC} Disable daily auto-reboot"
    echo -e "  ${GRAY}0.${NC} Cancel"
    echo ""
    read -rp "  Choose option: " opt
    
    if [ "$opt" == "1" ]; then
        read -rp "  Enter Reboot Hour (0-23): " r_hour
        read -rp "  Enter Reboot Minute (0-59): " r_min
        
        if ! [[ "$r_hour" =~ ^[0-9]+$ ]] || ! [[ "$r_min" =~ ^[0-9]+$ ]] || [ "$r_hour" -lt 0 ] || [ "$r_hour" -gt 23 ] || [ "$r_min" -lt 0 ] || [ "$r_min" -gt 59 ]; then
            fail "Invalid time format. Must be numeric."
            pause; return
        fi
        
        # Ensure cron is installed and active
        export DEBIAN_FRONTEND=noninteractive
        apt-get install -yq cron >> "$LOG_FILE" 2>&1
        systemctl enable cron >> "$LOG_FILE" 2>&1 || true
        systemctl start cron >> "$LOG_FILE" 2>&1 || true
        
        # Safely remove existing reboot entries and append the new one
        crontab -l 2>/dev/null | grep -v '/sbin/reboot' | grep -v '/sbin/shutdown -r' > /tmp/mp_cron || true
        echo "${r_min} ${r_hour} * * * /sbin/reboot" >> /tmp/mp_cron
        crontab /tmp/mp_cron
        rm -f /tmp/mp_cron
        
        # Format padding for display (e.g. 04:05)
        printf -v p_hour "%02d" "$r_hour"
        printf -v p_min  "%02d" "$r_min"
        
        echo ""
        ok "Auto-reboot scheduled for ${p_hour}:${p_min} server time every day."
        
    elif [ "$opt" == "2" ]; then
        crontab -l 2>/dev/null | grep -v '/sbin/reboot' | grep -v '/sbin/shutdown -r' > /tmp/mp_cron || true
        crontab /tmp/mp_cron
        rm -f /tmp/mp_cron
        echo ""
        ok "Daily auto-reboot disabled."
    fi
    pause
}

do_server_info() {
    banner
    echo -e "  ${WHITE}Node Telemetry${NC}\n"
    BBR=$(sysctl net.ipv4.tcp_congestion_control 2>/dev/null | awk '{print $3}')
    ECN=$(sysctl net.ipv4.tcp_ecn 2>/dev/null | awk '{print $3}')
    QDISC=$(sysctl net.core.default_qdisc 2>/dev/null | awk '{print $3}')
    echo -e "  ${GRAY}VPS IP     ${NC} $(get_server_ip)"
    echo -e "  ${GRAY}Server Time${NC} $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo -e "  ${GRAY}RAM        ${NC} $(free -h | awk '/^Mem:/{print $3" / "$2}')"
    echo -e "  ${GRAY}SWAP       ${NC} $(free -h | awk '/^Swap:/{print $3" / "$2}')"
    echo -e "  ${GRAY}BBR        ${NC} $BBR"
    echo -e "  ${GRAY}Qdisc      ${NC} $QDISC"
    echo -e "  ${GRAY}ECN        ${NC} $ECN  (0=off is correct)"
    echo -e "  ${GRAY}FD Limit   ${NC} $(ulimit -n)"
    echo -e "  ${GRAY}DNS        ${NC} $(grep nameserver /etc/resolv.conf 2>/dev/null | awk '{printf $2" "}')"
    echo -e "  ${GRAY}Fail2ban   ${NC} $(systemctl is-active fail2ban 2>/dev/null)"
    echo -e "  ${GRAY}3x-ui      ${NC} $(systemctl is-active x-ui 2>/dev/null)"
    echo -e "  ${GRAY}SSH VPN    ${NC} $([ -f /etc/sshvpn_installed ] && echo installed || echo 'not installed')"
    
    # Check if a reboot cron job exists
    if crontab -l 2>/dev/null | grep -q '/sbin/reboot'; then
        R_JOB=$(crontab -l 2>/dev/null | grep '/sbin/reboot')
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

# ══════════════════════════════════════════════════════════════
# UNINSTALLERS
# ══════════════════════════════════════════════════════════════

do_uninstall_sshvpn() {
    banner
    echo -e "  ${RED}WARNING: Removes all SSH VPN clients and config.${NC}\n"
    read -rp "  Confirm? (y/n): " yn
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return
    if [ -f /etc/sshvpn_users ]; then
        while IFS= read -r u; do
            [ -z "$u" ] && continue
            pkill -u "$u" 2>/dev/null || true
            userdel -r "$u" 2>/dev/null || true
            ok "Removed user: $u"
        done < /etc/sshvpn_users
    fi
    sed -i '/# SSHVPN-GLOBAL/,/# SSHVPN-GLOBAL-END/d' /etc/ssh/sshd_config
    sed -i '/^Port /d' /etc/ssh/sshd_config
    sed -i '1i Port 22' /etc/ssh/sshd_config
    groupdel sshvpn 2>/dev/null || true
    rm -f /etc/fail2ban/jail.d/sshvpn.conf /etc/sshvpn_installed /etc/sshvpn_users /etc/sshvpn_domain
    systemctl restart fail2ban 2>/dev/null || true
    ssh_restart
    ok "SSH VPN fully removed."
    pause
}

do_uninstall_3xui() {
    banner
    echo -e "  ${RED}WARNING: Removes 3x-ui and all its data.${NC}\n"
    read -rp "  Confirm? (y/n): " yn
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return
    systemctl stop x-ui 2>/dev/null || true
    systemctl disable x-ui 2>/dev/null || true
    if [ -f /usr/local/x-ui/x-ui ]; then /usr/local/x-ui/x-ui uninstall 2>/dev/null || true; fi
    rm -rf /usr/local/x-ui /etc/x-ui
    rm -f /etc/systemd/system/x-ui.service /usr/bin/x-ui
    systemctl daemon-reload
    ok "3x-ui removed."
    pause
}

do_remove_script() {
    banner
    echo -e "  ${RED}WARNING: This will permanently delete the 'mp-core' tool from your VPS.${NC}\n"
    read -rp "  Confirm self-destruct? (y/n): " yn
    [ "$yn" != "y" ] && [ "$yn" != "Y" ] && return
    rm -f /usr/local/bin/mp-core
    echo -e "  ${GREEN}✓ mp-core script successfully removed.${NC}"
    exit 0
}

# ══════════════════════════════════════════════════════════════
# FACTORY RESET
# ══════════════════════════════════════════════════════════════

do_factory_reset() {
    banner
    echo -e "  ${RED}WARNING: Wipes ALL users, settings, and components.${NC}"
    read -rp "  Type 'RESET' to confirm: " confirm
    [ "$confirm" != "RESET" ] && return

    command -v ufw >/dev/null 2>&1 && ufw --force reset >> "$LOG_FILE" 2>&1 || true
    rm -f /etc/NetworkManager/conf.d/mp-optimizer-dns.conf
    systemctl reload NetworkManager 2>/dev/null || true

    if [ -f /etc/sshvpn_users ]; then
        while IFS= read -r u; do
            [ -z "$u" ] && continue
            pkill -u "$u" 2>/dev/null || true
            userdel -r "$u" 2>/dev/null || true
            ok "Removed user: ${u}"
        done < /etc/sshvpn_users
        rm -f /etc/sshvpn_users
    fi
    sed -i '/# SSHVPN-GLOBAL/,/# SSHVPN-GLOBAL-END/d' /etc/ssh/sshd_config
    sed -i '/^Port /d' /etc/ssh/sshd_config
    sed -i '1i Port 22' /etc/ssh/sshd_config
    groupdel sshvpn 2>/dev/null || true
    rm -f /etc/fail2ban/jail.d/sshvpn.conf /etc/sshvpn_installed /etc/sshvpn_domain
    sed -i '/# MP-OPTIMIZER START/,/# MP-OPTIMIZER END/d' /etc/sysctl.conf
    sed -i '/# MP-OPTIMIZER FD/,/hard nproc/d' /etc/security/limits.conf
    for f in /etc/systemd/system.conf /etc/systemd/user.conf; do
        sed -i '/DefaultLimitNOFILE/d' "$f" 2>/dev/null || true
    done
    sed -i '/# MP-OPTIMIZER BOOT/,/# MP-OPTIMIZER BOOT END/d' /etc/rc.local 2>/dev/null || true
    rm -f /etc/modprobe.d/mp-optimizer-blacklist.conf
    rm -f /etc/systemd/journald.conf.d/mp-optimizer.conf
    sysctl -p >> "$LOG_FILE" 2>&1
    swapoff /swapfile 2>/dev/null || true
    rm -f /swapfile
    sed -i '/\/swapfile/d' /etc/fstab
    iptables -D OUTPUT -o lo -j ACCEPT 2>/dev/null || true
    for dns_ip in 1.1.1.1 1.0.0.1 8.8.8.8 8.8.4.4 78.157.42.100 178.22.122.100; do
        iptables -D OUTPUT -p udp --dport 53 -d "$dns_ip" -j ACCEPT 2>/dev/null || true
        iptables -D OUTPUT -p tcp --dport 53 -d "$dns_ip" -j ACCEPT 2>/dev/null || true
    done
    iptables -D OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
    iptables -D OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true
    ip6tables -D OUTPUT -o lo -j ACCEPT 2>/dev/null || true
    ip6tables -D OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
    ip6tables -D OUTPUT -p tcp --dport 53 -j DROP 2>/dev/null || true
    iptables-save  > /etc/iptables/rules.v4 2>/dev/null || true
    ip6tables-save > /etc/iptables/rules.v6 2>/dev/null || true
    chattr -i /etc/resolv.conf 2>/dev/null || true
    echo "nameserver 8.8.8.8" > /etc/resolv.conf
    systemctl enable  systemd-resolved 2>/dev/null || true
    systemctl restart systemd-resolved 2>/dev/null || true
    
    # Remove Auto-Reboot Cron
    crontab -l 2>/dev/null | grep -v '/sbin/reboot' | grep -v '/sbin/shutdown -r' > /tmp/mp_cron || true
    crontab /tmp/mp_cron
    rm -f /tmp/mp_cron

    if [ -f /usr/local/x-ui/x-ui ]; then
        systemctl stop x-ui 2>/dev/null || true
        /usr/local/x-ui/x-ui uninstall 2>/dev/null || true
        rm -rf /usr/local/x-ui /etc/x-ui
    fi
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
        read -rp "  Choose option: " ch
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
        read -rp "  Choose option: " ch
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

menu_uninstall() {
    while true; do
        banner
        echo -e "  ${GRAY}UNINSTALLERS${NC}"
        echo -e "  ${RED}1${NC}   Uninstall 3x-ui"
        echo -e "  ${RED}2${NC}   Uninstall SSH VPN"
        echo -e "  ${RED}3${NC}   Remove mp-core Script"
        echo ""
        echo -e "  ${GRAY}DANGER ZONE${NC}"
        echo -e "  ${RED}99${NC}  Factory Reset"
        echo ""
        echo -e "  ${GRAY}0   Back to the main page${NC}"
        echo ""
        read -rp "  Choose option: " ch
        case $ch in
            1)  do_uninstall_3xui ;;
            2)  do_uninstall_sshvpn ;;
            3)  do_remove_script ;;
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
        echo -e "  ${CYAN}2${NC}   Ultra Optimizer (BBR · fq · DNS · Security)"
        echo -e "  ${CYAN}3${NC}   3x-ui Management"
        echo -e "  ${CYAN}4${NC}   SSH VPN Management"
        echo -e "  ${CYAN}5${NC}   Node Telemetry"
        echo -e "  ${CYAN}6${NC}   Auto-Reboot Scheduler"
        echo -e "  ${CYAN}7${NC}   Uninstallers"
        echo ""
        echo -e "  ${GRAY}0   Exit${NC}"
        echo ""
        read -rp "  Choose option: " ch
        case $ch in
            1)  do_ping_check ;;
            2)  do_optimizer ;;
            3)  menu_3xui ;;
            4)  menu_sshvpn ;;
            5)  do_server_info ;;
            6)  do_auto_reboot ;;
            7)  menu_uninstall ;;
            0)  clear; exit 0 ;;
            *)  fail "Invalid command."; sleep 1 ;;
        esac
    done
}

run_menu
INNEREOF

chmod +x /usr/local/bin/mp-core
mp-core
