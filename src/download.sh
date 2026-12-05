verify_sha256() {
    local file="$1"
    local expected="$2"
    local label="${3:-$file}"
    local actual=""

    expected=$(printf '%s' "$expected" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')
    if [[ ! "$expected" =~ ^[0-9a-f]{64}$ ]]; then
        err "校验 ${label} 失败: 无效的 SHA256 摘要."
    fi

    if type -P sha256sum &>/dev/null; then
        actual=$(sha256sum "$file" | awk '{print $1}')
    elif type -P shasum &>/dev/null; then
        actual=$(shasum -a 256 "$file" | awk '{print $1}')
    elif type -P openssl &>/dev/null; then
        actual=$(openssl dgst -sha256 "$file" | awk '{print $NF}')
    else
        err "校验 ${label} 失败: 系统缺少 sha256sum / shasum / openssl."
    fi

    actual=$(printf '%s' "$actual" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')
    if [[ "$actual" != "$expected" ]]; then
        err "校验 ${label} SHA256 不匹配!\n  预期: ${expected}\n  实际: ${actual}"
    fi
}

get_latest_version() {
    case $1 in
    core)
        name=$is_core_name
        url="https://api.github.com/repos/${is_core_repo}/releases/latest?v=$RANDOM"
        ;;
    sh)
        name="$is_core_name 脚本"
        url="https://api.github.com/repos/$is_sh_repo/releases/latest?v=$RANDOM"
        ;;
    caddy)
        name="Caddy"
        url="https://api.github.com/repos/$is_caddy_repo/releases/latest?v=$RANDOM"
        ;;
    esac
    latest_ver=$(_wget -qO- "$url" | grep tag_name | grep -E -o 'v([0-9.]+)' | head -n1)
    [[ ! $latest_ver ]] && {
        err "获取 ${name} 最新版本失败."
    }
    unset name url
}

download() {
    latest_ver=$2
    [[ ! $latest_ver && $1 != 'dat' ]] && get_latest_version "$1"
    # atomic private tmpdir (0700)
    tmpdir=$(mktemp -d /tmp/xray-dl.XXXXXX) || err "创建安全临时目录失败."
    chmod 700 "$tmpdir"
    trap '[[ -n "${tmpdir:-}" && -d "$tmpdir" ]] && rm -rf "$tmpdir"' RETURN

    case $1 in
    core)
        name=$is_core_name
        tmpfile="$tmpdir/$is_core.zip"
        link="https://github.com/${is_core_repo}/releases/download/${latest_ver}/${is_core}-linux-${is_core_arch}.zip"
        download_file
        # Verify official Xray .dgst SHA256
        local dgst_file="$tmpdir/$is_core.zip.dgst"
        if ! _wget -t 5 -q "${link}.dgst" -O "$dgst_file"; then
            err "下载 ${name} 校验文件 (.dgst) 失败，已中止更新."
        fi
        local expected_sha
        expected_sha=$(awk -F'= *' '/^SHA2-256=|^SHA256=/{print $2; exit}' "$dgst_file")
        verify_sha256 "$tmpfile" "$expected_sha" "$name"
        unzip -tq "$tmpfile" &>/dev/null || err "${name} 压缩包完整性校验失败."
        unzip -qo "$tmpfile" -d "$is_core_dir/bin"
        chmod 755 "$is_core_bin"
        ;;
    sh)
        name="$is_core_name 脚本"
        tmpfile="$tmpdir/sh.zip"
        link="https://github.com/${is_sh_repo}/releases/download/${latest_ver}/code.zip"
        download_file
        unzip -tq "$tmpfile" &>/dev/null || err "${name} 压缩包完整性校验失败."
        unzip -qo "$tmpfile" -d "$is_sh_dir"
        chmod 755 "$is_sh_bin"
        ;;
    dat)
        local dat_name expected_sha sha_file
        for dat_name in geoip.dat geosite.dat; do
            name="$dat_name"
            tmpfile="$tmpdir/$dat_name"
            sha_file="$tmpdir/$dat_name.sha256sum"
            link="https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/${dat_name}"
            download_file
            if ! _wget -t 5 -q "${link}.sha256sum" -O "$sha_file"; then
                err "下载 ${dat_name} 校验文件失败，已中止更新."
            fi
            expected_sha=$(awk '{print $1; exit}' "$sha_file")
            verify_sha256 "$tmpfile" "$expected_sha" "$dat_name"
        done
        cp -f "$tmpdir"/*.dat "$is_core_dir/bin/"
        chmod 644 "$is_core_dir/bin/geoip.dat" "$is_core_dir/bin/geosite.dat"
        ;;
    caddy)
        name="Caddy"
        local caddy_ver="${latest_ver#v}"
        local caddy_tar="caddy_${caddy_ver}_linux_${caddy_arch}.tar.gz"
        tmpfile="$tmpdir/caddy.tar.gz"
        link="https://github.com/${is_caddy_repo}/releases/download/${latest_ver}/${caddy_tar}"
        download_file
        local checksum_file="$tmpdir/caddy_checksums.txt"
        local checksum_link="https://github.com/${is_caddy_repo}/releases/download/${latest_ver}/caddy_${caddy_ver}_checksums.txt"
        if ! _wget -t 5 -q "$checksum_link" -O "$checksum_file"; then
            err "下载 Caddy 校验文件失败，已中止更新."
        fi
        local expected_sha
        expected_sha=$(awk -v f="$caddy_tar" '$2 == f {print $1; exit}' "$checksum_file")
        verify_sha256 "$tmpfile" "$expected_sha" "$caddy_tar"
        [[ ! $(type -P tar) ]] && {
            err "请安装 tar"
        }
        tar zxf "$tmpfile" -C "$tmpdir"
        cp -f "$tmpdir/caddy" "$is_caddy_bin"
        chmod 755 "$is_caddy_bin"
        ;;
    esac
    unset latest_ver
}

download_file() {
    rm -f "$tmpfile"
    if ! _wget -t 5 "$link" -O "$tmpfile"; then
        rm -rf "$tmpdir"
        err "\n下载 ${name} 失败.\n"
    fi
}
