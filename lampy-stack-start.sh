#!/bin/bash
# lampy-stack-start.sh - start PostgreSQL, then supervisord in foreground.
# Postgres is client-side (not a supervisord program); supervisord keepalive
# holds the WSL distro open. Intended caller: the LampyStackBoot scheduled
# task (installing user, S4U logon) via run-hidden.vbs.
# Postgres logs go to a file (-l) so they never flood a console window.
# Stand-down: if PostgreSQL is already running, it is left alone.
if ! su postgres -c "/usr/local/pgsql/bin/pg_ctl -D /var/lib/postgresql/data status" >/dev/null 2>&1; then
    su postgres -c "/usr/local/pgsql/bin/pg_ctl -D /var/lib/postgresql/data -l /var/lib/postgresql/data/server.log start"
fi
exec /usr/local/bin/lampy-boot.sh keepalive
