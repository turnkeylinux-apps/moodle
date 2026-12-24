#!/bin/bash
set -euo pipefail
# v19.sh by Daniele Lolli (UncleDan) feat. Claude AI - Release 19.1.1 - 2026-12-24 09-16-35

result=${TKL_TEST_RESULT:?}
password=${TKL_TEST_APP_PASS:?}
work=/run/tkl-v19-tests/moodle
base=https://www.example.com
curl_args=(-kfsS --resolve www.example.com:443:127.0.0.1)
mkdir -p "$work"

# installation paths and expected release, as recorded at build time
. /etc/turnkey-moodle-release
test -n "$MOODLE_PATH" && test -n "$MOODLE_DATA_PATH"

# Moodle >= 5.1 serves public/, older releases MOODLE_PATH itself
pubroot=$MOODLE_PATH
[ -d "$pubroot/public" ] && pubroot=$pubroot/public

# locales needed by the Moodle language packs (generated in conf.d/main)
locales=$(locale -a)
for l in en_AU en_GB en_US fr_BE fr_FR it_IT; do
    grep -qx "$l.utf8" <<<"$locales"
done

systemctl --quiet is-active apache2.service
systemctl --quiet is-active mariadb.service
grep -q '\[40moodle\] successfully completed' /var/log/inithooks.log
curl "${curl_args[@]}" -c "$work/cookies" "$base/login/index.php" \
    >"$work/login.html"
grep -Eqi 'moodle|log in' "$work/login.html"
token=$(sed -n 's/.*name="logintoken" value="\([^"]*\)".*/\1/p' \
    "$work/login.html" | head -1)
test -n "$token"

curl "${curl_args[@]}" -b "$work/cookies" -c "$work/cookies" \
    -D "$work/login.headers" -o "$work/login-response.html" \
    --data-urlencode "logintoken=$token" \
    --data-urlencode username=admin \
    --data-urlencode "password=$password" \
    "$base/login/index.php"
grep -Eq '^HTTP/[^ ]+ 303([[:space:]]|$)' "$work/login.headers"
! grep -Eqi '^location: .*/login/' "$work/login.headers"
curl "${curl_args[@]}" -L -b "$work/cookies" "$base/my/" >"$work/dashboard.html"
grep -Eq 'login/logout\.php\?sesskey=[[:alnum:]]+' "$work/dashboard.html"

# Moodle router (public/ layout only): same URLs and status codes as Moodle's
# own check, core\check\environment\router
if [ "$pubroot" != "$MOODLE_PATH" ]; then
    while read -r code path; do
        got=$(curl -ks --resolve www.example.com:443:127.0.0.1 -o /dev/null \
            -w '%{http_code}' "$base$path")
        [ "$got" = "$code" ] || { echo "router: $path: $got, not $code" >&2; exit 1; }
    done <<'EOT'
200 /core/check/controller/test
200 /api/rest/v2/openapi.json
404 /not/a/valid/request
302 /lib/exampleshimroute.php
302 /lib/exampleshimroute2.php
EOT
fi

runuser -u www-data -- test ! -w "$pubroot/index.php"
runuser -u www-data -- test ! -w "$MOODLE_PATH/config.php"
runuser -u www-data -- test ! -w "$MOODLE_PATH/theme"
# .git is root only (tkl-set-moodle-perms 26.12)
git_head="$MOODLE_PATH/.git/HEAD"
test -f "$git_head"
runuser -u www-data -- test ! -r "$git_head"
runuser -u www-data -- touch "$MOODLE_DATA_PATH/.tkl-v19-write-test"
runuser -u www-data -- rm "$MOODLE_DATA_PATH/.tkl-v19-write-test"
/usr/local/bin/tkl-set-moodle-perms --dry-run >"$work/perms-dry-run.txt"
grep -Fq 'DRY-RUN complete: nothing was changed' "$work/perms-dry-run.txt"
test "$(runuser -u www-data -- php "$MOODLE_PATH/admin/cli/cfg.php" \
    --name=noreplyaddress --no-eol)" = noreply@example.com
# --keep-alive exists only from Moodle 4.2 on
cron=("$MOODLE_PATH/admin/cli/cron.php")
if grep -q "'keep-alive'" "${cron[0]}"; then cron+=(--keep-alive=0); fi
runuser -u www-data -- php "${cron[@]}"

release=$(sed -n "s/^\$release *= *'\([^']*\)'.*/\1/p" \
    "$pubroot/version.php")
test -n "$release"
# expected branch/commit (loaded above)
test -n "$MOODLE_BRANCH" && test -n "$MOODLE_COMMIT"
branch=$MOODLE_BRANCH
commit=$(git -C "$MOODLE_PATH" rev-parse HEAD)
test "$commit" = "$MOODLE_COMMIT"
if [ -n "$MOODLE_TAG" ]; then
    # installed from tag: HEAD and version.php are exactly that release
    source="tag $MOODLE_TAG"
    updater="git fetch and git checkout of the next v$MOODLE_VERSION.x tag"
    test "$(git -C "$MOODLE_PATH" rev-parse "refs/tags/$MOODLE_TAG^{commit}")" = \
        "$commit"
    [ "v${release%% *}" = "$MOODLE_TAG" ] || [ "v${release%% *}.0" = "$MOODLE_TAG" ]
else
    # installed from branch: checked out and tracking the upstream branch
    source="branch $branch"
    updater="git pull on $branch"
    test "$(git -C "$MOODLE_PATH" symbolic-ref --short HEAD)" = "$branch"
    test "$(git -C "$MOODLE_PATH" rev-parse --abbrev-ref '@{upstream}')" = \
        "origin/$branch"
fi
# no local changes to the code (vendor/ and config.php are ignored)
test -z "$(git -C "$MOODLE_PATH" status --porcelain)"
# Composer dependencies are installed when Moodle has the public/ layout
[ "$pubroot" = "$MOODLE_PATH" ] || test -f "$MOODLE_PATH/vendor/autoload.php"
# version.php must belong to the same branch (MOODLE_503_STABLE => '503')
vbranch=$(sed -n "s/^\$branch *= *'\([0-9]*\)'.*/\1/p" "$pubroot/version.php")
test "MOODLE_${vbranch}_STABLE" = "$branch"
systemctl restart mariadb.service apache2.service
curl "${curl_args[@]}" -L -b "$work/cookies" "$base/my/" \
    >"$work/dashboard-after-restart.html"
grep -Eq 'login/logout\.php\?sesskey=[[:alnum:]]+' \
    "$work/dashboard-after-restart.html"
! grep -F -- "$password" /var/log/inithooks.log

cat >"$result" <<EOF
package_source=official Moodle $source (git clone) commit $commit
installed_version=$release
runtime_checks=Apache and MariaDB services, firstboot completion, HTTPS admin login, dashboard session across restart, cron, ownership helper and boundaries, password log hygiene
updater_command=supervised $updater, composer install if vendor/ exists, admin/cli/upgrade.php, tkl-set-moodle-perms --harden -mp $MOODLE_PATH -md $MOODLE_DATA_PATH
updater_result=installed commit unchanged during QA
updater_channel=official Moodle $source
integrity_evidence=installed Git HEAD $commit matches $source
EOF
