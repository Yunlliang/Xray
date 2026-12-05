#!/bin/bash

author=233boy
# github=https://github.com/233boy/xray

# bash fonts colors
red='\e[31m'
yellow='\e[33m'
gray='\e[90m'
green='\e[92m'
blue='\e[94m'
magenta='\e[95m'
cyan='\e[96m'
none='\e[0m'
_red() { echo -e ${red}$@${none}; }
_blue() { echo -e ${blue}$@${none}; }
_cyan() { echo -e ${cyan}$@${none}; }
_green() { echo -e ${green}$@${none}; }
_yellow() { echo -e ${yellow}$@${none}; }
_magenta() { echo -e ${magenta}$@${none}; }
_red_bg() { echo -e "\e[41m$@${none}"; }

is_err=$(_red_bg 错误!)
is_warn=$(_red_bg 警告!)

err() {
    echo -e "\n$is_err $@\n" && exit 1
}

warn() {
    echo -e "\n$is_warn $@\n"
}

# root
[[ $EUID != 0 ]] && err "当前非 ${yellow}ROOT用户.${none}"

# yum or apt-get or apk, ubuntu/debian/centos/alpine
cmd=$(type -P apt-get || type -P yum || type -P apk)
[[ ! $cmd ]] && err "此脚本仅支持 ${yellow}(Ubuntu or Debian or CentOS or Alpine)${none}."

# alpine linux
is_alpine=
[[ $cmd =~ apk ]] && is_alpine=1

# systemd or openrc
if [[ $is_alpine ]]; then
    [[ ! $(type -P rc-service) ]] && {
        err "此系统缺少 ${yellow}(rc-service)${none}, 请尝试执行:${yellow} ${cmd} add openrc ${none}来修复此错误."
    }
else
    [[ ! $(type -P systemctl) ]] && {
        err "此系统缺少 ${yellow}(systemctl)${none}, 请尝试执行:${yellow} ${cmd} update -y;${cmd} install systemd -y ${none}来修复此错误."
    }
fi

# wget installed or none
is_wget=$(type -P wget)

# x64
case $(uname -m) in
amd64 | x86_64)
    is_jq_arch=amd64
    is_core_arch="64"
    ;;
*aarch64* | *armv8*)
    is_jq_arch=arm64
    is_core_arch="arm64-v8a"
    ;;
*)
    err "此脚本仅支持 64 位系统..."
    ;;
esac

is_core=xray
is_core_name=Xray
is_core_dir=/etc/$is_core
is_core_bin=$is_core_dir/bin/$is_core
is_core_repo=xtls/$is_core-core
is_conf_dir=$is_core_dir/conf
is_log_dir=/var/log/$is_core
is_sh_bin=/usr/local/bin/$is_core
is_sh_dir=$is_core_dir/sh
is_sh_repo=$author/$is_core
is_pkg="wget unzip ca-certificates"
is_config_json=$is_core_dir/config.json
tmp_var_lists=(
    tmpcore
    tmpsh
    tmpjq
    is_core_ok
    is_sh_ok
    is_jq_ok
    is_pkg_ok
)

# atomic private tmpdir (0700)
tmpdir=$(mktemp -d /tmp/xray-install.XXXXXX) || err "创建安全临时目录失败."
chmod 700 "$tmpdir"
trap '[[ -n "${tmpdir:-}" && -d "$tmpdir" ]] && rm -rf "$tmpdir"' EXIT INT TERM

# set up var
for i in "${tmp_var_lists[@]}"; do
    export "$i=$tmpdir/$i"
done

# load bash script.
load() {
    . "$is_sh_dir/src/$1"
}

# wget with HTTPS certificate verification enabled
_wget() {
    [[ -n "${proxy:-}" ]] && export https_proxy="$proxy"
    wget "$@"
}

# verify SHA256 digest (fail-closed)
verify_sha256() {
    local file="$1"
    local expected="$2"
    local label="${3:-$file}"
    local actual=""

    expected=$(printf '%s' "$expected" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')
    if [[ ! "$expected" =~ ^[0-9a-f]{64}$ ]]; then
        msg err "校验 ${label} 失败: 无效的 SHA256 摘要"
        return 1
    fi

    if type -P sha256sum &>/dev/null; then
        actual=$(sha256sum "$file" | awk '{print $1}')
    elif type -P shasum &>/dev/null; then
        actual=$(shasum -a 256 "$file" | awk '{print $1}')
    elif type -P openssl &>/dev/null; then
        actual=$(openssl dgst -sha256 "$file" | awk '{print $NF}')
    else
        msg err "校验 ${label} 失败: 系统缺少 sha256sum / shasum / openssl"
        return 1
    fi

    actual=$(printf '%s' "$actual" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')
    if [[ "$actual" != "$expected" ]]; then
        msg err "校验 ${label} SHA256 不匹配 (预期: ${expected}, 实际: ${actual})"
        return 1
    fi
    return 0
}

# print a mesage
msg() {
    case $1 in
    warn)
        local color=$yellow
        ;;
    err)
        local color=$red
        ;;
    ok)
        local color=$green
        ;;
    esac

    echo -e "${color}$(date +'%T')${none}) ${2}"
}

# show help msg
show_help() {
    echo -e "Usage: $0 [-f xxx | -l | -p xxx | -v xxx | -h]"
    echo -e "  -f, --core-file <path>          自定义 $is_core_name 文件路径, e.g., -f /root/${is_core}-linux-64.zip"
    echo -e "  -l, --local-install             本地获取安装脚本, 使用当前目录"
    echo -e "  -p, --proxy <addr>              使用代理下载, e.g., -p http://127.0.0.1:2333"
    echo -e "  -v, --core-version <ver>        自定义 $is_core_name 版本, e.g., -v v1.8.1"
    echo -e "  -h, --help                      显示此帮助界面\n"

    exit 0
}

# install dependent pkg
install_pkg() {
    cmd_not_found=
    for i in $*; do
        if [[ "$i" == "ca-certificates" ]]; then
            [[ ! -f /etc/ssl/certs/ca-certificates.crt && ! -f /etc/pki/tls/certs/ca-bundle.crt ]] && cmd_not_found="$cmd_not_found,$i"
        else
            [[ ! $(type -P "$i") ]] && cmd_not_found="$cmd_not_found,$i"
        fi
    done
    if [[ $cmd_not_found ]]; then
        pkg=$(echo "$cmd_not_found" | sed 's/,/ /g')
        msg warn "安装依赖包 >${pkg}"
        if [[ $is_alpine ]]; then
            $cmd add $pkg &>/dev/null
        else
            $cmd install -y $pkg &>/dev/null
        fi
        if [[ $? != 0 ]]; then
            [[ $cmd =~ yum ]] && yum install epel-release -y &>/dev/null
            if [[ $is_alpine ]]; then
                $cmd update &>/dev/null
                $cmd add $pkg &>/dev/null
            else
                $cmd update -y &>/dev/null
                $cmd install -y $pkg &>/dev/null
            fi
            [[ $? == 0 ]] && >"$is_pkg_ok"
        else
            >"$is_pkg_ok"
        fi
    else
        >"$is_pkg_ok"
    fi
}

# download file with integrity verification
download() {
    local link name tmpfile is_ok dgst_file expected_sha
    case $1 in
    core)
        link="https://github.com/${is_core_repo}/releases/latest/download/${is_core}-linux-${is_core_arch}.zip"
        [[ $is_core_ver ]] && link="https://github.com/${is_core_repo}/releases/download/${is_core_ver}/${is_core}-linux-${is_core_arch}.zip"
        name=$is_core_name
        tmpfile=$tmpcore
        is_ok=$is_core_ok
        ;;
    sh)
        link="https://github.com/${is_sh_repo}/releases/latest/download/code.zip"
        name="$is_core_name 脚本"
        tmpfile=$tmpsh
        is_ok=$is_sh_ok
        ;;
    jq)
        link="https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-${is_jq_arch}"
        name="jq"
        tmpfile=$tmpjq
        is_ok=$is_jq_ok
        ;;
    esac

    msg warn "下载 ${name} > ${link}"
    rm -f "$tmpfile"
    if ! _wget -t 3 -q "$link" -O "$tmpfile"; then
        rm -f "$tmpfile"
        return 1
    fi

    case $1 in
    core)
        dgst_file="${tmpfile}.dgst"
        if ! _wget -t 3 -q "${link}.dgst" -O "$dgst_file"; then
            msg err "下载 ${name} 校验文件 (.dgst) 失败"
            rm -f "$tmpfile" "$dgst_file"
            return 1
        fi
        expected_sha=$(awk -F'= *' '/^SHA2-256=|^SHA256=/{print $2; exit}' "$dgst_file")
        if ! verify_sha256 "$tmpfile" "$expected_sha" "$name"; then
            rm -f "$tmpfile" "$dgst_file"
            return 1
        fi
        msg ok "${name} SHA256 校验通过"
        ;;
    jq)
        dgst_file="${tmpfile}.sha256"
        if ! _wget -t 3 -q "https://github.com/jqlang/jq/releases/download/jq-1.7.1/sha256sum.txt" -O "$dgst_file"; then
            msg err "下载 jq 校验文件 (sha256sum.txt) 失败"
            rm -f "$tmpfile" "$dgst_file"
            return 1
        fi
        expected_sha=$(awk -v f="jq-linux-${is_jq_arch}" '$2 == f {print $1; exit}' "$dgst_file")
        if ! verify_sha256 "$tmpfile" "$expected_sha" "jq"; then
            rm -f "$tmpfile" "$dgst_file"
            return 1
        fi
        msg ok "jq SHA256 校验通过"
        ;;
    esac

    mv -f "$tmpfile" "$is_ok"
}

# get server ip (safe parsing without arbitrary export)
get_ip() {
    local parsed_ip
    parsed_ip=$(_wget -4 -qO- https://one.one.one.one/cdn-cgi/trace | awk -F= '/^ip=/{print $2; exit}')
    if [[ -z "$parsed_ip" ]]; then
        parsed_ip=$(_wget -6 -qO- https://one.one.one.one/cdn-cgi/trace | awk -F= '/^ip=/{print $2; exit}')
    fi
    if [[ "$parsed_ip" =~ ^[0-9a-fA-F:.]+$ ]]; then
        ip="$parsed_ip"
        export ip
    fi
}

# check background tasks status
check_status() {
    # dependent pkg install fail
    [[ ! -f $is_pkg_ok ]] && {
        msg err "安装依赖包失败"
        msg err "请尝试手动安装依赖包: $cmd update -y; $cmd install -y $is_pkg"
        is_fail=1
    }

    # download file status
    if [[ $is_wget ]]; then
        [[ ! -f $is_core_ok ]] && {
            msg err "下载或校验 ${is_core_name} 失败"
            is_fail=1
        }
        [[ ! -f $is_sh_ok ]] && {
            msg err "下载 ${is_core_name} 脚本失败"
            is_fail=1
        }
        [[ ! -f $is_jq_ok ]] && {
            msg err "下载或校验 jq 失败"
            is_fail=1
        }
    else
        [[ ! $is_fail ]] && {
            is_wget=1
            [[ ! $is_core_file ]] && download core &
            [[ ! $local_install ]] && download sh &
            [[ $jq_not_found ]] && download jq &
            get_ip
            wait
            check_status
        }
    fi

    # found fail status, remove tmp dir and exit.
    [[ $is_fail ]] && {
        exit_and_del_tmpdir
    }
}

# parameters check
pass_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
        -f | --core-file)
            [[ -z $2 ]] && {
                err "($1) 缺少必需参数, 正确使用示例: [$1 /root/$is_core-linux-64.zip]"
            } || [[ ! -f $2 ]] && {
                err "($2) 不是一个常规的文件."
            }
            is_core_file=$2
            shift 2
            ;;
        -l | --local-install)
            [[ ! -f ${PWD}/src/core.sh || ! -f ${PWD}/$is_core.sh ]] && {
                err "当前目录 (${PWD}) 非完整的脚本目录."
            }
            local_install=1
            shift 1
            ;;
        -p | --proxy)
            [[ -z $2 ]] && {
                err "($1) 缺少必需参数, 正确使用示例: [$1 http://127.0.0.1:2333 or -p socks5://127.0.0.1:2333]"
            }
            proxy=$2
            shift 2
            ;;
        -v | --core-version)
            [[ -z $2 ]] && {
                err "($1) 缺少必需参数, 正确使用示例: [$1 v1.8.1]"
            }
            is_core_ver=v${2#v}
            shift 2
            ;;
        -h | --help)
            show_help
            ;;
        *)
            echo -e "\n${is_err} ($@) 为未知参数...\n"
            show_help
            ;;
        esac
    done
    [[ $is_core_ver && $is_core_file ]] && {
        err "无法同时自定义 ${is_core_name} 版本和 ${is_core_name} 文件."
    }
}

# exit and remove tmpdir
exit_and_del_tmpdir() {
    [[ -n "${tmpdir:-}" && -d "$tmpdir" ]] && rm -rf "$tmpdir"
    [[ ! $1 ]] && {
        msg err "哦豁.."
        msg err "安装过程出现错误..."
        echo -e "反馈问题) https://github.com/${is_sh_repo}/issues"
        echo
        exit 1
    }
    exit 0
}

# main
main() {

    # check old version
    [[ -f $is_sh_bin && -d $is_core_dir/bin && -d $is_sh_dir && -d $is_conf_dir ]] && {
        err "检测到脚本已安装, 如需重装请使用${green} ${is_core} reinstall ${none}命令."
    }

    # check parameters
    [[ $# -gt 0 ]] && pass_args "$@"

    # show welcome msg
    clear
    echo
    echo "........... $is_core_name script by $author .........."
    echo

    # start installing...
    msg warn "开始安装..."
    [[ $is_core_ver ]] && msg warn "${is_core_name} 版本: ${yellow}$is_core_ver${none}"
    [[ $proxy ]] && msg warn "使用代理: ${yellow}$proxy${none}"

    # if is_core_file, copy file
    [[ $is_core_file ]] && {
        cp -f "$is_core_file" "$is_core_ok"
        msg warn "${yellow}${is_core_name} 文件使用 > $is_core_file${none}"
    }
    # local dir install sh script
    [[ $local_install ]] && {
        >"$is_sh_ok"
        msg warn "${yellow}本地获取安装脚本 > $PWD ${none}"
    }

    timedatectl set-ntp true &>/dev/null
    [[ $? != 0 ]] && {
        [[ $is_alpine ]] || msg warn "${yellow}\e[4m提醒!!! 无法设置自动同步时间, 可能会影响使用 VMess 协议.${none}"
    }
    # alpine 默认无 timedatectl, 尝试用 chronyd / ntpd 替代
    [[ $is_alpine ]] && {
        rc-service chronyd start &>/dev/null || rc-service ntpd start &>/dev/null || \
            msg warn "${yellow}\e[4m提醒!!! 无法设置自动同步时间, 可能会影响使用 VMess 协议.${none}"
    }

    # install dependent pkg
    install_pkg $is_pkg &

    # jq
    if [[ $(type -P jq) ]]; then
        >"$is_jq_ok"
    else
        jq_not_found=1
    fi
    # if wget installed. download core, sh, jq, get ip
    [[ $is_wget ]] && {
        [[ ! $is_core_file ]] && download core &
        [[ ! $local_install ]] && download sh &
        [[ $jq_not_found ]] && download jq &
        get_ip
    }

    # waiting for background tasks is done
    wait

    # check background tasks status
    check_status

    # verify core zip structure (for both downloaded and custom -f file)
    unzip -qo "$is_core_ok" -d "$tmpdir/testzip" &>/dev/null
    [[ $? != 0 ]] && {
        msg err "${is_core_name} 文件无法通过测试."
        exit_and_del_tmpdir
    }
    for i in ${is_core} geoip.dat geosite.dat; do
        [[ ! -f "$tmpdir/testzip/$i" ]] && is_file_err=1 && break
    done
    [[ $is_file_err ]] && {
        msg err "${is_core_name} 文件无法通过测试."
        exit_and_del_tmpdir
    }

    # verify sh zip integrity when not local_install
    if [[ ! $local_install ]]; then
        unzip -tq "$is_sh_ok" &>/dev/null || {
            msg err "${is_core_name} 脚本压缩包完整性校验失败."
            exit_and_del_tmpdir
        }
    fi

    # get server ip.
    [[ ! $ip ]] && {
        msg err "获取服务器 IP 失败."
        exit_and_del_tmpdir
    }

    # create sh dir...
    mkdir -p "$is_sh_dir"

    # copy sh file or unzip sh zip file.
    if [[ $local_install ]]; then
        cp -rf "$PWD"/* "$is_sh_dir"
    else
        unzip -qo "$is_sh_ok" -d "$is_sh_dir"
    fi

    # create core bin dir
    mkdir -p "$is_core_dir/bin"
    cp -rf "$tmpdir/testzip"/* "$is_core_dir/bin"

    # add alias idempotently
    grep -qxF "alias $is_core=$is_sh_bin" /root/.bashrc 2>/dev/null || echo "alias $is_core=$is_sh_bin" >>/root/.bashrc

    # core command
    ln -sf "$is_sh_dir/$is_core.sh" "$is_sh_bin"

    # jq
    [[ $jq_not_found ]] && mv -f "$is_jq_ok" /usr/bin/jq

    # chmod
    chmod 755 "$is_core_bin" "$is_sh_bin" /usr/bin/jq

    # create log dir
    mkdir -p "$is_log_dir"

    # show a tips msg
    msg ok "生成配置文件..."

    # create systemd service (least-privilege user + sandbox)
    load systemd.sh
    is_new_install=1
    install_service "$is_core" &>/dev/null

    # create conf dir
    mkdir -p "$is_conf_dir"

    load core.sh
    # create a config
    add hy2
    wait

    # re-apply least-privilege ownership/permissions on newly generated configs & restart cleanly
    apply_service_permissions "$is_core"
    if [[ $is_alpine ]]; then
        rc-service "$is_core" restart &>/dev/null || true
    else
        systemctl restart "$is_core" &>/dev/null || true
    fi
    sleep 1

    # post-install security check (systemd permissions, listening ports, firewall)
    check_service_security "$is_core"

    # remove tmp dir and exit.
    exit_and_del_tmpdir ok
}

# start.
main "$@"
