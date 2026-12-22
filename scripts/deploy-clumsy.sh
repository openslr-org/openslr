#!/bin/bash
# Update the OpenSLR checkout on clumsy and (re)install its Apache vhosts.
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

log() { echo "== $*"; }

rollback() {
    log "ROLLING BACK"
    for site in "${!SITES[@]}"; do
        rm -f "$APACHE/sites-available/$site"
        cp -a "$BACKUP_DIR/sites-available/$site" "$APACHE/sites-available/$site"
    done
    cp -a "$BACKUP_DIR/security.conf" "$APACHE/conf-available/security.conf"
    [ "$HEADERS_WAS_ENABLED" = yes ] || a2dismod -q headers >/dev/null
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

cd "$SITE_ROOT" || exit 1
OLD_HEAD=$(git rev-parse HEAD)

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

log "configtest"
apache2ctl configtest || fail "configtest failed"
systemctl reload apache2 || fail "reload failed"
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
[ "$ok" = yes ] || fail "smoke test failed"

log "done (backup in $BACKUP_DIR)"
