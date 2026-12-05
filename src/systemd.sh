ensure_service_user() {
    local svc_user="$1"
    if id -u "$svc_user" &>/dev/null; then
        return 0
    fi
    if [[ $is_alpine ]]; then
        addgroup -S "$svc_user" &>/dev/null || true
        adduser -S -D -H -s /sbin/nologin -G "$svc_user" "$svc_user" &>/dev/null || true
    else
        local nologin_shell="/usr/sbin/nologin"
        [[ ! -x "$nologin_shell" ]] && nologin_shell="/sbin/nologin"
        [[ ! -x "$nologin_shell" ]] && nologin_shell="/bin/false"
        useradd --system --no-create-home --shell "$nologin_shell" "$svc_user" &>/dev/null || true
    fi
}

apply_service_permissions() {
    local svc="$1"
    case $svc in
    xray | v2ray)
        ensure_service_user "$is_core"
        mkdir -p "$is_core_dir" "$is_core_dir/bin" "$is_conf_dir" "$is_log_dir"
        chown root:"$is_core" "$is_core_dir" "$is_conf_dir"
        chmod 750 "$is_core_dir" "$is_conf_dir"
        chown root:"$is_core" "$is_core_dir/bin"
        chmod 755 "$is_core_dir/bin"
        [[ -f "$is_core_bin" ]] && chmod 755 "$is_core_bin"
        [[ -f "$is_core_dir/bin/tls.crt" ]] && {
            chown root:"$is_core" "$is_core_dir/bin/tls.crt"
            chmod 644 "$is_core_dir/bin/tls.crt"
        }
        [[ -f "$is_core_dir/bin/tls.key" ]] && {
            chown root:"$is_core" "$is_core_dir/bin/tls.key"
            chmod 640 "$is_core_dir/bin/tls.key"
        }
        for dat_f in "$is_core_dir/bin/geoip.dat" "$is_core_dir/bin/geosite.dat"; do
            [[ -f "$dat_f" ]] && {
                chown root:"$is_core" "$dat_f"
                chmod 644 "$dat_f"
            }
        done
        [[ -f "$is_config_json" ]] && {
            chown root:"$is_core" "$is_config_json"
            chmod 640 "$is_config_json"
        }
        if compgen -G "$is_conf_dir/*.json" >/dev/null 2>&1; then
            chown root:"$is_core" "$is_conf_dir"/*.json
            chmod 640 "$is_conf_dir"/*.json
        fi
        chown -R "$is_core":"$is_core" "$is_log_dir"
        chmod 750 "$is_log_dir"
        ;;
    caddy)
        ensure_service_user caddy
        mkdir -p "$is_caddy_dir" /var/lib/caddy /var/log/caddy
        chown -R root:caddy "$is_caddy_dir"
        chmod 750 "$is_caddy_dir"
        chown -R caddy:caddy /var/lib/caddy /var/log/caddy
        chmod 750 /var/lib/caddy /var/log/caddy
        ;;
    esac
}

check_service_security() {
    local svc="${1:-$is_core}"
    echo -e "\n---------- 安全加固状态检查 (${svc}) ----------"
    if [[ $is_alpine ]]; then
        echo -e "服务状态: $(rc-service "$svc" status 2>&1 | tr '\n' ' ')"
    else
        local active_state run_user unit_file="/lib/systemd/system/${svc}.service"
        active_state=$(systemctl is-active "$svc" 2>/dev/null || echo "unknown")
        run_user=$(systemctl show -p User --value "$svc" 2>/dev/null || echo "unknown")
        echo -e "systemd 状态 : ${active_state} (运行用户: ${run_user})"
        if [[ -f "$unit_file" ]]; then
            echo -e "systemd 沙箱 : $(grep -E '^(User|Group|NoNewPrivileges|PrivateTmp|ProtectSystem|ProtectHome|CapabilityBoundingSet|AmbientCapabilities)=' "$unit_file" | tr '\n' ' ')"
        fi
    fi

    echo -e "目录权限检查 :"
    for p in "$is_core_dir" "$is_conf_dir" "$is_log_dir"; do
        [[ -e "$p" ]] && stat -c '  %a %U:%G %n' "$p" 2>/dev/null || true
    done

    echo -e "监听端口检查 :"
    local port_output="" has_port_tool=0 i
    if type -P ss &>/dev/null; then
        has_port_tool=1
        for i in 1 2 3; do
            port_output=$(ss -tulnp 2>/dev/null | grep -E "($svc|caddy)" || true)
            [[ -n "$port_output" ]] && break
            sleep 1
        done
        if [[ -n "$port_output" ]]; then
            echo "$port_output" | sed 's/^/  /'
        else
            echo "  (暂未检测到监听端口，请确认服务已启动)"
        fi
    elif type -P netstat &>/dev/null; then
        has_port_tool=1
        for i in 1 2 3; do
            port_output=$(netstat -tulnp 2>/dev/null | grep -E "($svc|caddy)" || true)
            [[ -n "$port_output" ]] && break
            sleep 1
        done
        if [[ -n "$port_output" ]]; then
            echo "$port_output" | sed 's/^/  /'
        else
            echo "  (暂未检测到监听端口，请确认服务已启动)"
        fi
    else
        echo "  (系统未安装 ss / netstat)"
    fi

    if [[ ($has_port_tool -eq 1 && -z "$port_output") || (! $is_alpine && "${active_state:-}" != "active") ]]; then
        echo -e "异常诊断日志 :"
        if [[ $is_alpine ]]; then
            if [[ -s "$is_log_dir/error.log" ]]; then
                tail -n 15 "$is_log_dir/error.log" 2>/dev/null | sed 's/^/  /'
            elif [[ -s "$is_log_dir/openrc.err" ]]; then
                tail -n 15 "$is_log_dir/openrc.err" 2>/dev/null | sed 's/^/  /'
            else
                echo "  (未找到错误日志)"
            fi
        else
            if type -P journalctl &>/dev/null; then
                journalctl -u "$svc" --no-pager -n 15 2>/dev/null | sed 's/^/  /'
            elif [[ -s "$is_log_dir/error.log" ]]; then
                tail -n 15 "$is_log_dir/error.log" 2>/dev/null | sed 's/^/  /'
            fi
        fi
    fi

    echo -e "防火墙状态   :"
    if type -P ufw &>/dev/null; then
        ufw status 2>/dev/null | head -n 10 | sed 's/^/  /'
    elif type -P firewall-cmd &>/dev/null && firewall-cmd --state &>/dev/null; then
        echo "  firewalld: running (ports: $(firewall-cmd --list-ports 2>/dev/null))"
    elif type -P nft &>/dev/null; then
        echo "  nftables: $(nft list tables 2>/dev/null | tr '\n' ' ')"
    elif type -P iptables &>/dev/null; then
        echo "  iptables INPUT rules: $(iptables -S INPUT 2>/dev/null | wc -l) 条"
    else
        echo "  未检测到 ufw / firewalld / nft / iptables，请确认云厂商安全组已按需放行端口。"
    fi
    echo -e "--------------------------------------------\n"
}

install_service() {
    apply_service_permissions "$1"

    # alpine: 使用 OpenRC
    if [[ $is_alpine ]]; then
        case $1 in
        xray | v2ray)
            cat >/etc/init.d/$is_core <<EOF
#!/sbin/openrc-run
name="$is_core_name"
description="$is_core_name Service"
command="$is_core_bin"
command_args="run -config $is_config_json -confdir $is_conf_dir"
command_user="$is_core:$is_core"
capabilities="^cap_net_bind_service,^cap_net_admin"
command_background=true
pidfile="/run/\${RC_SVCNAME}.pid"
output_log="$is_log_dir/openrc.log"
error_log="$is_log_dir/openrc.err"
rc_ulimit="-n 1048576"

depend() {
    need net
    use dns
    after network
}
EOF
            chmod 755 /etc/init.d/$is_core
            ;;
        caddy)
            cat >/etc/init.d/caddy <<EOF
#!/sbin/openrc-run
name="Caddy"
description="Caddy"
command="$is_caddy_bin"
command_args="run --environ --config $is_caddyfile --adapter caddyfile"
command_user="caddy:caddy"
capabilities="^cap_net_bind_service"
command_background=true
pidfile="/run/\${RC_SVCNAME}.pid"
rc_ulimit="-n 1048576"

depend() {
    need net
    use dns
    after network
}
EOF
            chmod 755 /etc/init.d/caddy
            ;;
        esac
        rc-update add "$1" default &>/dev/null
        return
    fi

    case $1 in
    xray | v2ray)
        is_doc_site=https://xtls.github.io/
        [[ $1 == 'v2ray' ]] && is_doc_site=https://www.v2fly.org/
        cat >/lib/systemd/system/$is_core.service <<EOF
[Unit]
Description=$is_core_name Service
Documentation=$is_doc_site
After=network.target nss-lookup.target

[Service]
User=$is_core
Group=$is_core
NoNewPrivileges=true
ExecStart=$is_core_bin run -config $is_config_json -confdir $is_conf_dir
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1048576
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$is_log_dir
ReadOnlyPaths=$is_core_dir
LockPersonality=true
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF
        chmod 644 /lib/systemd/system/$is_core.service
        ;;
    caddy)
        cat >/lib/systemd/system/caddy.service <<EOF
#https://github.com/caddyserver/dist/blob/master/init/caddy.service
[Unit]
Description=Caddy
Documentation=https://caddyserver.com/docs/
After=network.target network-online.target
Requires=network-online.target

[Service]
Type=notify
User=caddy
Group=caddy
Environment=XDG_DATA_HOME=/var/lib/caddy
Environment=XDG_CONFIG_HOME=/var/lib/caddy
NoNewPrivileges=true
ExecStart=$is_caddy_bin run --environ --config $is_caddyfile --adapter caddyfile
ExecReload=$is_caddy_bin reload --config $is_caddyfile --adapter caddyfile
TimeoutStopSec=5s
LimitNPROC=10000
LimitNOFILE=1048576
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/caddy /var/log/caddy $is_caddy_dir
LockPersonality=true
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF
        chmod 644 /lib/systemd/system/caddy.service
        ;;
    esac

    # enable, reload
    systemctl daemon-reload
    systemctl enable "$1"
}
