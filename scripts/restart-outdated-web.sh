#!/bin/bash
# Restart Apache and php-fpm on clumsy if they still run with a library that has
# been replaced on disk. A package update restarts its own service, but updating
# only e.g. libnghttp2-14 or libxml2 does not. Run as root after the daily
# updates, see config/clumsy-web-updates.service.conf.

set -uo pipefail

rc=0
for service in php8.4-fpm apache2; do
    pid=$(systemctl show -p MainPID --value "$service")
    [ "${pid:-0}" != 0 ] || continue
    grep -qE '\.so[.0-9]* \(deleted\)$' "/proc/$pid/maps" || continue
    if [ "$service" = apache2 ] && ! apache2ctl configtest; then
        echo "apache2 uses outdated libraries, but configtest fails; not restarted" >&2
        rc=1; continue
    fi
    echo "restarting $service: it uses outdated libraries"
    systemctl restart "$service" || rc=1
done
exit $rc
