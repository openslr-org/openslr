#!/bin/bash
# Update the OpenSLR checkout on clumsy and (re)install its Apache vhosts,
# download limits (mod_qos, HTTP/2), php-fpm pool overrides, sysctl settings and
# automatic security updates of the web stack.
# Run as root on clumsy, e.g. from a workstation:
#
#     scp scripts/deploy-clumsy.sh clumsy:/tmp/ && ssh -t clumsy 'sudo bash /tmp/deploy-clumsy.sh'
#
# (Piping the script into "sudo bash -s" does not work: without a terminal
# sudo cannot ask for the password.)
#
# REF selects what to deploy (default origin/master); it must fast-forward the
# current master. On any failure the Apache config and checkout are rolled back.
# Safe to re-run.

set -uo pipefail

REF=${REF:-origin/master}
SITE_ROOT=${SITE_ROOT:-/var/www/openslr}
APACHE=/etc/apache2
TS=$(date +%Y%m%d-%H%M%S)
BACKUP_DIR=/root/openslr-deploy-$TS

declare -A SITES=(
    [001-openslr.trmal.net.conf]=trmal-mirror.conf
    [002-openslr.org.conf]=clumsy-openslr.org.conf
)

PHP_VER=8.4
# Other system config files, linked to these files in config/.
declare -A LINKS=(
    [$APACHE/conf-available/openslr-limits.conf]=clumsy-limits.conf
    [/etc/php/$PHP_VER/fpm/pool.d/zz-openslr.conf]=clumsy-php-fpm.conf
    [/etc/sysctl.d/90-openslr.conf]=clumsy-sysctl.conf
    [/etc/systemd/system/openslr-monitor.service]=openslr-monitor.service
    [/etc/systemd/system/openslr-monitor.timer]=openslr-monitor.timer
    [/etc/sysusers.d/openslr-monitor.conf]=openslr-monitor.sysusers
    [/etc/apt/apt.conf.d/52openslr-web-updates]=clumsy-web-updates.apt.conf
    [/etc/systemd/system/apt-daily-upgrade.timer.d/openslr-timer.conf]=clumsy-web-updates.timer.conf
    [/etc/systemd/system/apt-daily-upgrade.service.d/openslr-service.conf]=clumsy-web-updates.service.conf
)
SYSCTL_KEYS=(vm.swappiness vm.vfs_cache_pressure vm.min_free_kbytes vm.watermark_scale_factor)

log() { echo "== $*"; }

rollback() {
    log "ROLLING BACK"
    for site in "${!SITES[@]}"; do
        rm -f "$APACHE/sites-available/$site"
        cp -a "$BACKUP_DIR/sites-available/$site" "$APACHE/sites-available/$site"
    done
    cp -a "$BACKUP_DIR/security.conf" "$APACHE/conf-available/security.conf"
    [ "$HEADERS_WAS_ENABLED" = yes ] || a2dismod -q headers >/dev/null
    [ "$LIMITS_WAS_ENABLED" = yes ] || a2disconf -q openslr-limits >/dev/null 2>&1
    [ "$QOS_WAS_ENABLED" = yes ] || a2dismod -q qos >/dev/null 2>&1
    [ "$HTTP2_WAS_ENABLED" = yes ] || a2dismod -q http2 >/dev/null 2>&1
    [ "$MONITOR_WAS_ENABLED" = yes ] || systemctl disable -q --now openslr-monitor.timer >/dev/null 2>&1
    for target in "${!LINKS[@]}"; do
        rm -f "$target"
        saved="$BACKUP_DIR/links/$(basename "$target")"
        [ -e "$saved" ] || [ -L "$saved" ] && cp -a "$saved" "$target"
    done
    systemctl daemon-reload
    systemctl restart apt-daily-upgrade.timer
    while IFS= read -r setting; do sysctl -q -w "$setting"; done < "$BACKUP_DIR/sysctl"
    systemctl reload "php$PHP_VER-fpm"
    git -C "$SITE_ROOT" reset -q --hard "$OLD_HEAD"
    [ -e "$BACKUP_DIR/trmal-mirror.conf.untracked" ] \
        && cp -a "$BACKUP_DIR/trmal-mirror.conf.untracked" "$SITE_ROOT/config/trmal-mirror.conf"
    if apache2ctl configtest >/dev/null 2>&1; then
        systemctl reload apache2 && log "rolled back and reloaded"
    else
        log "rolled back, but configtest still fails; Apache was NOT reloaded"
    fi
    log "backup kept in $BACKUP_DIR"
    exit 1
}

fail() { echo "ERROR: $*" >&2; rollback; }

[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }

log "backup -> $BACKUP_DIR"
mkdir -p "$BACKUP_DIR/sites-available"
tar -czf "$BACKUP_DIR/etc-apache2.tgz" -C /etc apache2
for site in "${!SITES[@]}"; do
    cp -a "$APACHE/sites-available/$site" "$BACKUP_DIR/sites-available/$site"
done
cp -a "$APACHE/conf-available/security.conf" "$BACKUP_DIR/security.conf"
HEADERS_WAS_ENABLED=no
[ -e "$APACHE/mods-enabled/headers.load" ] && HEADERS_WAS_ENABLED=yes
QOS_WAS_ENABLED=no
[ -e "$APACHE/mods-enabled/qos.load" ] && QOS_WAS_ENABLED=yes
HTTP2_WAS_ENABLED=no
[ -e "$APACHE/mods-enabled/http2.load" ] && HTTP2_WAS_ENABLED=yes
LIMITS_WAS_ENABLED=no
[ -e "$APACHE/conf-enabled/openslr-limits.conf" ] && LIMITS_WAS_ENABLED=yes
MONITOR_WAS_ENABLED=no
systemctl is-enabled -q openslr-monitor.timer 2>/dev/null && MONITOR_WAS_ENABLED=yes
mkdir -p "$BACKUP_DIR/links"
for target in "${!LINKS[@]}"; do
    [ -e "$target" ] || [ -L "$target" ] && cp -a "$target" "$BACKUP_DIR/links/"
done
for key in "${SYSCTL_KEYS[@]}"; do echo "$key=$(sysctl -n "$key")"; done > "$BACKUP_DIR/sysctl"

cd "$SITE_ROOT" || exit 1
OLD_HEAD=$(git rev-parse HEAD)

# Installed before anything changes: its postinst reloads Apache with the
# current, working configuration.
if ! dpkg -s libapache2-mod-qos >/dev/null 2>&1; then
    log "install libapache2-mod-qos"
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q libapache2-mod-qos >/dev/null \
        || fail "installing libapache2-mod-qos failed"
fi
# Installed switched off; config/clumsy-web-updates.apt.conf turns it on.
if ! dpkg -s unattended-upgrades >/dev/null 2>&1; then
    log "install unattended-upgrades"
    echo "unattended-upgrades unattended-upgrades/enable_auto_updates boolean false" | debconf-set-selections
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q unattended-upgrades >/dev/null \
        || fail "installing unattended-upgrades failed"
fi

log "update checkout to $REF"
# trmal-mirror.conf used to exist only as an untracked file on this server;
# move it aside so the tracked version can be checked out.
if [ -e config/trmal-mirror.conf ] && ! git ls-files --error-unmatch config/trmal-mirror.conf >/dev/null 2>&1; then
    mv config/trmal-mirror.conf "$BACKUP_DIR/trmal-mirror.conf.untracked"
fi
git fetch -q origin || fail "git fetch failed"
git rev-parse -q --verify "$REF^{commit}" >/dev/null || fail "unknown ref $REF"
git merge -q --ff-only "$REF" || fail "$REF does not fast-forward $(git rev-parse --abbrev-ref HEAD)"
log "checkout: $(git log -1 --format='%h %s')"

log "install vhosts"
for site in "${!SITES[@]}"; do
    src="$SITE_ROOT/config/${SITES[$site]}"
    [ -f "$src" ] || fail "missing $src"
    ln -sfn "$src" "$APACHE/sites-available/$site"
    a2ensite -q "$site" >/dev/null
done

log "enable mod_headers, hide version details"
a2enmod -q headers >/dev/null || fail "a2enmod headers failed"
sed -i -E 's/^ServerTokens .*/ServerTokens Prod/; s/^ServerSignature .*/ServerSignature Off/' \
    "$APACHE/conf-available/security.conf"

log "install download limits, php-fpm pool and sysctl settings"
for target in "${!LINKS[@]}"; do
    src="$SITE_ROOT/config/${LINKS[$target]}"
    [ -f "$src" ] || fail "missing $src"
    mkdir -p "$(dirname "$target")"   # e.g. /etc/sysusers.d does not exist by default
    ln -sfn "$src" "$target"
done
a2enmod -q qos >/dev/null || fail "a2enmod qos failed"
a2enmod -q http2 >/dev/null || fail "a2enmod http2 failed"
a2enconf -q openslr-limits >/dev/null || fail "a2enconf openslr-limits failed"
"php-fpm$PHP_VER" -t >/dev/null 2>&1 || fail "php-fpm config test failed"
sysctl -q -p /etc/sysctl.d/90-openslr.conf || fail "sysctl failed"

log "configtest"
apache2ctl configtest || fail "configtest failed"
systemctl reload apache2 || fail "reload failed"
systemctl reload "php$PHP_VER-fpm" || fail "php-fpm reload failed"
log "enable monitoring (/var/log/openslr-monitor/status.csv)"
systemd-sysusers /etc/sysusers.d/openslr-monitor.conf || fail "creating user openslr-monitor failed"
systemctl daemon-reload
systemctl enable -q --now openslr-monitor.timer || fail "enabling openslr-monitor.timer failed"
systemctl restart apt-daily-upgrade.timer || fail "restarting apt-daily-upgrade.timer failed"
sleep 2

log "smoke test"
ok=yes
check() {  # <url> <expected status>
    local host port code
    host=$(echo "$1" | sed -E 's#^[a-z]+://([^/]+).*#\1#')
    port=80; [[ $1 == https://* ]] && port=443
    code=$(curl -sk -o /dev/null -m 20 -w '%{http_code}' --resolve "$host:$port:127.0.0.1" "$1")
    printf '  %-4s %-55s %s (want %s)\n' "$([ "$code" = "$2" ] && echo ok || echo FAIL)" "$1" "$code" "$2"
    [ "$code" = "$2" ] || ok=no
}
check https://openslr.org/ 200
check https://openslr.org/resources.php 200
check https://openslr.org/1/ 200
check https://openslr.org/resources/1/ 200
check https://openslr.org/config/openslr 403
check https://openslr.org/include/resource.php 403
check https://openslr.org/notes/digitalocean.md 403
check http://openslr.org/ 200
check http://us.openslr.org/ 301
check https://openslr.trmal.net/ 200
check https://openslr.trmal.net/resources/1/ 200
check https://openslr.trmal.net/config/trmal-mirror.conf 403
curl -skI -m 20 --resolve openslr.org:443:127.0.0.1 https://openslr.org/ \
    | grep -qi '^Strict-Transport-Security' || { echo "  FAIL HSTS header missing"; ok=no; }
apache2ctl -M 2>/dev/null | grep -q qos_module || { echo "  FAIL mod_qos not loaded"; ok=no; }
h2=$(curl -sk -o /dev/null -m 20 --http2 -w '%{http_version}' --resolve openslr.org:443:127.0.0.1 https://openslr.org/)
[ "$h2" = 2 ] || { echo "  FAIL HTTP/2 not negotiated (got HTTP/$h2)"; ok=no; }
if systemctl start openslr-monitor.service \
        && runuser -u nobody -- test -s /var/log/openslr-monitor/status.csv; then
    echo "  ok   monitor: $(tail -n 1 /var/log/openslr-monitor/status.csv)"
else
    echo "  FAIL monitor did not write a world-readable /var/log/openslr-monitor/status.csv"; ok=no
fi
# Must never fall back to updating the whole system.
updates=$(apt-config dump | grep -E '^Unattended-Upgrade::(Origins-Pattern|Allowed-Origins|Package-Whitelist-Strict)')
if grep -q 'Package-Whitelist-Strict "true"' <<< "$updates" \
        && [ "$(grep -c '::Origins-Pattern:: \|::Allowed-Origins:: ' <<< "$updates")" = 1 ]; then
    echo "  ok   automatic updates limited to the web stack"
else
    echo "  FAIL automatic updates not limited to the web stack:"; echo "$updates"; ok=no
fi
[ "$ok" = yes ] || fail "smoke test failed"

log "done (backup in $BACKUP_DIR)"
