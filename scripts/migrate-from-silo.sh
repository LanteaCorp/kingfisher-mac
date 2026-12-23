#!/bin/bash
# Moves a Silo server running in Docker on this Mac into the macOS server app.
# Self-contained: copy this one file to the Mac that runs Silo. See README.md.
set -eEuo pipefail
trap 'echo "error: stopped at line $LINENO" >&2' ERR
umask 077
BRAND_NAME="${BRAND_NAME:-Kingfisher}" BRAND_SLUG="${BRAND_SLUG:-kingfisher}"
BRAND_BUNDLE_ID="${BRAND_BUNDLE_ID:-com.lanteacorp.kingfisher.server}"
rows_app="rows-$BRAND_SLUG.txt"
[ "$BRAND_SLUG" != silo ] || rows_app=rows-silo-app.txt
export PATH="$PATH:/usr/local/bin:$HOME/.orbstack/bin"

usage() {
  cat <<EOF
usage: $(basename "$0") [plan|migrate|rollback] [options]

  plan       check everything, change nothing (default)
  migrate    stop Silo, copy its database, artwork and key into the app's data folder
  rollback   start the stopped Silo containers again

  --silo NAME              Silo server container (default: detected)
  --postgres NAME          its PostgreSQL container, if it has one of its own (default: detected)
  --map /container=/host   where a container folder is on this Mac (repeatable)
  --app PATH               default: /Applications/$BRAND_NAME Server.app
  --replace-existing       move an existing $BRAND_NAME data folder aside (never deleted)
  --yes                    do not ask for confirmation

KINGFISHER_DATA_ROOT and KINGFISHER_MIGRATION_DIR override the data folder and the
folder that keeps the database dump (default: ~/$BRAND_NAME-migration).
EOF
}

stage=plan silo="" pg="" app="/Applications/$BRAND_NAME Server.app" replace="" yes=""
root="${KINGFISHER_DATA_ROOT:-$HOME/Library/Application Support/$BRAND_NAME}"
work="${KINGFISHER_MIGRATION_DIR:-$HOME/$BRAND_NAME-migration}"
map_old=() map_new=() map_smb=() problems=0 updaters="" node_job="gui/$(id -u)/org.siloserver.node"
case "${1:-}" in plan|migrate|rollback) stage="$1"; shift ;; esac
while [ $# -gt 0 ]; do
  case "$1" in
    --silo) silo="${2:?}"; shift ;;
    --postgres) pg="${2:?}"; shift ;;
    --app) app="${2:?}"; shift ;;
    --map)
      case "${2:-}" in /*=/*) ;; *) echo "error: --map needs /container/path=/host/path" >&2; exit 2 ;; esac
      o="${2%%=*}" n="${2#*=}"
      map_old+=("${o%/}"); map_new+=("${n%/}"); shift ;;
    --replace-existing) replace=1 ;;
    --yes) yes=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done

say() { printf '%s\n' "$*"; }
ok() { printf 'OK       %s\n' "$*"; }
warn() { printf 'WARN     %s\n' "$*"; }
problem() { printf 'PROBLEM  %s\n' "$*"; problems=$((problems + 1)); }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
gb() { awk -v k="$1" 'BEGIN { printf "%.1f GB", k / 1048576 }'; }
app_running() { pgrep -f "/Contents/MacOS/$BRAND_NAME Server\$" >/dev/null; }

# --- containers ---------------------------------------------------------------

inspect() { docker inspect -f "$1" "$2"; }
container_env() { inspect '{{range .Config.Env}}{{println .}}{{end}}' "$1" | sed -n "s/^$2=//p"; }
mounts() { inspect '{{range .Mounts}}{{.Type}}|{{.Source}}|{{.Destination}}{{println}}{{end}}' "$1"; }
published() { inspect '{{range $p, $b := .HostConfig.PortBindings}}{{range $b}}{{$p}}|{{.HostPort}}{{println}}{{end}}{{end}}' "$1"; }
label() { inspect "{{index .Config.Labels \"$2\"}}" "$1"; }
aliases() { inspect '{{range .NetworkSettings.Networks}}{{range .Aliases}}{{println .}}{{end}}{{end}}' "$1"; label "$1" com.docker.compose.service; echo "$1"; }
is_running() { [ "$(inspect '{{.State.Running}}' "$1" 2>/dev/null)" = true ]; }
in_silo() { docker exec -u 0 "$silo" "$@"; }
silo_service() { docker exec -u 0 "$1" /command/s6-svstat -o up,wantedup /run/service/svc-silo 2>/dev/null || true; }

# In the single-container image PostgreSQL has no password: it listens on a socket and admits only the OS user silo.
pg_tool() {
  local tool="$1"; shift
  if [ -n "$single" ]; then docker exec -i -u silo "$silo" "$tool" -h /run/postgresql -U "$db_user" -d "$db_name" "$@"
  else docker exec -i "$pg" "$tool" -U "$db_user" -d "$db_name" "$@"; fi
}
psql_source() { pg_tool psql -XqAt -v ON_ERROR_STOP=1 "$@"; }
setting() { psql_source -c "SELECT value FROM server_settings WHERE key = '$1'"; }

single="" nodes=()
find_containers() {
  local name image mode url rest host candidate servers=()
  while IFS='|' read -r name image; do
    case "$image" in *silo-server*|*"$BRAND_SLUG"-server*) ;; *) continue ;; esac
    mode="$(container_env "$name" MODE)"
    case "$mode" in transcode|proxy) nodes+=("$name") ;; *) servers+=("$name") ;; esac
  done < <(docker ps -a --format '{{.Names}}|{{.Image}}')
  if [ -z "$silo" ]; then
    [ ${#servers[@]} -eq 1 ] || die "found ${#servers[@]} Silo server containers (${servers[*]:-none}); name it with --silo"
    silo="${servers[0]}"
  fi
  docker inspect "$silo" >/dev/null 2>&1 || die "no container named $silo"
  url="$(container_env "$silo" DATABASE_URL)"
  if [ -z "$url$pg$(container_env "$silo" DATABASE_URL_FILE)$(container_env "$silo" FILE__DATABASE_URL)" ]; then
    single=1 pg="$silo" db_user=silo db_name=silo
    return 0
  fi
  case "$url" in postgres*://*@*/*) ;; *) die "cannot tell from $silo's DATABASE_URL which PostgreSQL it uses" ;; esac
  rest="${url#*://}"; db_user="${rest%%[:@]*}"
  rest="${rest##*@}"; host="${rest%%[:/]*}"
  db_name="${rest#*/}"; db_name="${db_name%%\?*}"
  unset url
  if [ -z "$pg" ]; then
    while read -r candidate; do
      [ "$candidate" != "$silo" ] || continue
      if grep -qxF "$host" <<<"$(aliases "$candidate")"; then pg="$candidate"; break; fi
    done < <(docker ps -a --format '{{.Names}}')
    [ -n "$pg" ] || die "no container answers to the database host \"$host\"; name it with --postgres"
  fi
}

# --- the app's binaries -------------------------------------------------------

# Minimum macOS of an arm64 Mach-O file (LC_BUILD_VERSION), as major*65536+minor*256+patch.
minos() {
  od -An -v -tu4 -N 65536 "$1" | tr -s ' ' '\n' | awk 'NF { w[n++] = $1 }
    END { if (w[0] != 4277009103 || w[1] != 16777228) exit 1
      for (p = 8; i++ < w[4]; p += w[p + 1] / 4) if (w[p] == 50) { print w[p + 3]; exit } }'
}

setup_app() {
  server_bin="$app/Contents/Helpers/$BRAND_SLUG-server"
  pgbin="$app/Contents/Resources/postgres/bin"
  [ -x "$server_bin" ] && [ -x "$pgbin/postgres" ] || die "no $BRAND_NAME Server app at $app"
  export LC_ALL=en_US.UTF-8 OPENSSL_CONF="$app/Contents/Resources/etc/openssl.cnf"
}

# --- plan ---------------------------------------------------------------------

check_app() {
  local f m need=0 have
  for f in "$app/Contents/MacOS/$BRAND_NAME Server" "$server_bin" "$pgbin/postgres" "$app/Contents/Resources/ffmpeg/bin/ffmpeg"; do
    m="$(minos "$f")" || { problem "$(basename "$f") is not an arm64 binary"; continue; }
    [ "$m" -le "$need" ] || need="$m"
  done
  have="$(sw_vers -productVersion | awk -F. '{ print $1 * 65536 + $2 * 256 + $3 }')"
  m="macOS $((need >> 16)).$((need >> 8 & 255)) or later; this Mac has $(sw_vers -productVersion) ($(uname -m))"
  if [ "$have" -ge "$need" ] && [ "$(uname -m)" = arm64 ]; then ok "the app needs $m"; else problem "the app needs $m"; fi
  if app_running; then
    if [ "$stage" = migrate ]; then problem "$BRAND_NAME Server is running; quit it first"; else warn "$BRAND_NAME Server is running; quit it before migrating"; fi
  fi
  if [ -e "$root" ]; then
    if [ -n "$replace" ]; then warn "existing data in $root will be moved aside"
    else problem "$root already exists; --replace-existing moves it aside"; fi
  else ok "no existing data in $root"; fi
}

check_database() {
  local source_schema app_schema major ext others
  say "         image $(inspect '{{.Config.Image}}' "$silo"), revision $(label "$silo" org.opencontainers.image.revision)"
  source_schema="$(psql_source -c 'SELECT max(version_id) FROM goose_db_version WHERE is_applied')"
  app_schema="$( (LC_ALL=C grep -aoE 'sql/[0-9]{14}_[a-z0-9_]+\.sql' "$server_bin" || true) | sed 's#sql/##; s/_.*//' | sort -n | tail -1)"
  if [ -z "$app_schema" ]; then problem "cannot read the app's schema version"
  elif [ "$source_schema" -le "$app_schema" ]; then ok "schema $source_schema, the app supports up to $app_schema"
  else problem "Silo's schema $source_schema is newer than the app's $app_schema; update the app first"; fi
  major="$(psql_source -c 'SHOW server_version_num')"; major=$((major / 10000))
  if [ "$major" -le "$("$pgbin/postgres" --version | sed 's/[^0-9]*\([0-9]*\).*/\1/')" ]; then ok "PostgreSQL $major"
  else problem "Silo's PostgreSQL $major is newer than the app's"; fi
  while read -r ext; do
    ls "$app"/Contents/Resources/postgres/share/postgresql*/extension/"$ext.control" >/dev/null 2>&1 ||
      problem "the app has no PostgreSQL extension $ext"
  done < <(psql_source -c 'SELECT extname FROM pg_extension')
  others="$(psql_source -c "SELECT string_agg(datname, ', ') FROM pg_database WHERE NOT datistemplate AND datname NOT IN ('postgres', current_database())")"
  [ -z "$others" ] || warn "$pg also holds other databases, which stay in Docker: $others"
  others="$(psql_source -c "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND pid <> pg_backend_pid() AND application_name NOT ILIKE '%silo%'")"
  [ -n "$single" ] || [ "$others" = 0 ] || say "         $others connections to the database are open now (Silo's own are among them)"
  db_kb=$(($(psql_source -c 'SELECT pg_database_size(current_database())') / 1024))
}

check_storage() {
  local key
  artwork="$(setting artwork.storage_identity)"
  if [ "$(psql_source -c "SELECT count(*) FROM server_settings WHERE (key IN ('artwork.storage_identity', 'storage.operational_identity') AND value LIKE 's3|%')
      OR (key = 'artwork.storage_backend' AND value = 's3') OR (key IN ('s3.public_bucket', 's3.private_bucket', 's3.operational_bucket') AND value <> '')")" != 0 ]; then
    problem "Silo keeps artwork or uploads in S3, which this script does not move; switch to local storage in Silo's admin settings first"
  fi
  [ -z "$(setting storage.transition.target)" ] || problem "a storage transition is unfinished in Silo"
  [ "$(setting userdb.backend)" != sqlite ] || problem "Silo keeps user data in SQLite files, which this script does not move"
  case "$artwork" in local\|*) artwork="${artwork#local|}" ;; *) artwork="$(setting artwork.local_path)" ;; esac
  artwork="${artwork:-/var/lib/silo/artwork}"
  artwork_kb=0 artwork_files=0
  if in_silo test -d "$artwork"; then
    artwork="$(in_silo readlink -f "$artwork")"
    artwork_kb="$(in_silo du -sk "$artwork" | awk '{ print $1 }')"
    artwork_files="$(in_silo find "$artwork" -type f | wc -l | tr -d ' ')"
    ok "artwork and uploads: $artwork in $silo, $artwork_files files, $(gb "$artwork_kb")"
  else problem "the artwork folder $artwork does not exist in $silo"; fi

  key="$({ read_key || true; } | wc -c | tr -d ' ')"
  if [ "$key" -lt 32 ]; then problem "no usable SECRET_KEY in $silo's environment (a key kept only in /config/silo/.env has to move to the container's environment first)"
  elif [ -n "$(read_key | LC_ALL=C sed -n '/^[[:space:]]/p; /[[:space:]]$/p')" ]; then problem "SECRET_KEY starts or ends with a space, which the app would drop"
  else
    key_check="$(read_key | "$server_bin" secret check 2>/dev/null)"
    ok "SECRET_KEY found, check value $key_check (the same one Silo shows under Admin > Backups)"
  fi

  need_kb=$((db_kb * 2 + artwork_kb + 2097152))
  local dir="$root" free
  while [ ! -d "$dir" ]; do dir="$(dirname "$dir")"; done
  free="$(df -k "$dir" | awk 'NR == 2 { print $4 }')"
  if [ "$free" -gt "$need_kb" ]; then ok "disk space: needs about $(gb "$need_kb"), $(gb "$free") free"
  else problem "disk space: needs about $(gb "$need_kb"), only $(gb "$free") free"; fi
}

# As Silo gets it: from the environment s6 hands to services (which includes FILE__SECRET_KEY), the container's, or SECRET_KEY_FILE.
read_key() {
  in_silo sh -c 'f=/run/s6/container_environment/SECRET_KEY
    if [ -s "$f" ]; then cat "$f"; elif [ -n "$SECRET_KEY" ]; then printf %s "$SECRET_KEY"; elif [ -n "$SECRET_KEY_FILE" ]; then cat "$SECRET_KEY_FILE"; fi' | tr -d '\r\n'
}

# Index of the longest mapping that covers $1 in $best, or empty.
find_map() {
  local i len=-1; best=""
  for ((i = 0; i < ${#map_old[@]}; i++)); do
    case "$1/" in "${map_old[i]}"/*) [ ${#map_old[i]} -le $len ] || { best=$i; len=${#map_old[i]}; } ;; esac
  done
}

on_smb() { [ -n "$(find "$1" -maxdepth 0 -fstype smbfs 2>/dev/null)" ]; }

# macOS lists names on an SMB share with accents as separate characters, and after that opens only those; Silo on Linux stored
# the combined ones. Local volumes keep names as they were written. macOS leaves the characters in the first class alone.
mac_name_sql() { # SQL expression
  echo "(SELECT string_agg(CASE WHEN m[1] ~ '^[\u2000-\u2fff\uf900-\ufaff\U00010000-\U0010ffff]' THEN m[1] ELSE normalize(m[1], NFD) END, '' ORDER BY o)
    FROM regexp_matches($1, '[\u2000-\u2fff\uf900-\ufaff\U00010000-\U0010ffff]+|[^\u2000-\u2fff\uf900-\ufaff\U00010000-\U0010ffff]+', 'g') WITH ORDINALITY r(m, o))"
}

stored_name_sql() { # SQL expression for a path on this Mac under mapping $best
  if [ -n "${map_smb[$best]}" ]; then mac_name_sql "$1"; else echo "$1"; fi
}

sample() { # where-clause, host check of up to 15 files under library root $2
  local total=0 found=0 path
  while IFS= read -r -d '' path; do
    total=$((total + 1))
    [ ! -e "$path" ] || found=$((found + 1))
  done < <(psql_source -0 -v root="$2" -v old="${map_old[$best]}" -v new="${map_new[$best]}" <<<"SELECT $(stored_name_sql ":'new' || substr(file_path, length(:'old') + 1)") FROM media_files WHERE missing_since IS NULL AND starts_with(file_path, :'root' || '/') AND $1 ORDER BY random() LIMIT 15")
  [ $total -gt 0 ] || return 0
  if [ $((found * 10)) -lt $((total * 9)) ]; then problem "  $3: only $found of $total sampled files exist"
  elif [ $found -lt $total ]; then warn "  $3: $found of $total sampled files exist"
  else ok "  $3: $found of $total sampled files exist"; fi
}

check_media() {
  local type src dst path i j best given=${#map_old[@]} volumes=""
  while IFS='|' read -r type src dst; do
    [ -n "$dst" ] || continue
    src="${src#/host_mnt}"
    find_map "$dst"; [ -z "$best" ] || [ "${map_old[$best]}" != "$dst" ] || continue
    [ "$(psql_source -v d="$dst" <<<"SELECT count(*) FROM media_folder_paths WHERE path = :'d' OR starts_with(path, :'d' || '/')")" != 0 ] || continue
    if [ "$type" != bind ]; then
      problem "$dst is a Docker volume (such as a network share Docker mounts itself), so its folder on this Mac is unknown. Add: --map $dst=/Volumes/NameOfTheShare"
      volumes="$volumes$dst/"$'\n'
      continue
    fi
    map_old+=("$dst"); map_new+=("$src")
  done < <(mounts "$silo")
  for ((i = 0; i < ${#map_old[@]}; i++)); do
    say "         map ${map_old[i]} -> ${map_new[i]}$([ $i -ge $given ] || echo ' (--map)')"
    map_smb[i]=""
    if on_smb "${map_new[i]}"; then
      map_smb[i]=1
      ok "${map_new[i]} is a network share: accented names will use the Mac's spelling"
      path="$(psql_source -v d="${map_old[i]}" <<<"SELECT min(file_path) FROM media_files WHERE starts_with(file_path, :'d' || '/') AND octet_length(file_path) <> length(file_path) GROUP BY $(mac_name_sql file_path) HAVING count(*) > 1 LIMIT 1")"
      [ -z "$path" ] || problem "Silo lists two files whose names differ only in how accents are written, which a Mac cannot tell apart. Rename or delete one, then rescan in Silo: $path"
    fi
    case "${map_old[i]}${map_new[i]}" in *[\"\\%]*) problem "a mapped path contains a quote, backslash or percent sign" ;; esac
    for ((j = 0; j < ${#map_old[@]}; j++)); do
      [ $i = $j ] && [ "${map_old[i]}" = "${map_new[i]}" ] && continue
      case "${map_new[i]}/" in "${map_old[j]}"/*) problem "${map_new[i]} is inside the container path ${map_old[j]}; this script cannot map that" ;; esac
    done
  done
  while IFS= read -r -d '' path; do
    find_map "$path"
    if [ -z "$best" ]; then
      while read -r dst; do [ -n "$dst" ] || continue; case "$path/" in "$dst"*) continue 2 ;; esac; done <<<"$volumes"
      problem "library folder $path is on no mount of $silo; add --map $path=/path/on/this/Mac"; continue
    fi
    src="${map_new[$best]}${path#"${map_old[$best]}"}"
    src="$(psql_source -v p="$src" <<<"SELECT $(stored_name_sql ":'p'")")"
    if [ ! -d "$src" ]; then problem "library folder $path -> $src does not exist here (is the drive or share mounted?)"; continue; fi
    if ! ls "$src" >/dev/null 2>&1; then problem "library folder $src cannot be read (Terminal may need access under Privacy & Security)"; continue; fi
    ok "library folder $path -> $src"
    [ -n "${map_smb[$best]}" ] || ! on_smb "$src" || problem "  it is on a network share inside ${map_new[$best]}; add --map for the share itself"
    sample 'octet_length(file_path) = length(file_path)' "$path" "plain names"
    sample 'octet_length(file_path) <> length(file_path)' "$path" "non-ASCII names"
  done < <(psql_source -0 -c 'SELECT path FROM media_folder_paths ORDER BY id')
  case " ${map_new[*]:-}" in *" /Volumes/"*) warn "media is on an external or network volume: it must be mounted before the app starts, and macOS will ask once to allow access" ;; esac
}

host_port() { # variable that sets the port inside the container, its default
  local inner; inner="$(container_env "$silo" "$1")"
  published "$silo" | awk -F'|' -v p="${inner:-$2}/tcp" '$1 == p && !n++ { print $2 }'
}

# The server takes these ports from JF_PORT and ABS_PORT, which the app does not set, so it always uses the defaults.
check_compat() { # name, setting, variable, port
  local now; now="$(host_port "$3" "$4")"
  if [ "$(setting "$2")" = false ]; then ok "$1 apps: turned off in Silo, and stays off"
  elif [ "$now" = "$4" ]; then ok "$1 apps keep their address, port $4"
  elif [ -z "$now" ]; then warn "$1 apps: Silo does not publish this port, $BRAND_NAME will answer on $4"
  else warn "$1 apps connect to port $now now; $BRAND_NAME always uses $4, so change it in those apps"; fi
}

# Watchtower updates containers; autoheal restarts unhealthy ones, which Silo is while its server is stopped for the copy.
check_updaters() {
  local name image text
  while IFS='|' read -r name image; do
    case "$image" in *watchtower*|*ouroboros*|*autoheal*) ;; *) continue ;; esac
    updaters="$updaters $name"
    if [ "$(container_env "$name" WATCHTOWER_INCLUDE_STOPPED)" = true ] ||
      [ -n "$(inspect '{{range .Config.Cmd}}{{println .}}{{end}}{{range .Config.Entrypoint}}{{println .}}{{end}}' "$name" | sed -n '/^--include-stopped/p; /^-[a-zA-Z]*S/p')" ]; then
      text="it is set to include stopped containers, so it can also replace the old Silo container after the move: keep it stopped or exclude $silo"
    else text="it only looks at running containers, so it can be started again after the move"; fi
    if ! is_running "$name"; then say "         $name ($image) is stopped; $text"
    elif [ "$stage" = migrate ]; then problem "$name ($image) can update or restart $silo during the move. Stop it first: docker stop $name"
    else warn "$name ($image) can update or restart $silo; before migrating run: docker stop $name ($text)"; fi
  done < <(docker ps -a --format '{{.Names}}|{{.Image}}')
}

check_environment() {
  local port owner name c policy
  app_port="$(defaults read "$BRAND_BUNDLE_ID" port 2>/dev/null || echo 8080)"
  web_port="$(host_port PORT 8080)"
  for port in "$app_port" 8096 13378; do
    if grep -q "|$port\$" <<<"$(published "$silo")"; then ok "port $port is Silo's and becomes free when it stops"
    elif nc -z 127.0.0.1 "$port" 2>/dev/null; then
      owner="$(lsof -nP -iTCP:"$port" -sTCP:LISTEN 2>/dev/null | awk 'NR == 2 { print $1 }')"
      problem "port $port is in use by ${owner:-another program}"
    else ok "port $port is free"; fi
  done
  if [ -z "$web_port" ]; then warn "$silo publishes no web port; $BRAND_NAME will answer on $app_port"
  elif [ "$web_port" = "$app_port" ]; then ok "$BRAND_NAME will answer on Silo's port $web_port"
  else warn "Silo answers on port $web_port, $BRAND_NAME on $app_port. To keep the address, before opening the app: defaults write $BRAND_BUNDLE_ID port -int $web_port"; fi
  check_compat Jellyfin jellyfin_compat.enabled JF_PORT 8096
  check_compat Audiobookshelf audiobookshelf_compat.enabled ABS_PORT 13378
  for c in "$silo" ${nodes[@]+"${nodes[@]}"}; do
    policy="$(inspect '{{.HostConfig.RestartPolicy.Name}}' "$c")"
    if [ "$policy" = always ]; then warn "$c has restart policy always: it comes back when OrbStack or the Mac restarts. Prevent that with: docker update --restart=unless-stopped $c"
    else ok "$c has restart policy ${policy:-no}: it stays stopped"; fi
  done
  name="$(container_env "$silo" TZ)"
  say "         the container's time zone is ${name:-UTC}; daily schedules will run in this Mac's, $(readlink /etc/localtime | sed 's#.*zoneinfo/##')"
  name="$(inspect '{{range .Config.Env}}{{println .}}{{end}}' "$silo" | sed -n 's/^\(SILO_[A-Z0-9_]*\)=..*/\1/p' | sed '/^SILO_PLUGIN_CACHE_DIR$/d' | sort | tr '\n' ' ')"
  [ -z "$name" ] || warn "set in the container only (most are also stored in the database; check SILO_SYNC_ENABLED, SILO_NET_* and *_FILE): $name"
  if launchctl print "$node_job" >/dev/null 2>&1; then
    warn "a native Silo transcode node runs on this Mac; $BRAND_NAME does not need it (see the next steps)"
  fi
  while read -r name; do [ -z "$name" ] || warn "address that may only work inside Docker, check it in the admin settings: $name"; done < <(psql_source <<'SQL' 2>&1 | sed -n 's/^.*KF: //p'
DO $$
DECLARE r record; v text;
BEGIN
  FOR r IN SELECT table_name t, column_name c FROM information_schema.columns WHERE table_schema = 'public' AND
    (column_name = 'base_url' OR (table_name = 'stream_nodes' AND column_name = 'url') OR (table_name = 'server_settings' AND column_name = 'value')) LOOP
    FOR v IN EXECUTE format($q$SELECT DISTINCT substring(%1$I from '^[a-z]+://(?:[^/@]*@)?([^/]+)') FROM public.%2$I
      WHERE %1$I ~ '^(https?|redis)://([^/@]*@)?([^./:]+|host\.docker\.internal)(:|/|$)'$q$, r.c, r.t) LOOP
      RAISE WARNING 'KF: % (%)', v, r.t;
    END LOOP;
  END LOOP;
END $$;
SQL
  )
  name="$(psql_source -c "SELECT string_agg(plugin_id, ', ') FROM plugin_installations WHERE enabled AND repository_id IS NULL AND kind <> 'builtin'")"
  [ -z "$name" ] || warn "uploaded plugins have no catalog to fetch a Mac build from and must be installed again: $name"
}

plan() {
  find_containers
  say "Silo: $silo   PostgreSQL: $([ -n "$single" ] && echo "inside $silo" || echo "$pg") (database $db_name)   nodes: ${nodes[*]:-none}"
  is_running "$silo" && is_running "$pg" || die "Silo has to be running; start it with: $(start_command)"
  if [ -n "$single" ]; then
    in_silo test -e /run/silo-omnibus/postgres.enabled || die "$silo does not run its own PostgreSQL and names no other one"
    [ "$(silo_service "$silo")" = "true true" ] || die "the Silo server inside $silo is not running, or cannot be controlled on its own; try: docker restart $silo"
    ok "single-container Silo; its server can be stopped while its PostgreSQL stays up"
  fi
  psql_source -c 'SELECT 1' >/dev/null || die "cannot query database $db_name in $pg"
  check_app
  check_database
  check_storage
  check_media
  check_environment
  check_updaters
  say
  if [ $problems -gt 0 ]; then say "$problems problem(s) found. Nothing was changed."; exit 1; fi
  say "No problems found."
}

# --- migrate ------------------------------------------------------------------

quote() { printf "'%s'" "$(printf %s "$1" | sed "s/'/''/g")"; }

# The app has no psql, so SQL runs in PostgreSQL's single-user mode: a command ends at ";" and a blank line.
sql_target() {
  "$pgbin/postgres" --single -j -D "$new/postgres/data" -c exit_on_error=on -c log_min_messages=warning "$BRAND_SLUG" >>"$log" 2>&1 ||
    die "a database step failed; see $log$(sed -nE 's/^.*(ERROR|FATAL): */: /p; s/^.*DETAIL: */ - /p' "$log" | tail -2)"
}

postgres_up() {
  "$pgbin/postgres" -D "$new/postgres/data" -c listen_addresses= -c "unix_socket_directories=$sock" \
    -c unix_socket_permissions=0700 -c port=5432 >>"$log" 2>&1 &
  pg_pid=$!
  local i
  for ((i = 0; i < 120; i++)); do
    kill -0 "$pg_pid" 2>/dev/null || die "the app's PostgreSQL did not start; see $log"
    ! "$pgbin/pg_isready" -q -h "$sock" -U "$BRAND_SLUG" || return 0
    sleep 0.5
  done
  die "the app's PostgreSQL did not become ready; see $log"
}

postgres_down() {
  [ -n "$pg_pid" ] || return 0
  kill -INT "$pg_pid" 2>/dev/null || true
  wait "$pg_pid" || true
  pg_pid=""
}

count_sql() {
  cat <<'SQL'
DO $$
DECLARE r record; n bigint;
BEGIN
  FOR r IN SELECT c.relname FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p') AND NOT c.relispartition ORDER BY c.relname COLLATE "C" LOOP
    EXECUTE format('SELECT count(*) FROM public.%I', r.relname) INTO n;
    RAISE WARNING 'KF: % %', r.relname, n;
  END LOOP;
END $$;

SQL
}

# Every text, text[] and json column is searched, because which tables hold paths depends on the features in use.
# Left alone: history tables, and the other side's half of a path translation.
remap_sql() {
  local i
  echo "BEGIN;"
  echo
  echo "CREATE TEMP TABLE kf_map (old text, new text, smb boolean);"
  echo
  echo "CREATE FUNCTION pg_temp.mac_name(v text) RETURNS text LANGUAGE sql IMMUTABLE AS \$\$ SELECT $(mac_name_sql v) \$\$;"
  echo
  for ((i = 0; i < ${#map_old[@]}; i++)); do
    [ "${map_old[i]}" = "${map_new[i]}" ] && [ -z "${map_smb[i]}" ] && continue
    echo "INSERT INTO kf_map VALUES ($(quote "${map_old[i]}"), $(quote "${map_new[i]}"), $([ -n "${map_smb[i]}" ] && echo true || echo false));"; echo
  done
  cat <<'SQL'
CREATE FUNCTION pg_temp.remap(v text) RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE scheme text := CASE WHEN starts_with(v, 'file://') THEN 'file://' ELSE '' END; p text := substr(v, length(scheme) + 1); m record; moved text;
BEGIN
  FOR m IN SELECT * FROM kf_map ORDER BY length(old) DESC LOOP
    IF p = m.old OR starts_with(p, m.old || '/') THEN
      moved := m.new || substr(p, length(m.old) + 1);
      RETURN scheme || CASE WHEN m.smb THEN pg_temp.mac_name(moved) ELSE moved END;
    END IF;
  END LOOP;
  RETURN v;
END $$;

CREATE FUNCTION pg_temp.remap(j jsonb) RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
BEGIN
  CASE jsonb_typeof(j)
    WHEN 'string' THEN RETURN to_jsonb(pg_temp.remap(j #>> '{}'));
    WHEN 'array' THEN RETURN (SELECT coalesce(jsonb_agg(pg_temp.remap(e) ORDER BY o), '[]') FROM jsonb_array_elements(j) WITH ORDINALITY t(e, o));
    WHEN 'object' THEN RETURN (SELECT coalesce(jsonb_object_agg(k, pg_temp.remap(e)), '{}') FROM jsonb_each(j) t(k, e));
    ELSE RETURN j;
  END CASE;
END $$;

CREATE FUNCTION pg_temp.remap_key(j jsonb, k text) RETURNS jsonb LANGUAGE sql STABLE AS $$
  SELECT coalesce(jsonb_agg(CASE WHEN e ? k THEN e || jsonb_build_object(k, pg_temp.remap(e ->> k)) ELSE e END ORDER BY o), '[]') FROM jsonb_array_elements(j) WITH ORDINALITY t(e, o)
$$;

DO $$
DECLARE r record; n bigint;
BEGIN
  CREATE TEMP TABLE kf_match AS SELECT old <> new AS moves, string_agg(format('%%1$s = %1$L OR starts_with(%%1$s, %2$L) OR starts_with(%%1$s, %3$L)', old, old || '/', 'file://' || old || '/'), ' OR ') AS plain,
         string_agg(format('strpos(%%1$s, %1$L) > 0 OR strpos(%%1$s, %2$L) > 0 OR strpos(%%1$s, %3$L) > 0', '"' || old || '"', '"' || old || '/', '"file://' || old || '/'), ' OR ') AS quoted
    FROM kf_map GROUP BY 1;
  CREATE TEMP TABLE kf_columns AS
    SELECT moves, t.relname, a.attname, a.atttypid::regtype::text AS type,
           CASE WHEN a.atttypid IN ('text'::regtype, 'varchar'::regtype) THEN format('(' || plain || ')', format('%I', a.attname))
                WHEN a.atttypid = 'jsonb'::regtype THEN format('(' || quoted || ')', format($q$replace(%I::text, '\"', '')$q$, a.attname))
                ELSE format('EXISTS (SELECT 1 FROM unnest(%I) u WHERE ' || format(plain, 'u') || ')', a.attname) END AS cond
    FROM pg_class t JOIN pg_attribute a ON a.attrelid = t.oid CROSS JOIN kf_match
    WHERE t.relnamespace = 'public'::regnamespace AND t.relkind IN ('r', 'p') AND NOT t.relispartition
      AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = ''
      AND a.atttypid IN ('text'::regtype, 'varchar'::regtype, 'jsonb'::regtype, 'text[]'::regtype)
      AND t.relname NOT IN ('operational_logs', 'activity_log', 'policy_decisions', 'autoscan_events', 'autoscan_webhook_deliveries',
                            'webhook_sync_event_logs', 'admin_jobs', 'task_executions', 'server_settings')
      AND (t.relname, a.attname) NOT IN (('autoscan_sources', 'path_rewrites'), ('stream_nodes', 'path_mappings'));
  FOR r IN SELECT relname, string_agg(format(CASE WHEN type = 'text[]' THEN '%1$I = CASE WHEN %2$s THEN ARRAY(SELECT pg_temp.remap(u) FROM unnest(%1$I) WITH ORDINALITY x(u, o) ORDER BY o) ELSE %1$I END'
             ELSE '%1$I = CASE WHEN %2$s THEN pg_temp.remap(%1$I) ELSE %1$I END' END, attname, cond), ', ') AS assignments, string_agg(cond, ' OR ') AS cond
           FROM kf_columns GROUP BY relname, moves ORDER BY relname LOOP
    EXECUTE format('UPDATE public.%I SET %s WHERE %s', r.relname, r.assignments, r.cond);
    GET DIAGNOSTICS n = ROW_COUNT;
    IF n > 0 THEN RAISE WARNING 'KF: paths in %: % rows', r.relname, n; END IF;
  END LOOP;
  -- Corrections made by hand to folders without a provider ID are keyed by the folder's title, in which the scanner turns separate accents into spaces.
  UPDATE media_group_overrides o SET content_group_key = regexp_replace(regexp_replace(pg_temp.mac_name(content_group_key), '[\u0300-\u036f\u3099\u309a]+ *', ' ', 'g'), ' \|', '|', 'g')
    WHERE EXISTS (SELECT 1 FROM media_folder_paths p JOIN kf_map m ON m.smb AND (p.path = m.new OR starts_with(p.path, m.new || '/')) WHERE p.media_folder_id = o.media_folder_id);
  UPDATE autoscan_sources SET path_rewrites = pg_temp.remap_key(path_rewrites, 'to');
  UPDATE autoscan_sources s SET path_rewrites = path_rewrites || (SELECT coalesce(jsonb_agg(jsonb_build_object('from', old, 'to', pg_temp.remap(old))), '[]') FROM kf_map
    WHERE old <> new AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(s.path_rewrites) e WHERE rtrim(e ->> 'from', '/') = old));
  UPDATE stream_nodes SET path_mappings = pg_temp.remap_key(path_mappings, 'server_path') WHERE path_mappings <> '[]';
  FOR r IN SELECT * FROM kf_columns WHERE moves LOOP
    EXECUTE format('SELECT count(*) FROM public.%I WHERE %s', r.relname, r.cond) INTO n;
    IF n > 0 THEN RAISE EXCEPTION '% rows of %.% still hold a container path', n, r.relname, r.attname; END IF;
  END LOOP;
  RAISE WARNING 'KF: container paths left: 0 (% columns checked)', (SELECT count(*) FROM kf_columns WHERE moves);
END $$;

SQL
}

# Paths are the values the app passes in its server's environment (ServerService.swift).
# The server refuses to start when the recorded artwork location is not the configured one.
settings_sql() {
  local server; server="$(cd "$(dirname "$root")" && pwd -P)/$(basename "$root")/server"
  cat <<SQL
DO \$\$
DECLARE old_store text := (SELECT value FROM server_settings WHERE key = 'artwork.storage_identity'); new_store text := 'local|' || $(quote "$server/artwork"); n bigint;
BEGIN
  INSERT INTO server_settings (key, value) VALUES
    ('artwork.local_path', $(quote "$server/artwork")), ('playback.transcode_dir', $(quote "$server/transcode")),
    ('download.artifact_dir', $(quote "$server/downloads")), ('playback.ffmpeg_path', $(quote "$app/Contents/Resources/ffmpeg/bin/ffmpeg")),
    ('jellyfin_compat.web_install_dir', $(quote "$server/compat/jellyfin-web")), ('jellyfin_compat.web_dir', $(quote "$server/compat/jellyfin-web/current")),
    ('playback.hw_accel', 'auto'), ('playback.hw_device', '')
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
  UPDATE server_settings SET value = new_store WHERE key = 'artwork.storage_identity' AND value LIKE 'local|%';
  UPDATE media_file_trickplay SET store_identity = new_store WHERE store_identity = old_store;
  UPDATE media_file_trickplay SET delivery_scope = new_store WHERE delivery_scope = old_store;
  DELETE FROM server_settings WHERE key IN ('redis.url', 'redis.db');
  UPDATE server_settings SET value = 'postgres' WHERE key = 'catalog.search.provider' AND value = 'meilisearch';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n > 0 THEN RAISE WARNING 'KF: search switched from Meilisearch to the built-in one'; END IF;
  UPDATE stream_nodes SET enabled = false WHERE enabled AND url ~ '^https?://(host\\.docker\\.internal|localhost|127\\.[0-9.]+|[^./:]+)(:|/|\$)';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n > 0 THEN RAISE WARNING 'KF: transcode nodes switched off: %', n; END IF;
  IF NOT EXISTS (SELECT 1 FROM stream_nodes WHERE enabled) THEN
    UPDATE server_settings SET value = CASE value WHEN 'worker_only' THEN 'prefer_transcode' WHEN 'transcode_nodes_only' THEN 'prefer_transcode_nodes' ELSE 'prefer_proxy' END
      WHERE (key LIKE 'playback.%' OR key = 'subtitles.sync_execution') AND value IN ('worker_only', 'transcode_nodes_only', 'proxy_only');
  END IF;
  DELETE FROM node_heartbeats;
  RAISE WARNING 'KF: settings for this Mac written';
END \$\$;

COMMIT;

ANALYZE;

SQL
}

# restart, where the container can be up with the server inside it stopped
start_command() {
  if [ -z "$single" ]; then echo "docker start $pg $silo${nodes[*]:+ ${nodes[*]}}"
  elif is_running "$silo"; then echo "docker restart $silo${nodes[*]:+ ${nodes[*]}}"
  else echo "docker start $silo${nodes[*]:+ ${nodes[*]}}"; fi
}

stop_container() {
  docker stop -t 120 "$1" >/dev/null || die "docker could not stop $1"
  ! is_running "$1" || die "$1 is still running"
}

database_clients() { psql_source -c "SELECT count(*) FROM pg_stat_activity WHERE backend_type = 'client backend' AND pid <> pg_backend_pid()"; }

# s6-svc -d ends the server and keeps its supervisor from starting it again; PostgreSQL is a service of its own.
stop_server_only() {
  local i
  in_silo /command/s6-svc -wD -T 150000 -d /run/service/svc-silo || die "the Silo server inside $silo did not stop"
  server_is_down || die "the Silo server inside $silo is not down"
  for ((i = 0; i < 30; i++)); do
    [ "$(database_clients)" != 0 ] || return 0
    sleep 0.5
  done
  die "something is still connected to Silo's database, so a copy could be inconsistent"
}

server_is_down() { [ "$(silo_service "$silo")" = "false false" ]; }

on_exit() {
  local status=$?
  trap - EXIT
  postgres_down
  [ -z "$sock" ] || rm -rf "$sock"
  [ -n "$finished" ] || {
    say
    say "The migration did not finish. Silo's data is unchanged; start it again with:"
    say "  $(start_command)"
    say "The unfinished copy is $new; you can delete it. Log: $log"
    [ "$status" -ne 0 ] || status=1
  }
  exit "$status"
}

step() { say; say "== $*"; }
report() { sed -n "$1,\$s/^.*KF: /  /p" "$log"; }

migrate() {
  plan
  local ts backup before answer node
  ts="$(date +%Y%m%d-%H%M%S)"
  if [ -z "$yes" ]; then
    say "Silo will be stopped and stays stopped. Its containers, volumes and files are not changed."
    printf 'Type "migrate" to continue: '; read -r answer; [ "$answer" = migrate ] || die "cancelled; nothing was changed"
  fi
  backup="$work/$ts"; new="$root.migrating-$ts"; log="$backup/migrate.log"
  pg_pid="" sock="" finished=""
  mkdir -p "$backup" "$new/postgres/data" "$new/server/artwork"
  chmod 700 "$work" "$backup" "$new"
  mkdir "$new/postgres/run"
  trap on_exit EXIT
  trap 'exit 130' INT TERM HUP

  read_key >"$new/secret-key"
  [ "$("$server_bin" secret check --file "$new/secret-key" 2>/dev/null)" = "$key_check" ] || die "the copied key does not match"
  printf '%s\n' $([ -n "$single" ] || echo "$pg") "$silo" ${nodes[@]+"${nodes[@]}"} >"$backup/containers"

  step "Stopping the Silo server"
  for node in ${nodes[@]+"${nodes[@]}"}; do stop_container "$node"; done
  if [ -n "$single" ]; then stop_server_only; else stop_container "$silo"; fi

  step "Copying the database and artwork"
  count_sql | psql_source 2>&1 | sed -n 's/^.*KF: //p' >"$backup/rows-silo.txt"
  [ -s "$backup/rows-silo.txt" ] || die "could not count the rows in Silo's database"
  pg_tool pg_dump -Fc </dev/null >"$backup/silo.dump" || die "pg_dump failed"
  "$pgbin/pg_restore" -l "$backup/silo.dump" >/dev/null || die "the database dump is not readable"
  say "  dump: $backup/silo.dump ($(du -h "$backup/silo.dump" | awk '{ print $1 }'))"
  docker cp "$silo:$artwork/." "$new/server/artwork" >/dev/null || die "could not copy the artwork"
  node="$(find "$new/server/artwork" -type f | wc -l | tr -d ' ')"
  if [ "$node" = "$artwork_files" ]; then say "  artwork: $node files"; else warn "artwork: $node files copied, $artwork_files counted while Silo was running"; fi
  if [ -n "$single" ]; then
    server_is_down && [ "$(database_clients)" = 0 ] || die "the Silo server came back during the copy"
    stop_container "$silo"
    say "  $silo is stopped"
  fi

  step "Restoring into the app's PostgreSQL"
  "$pgbin/initdb" -D "$new/postgres/data" -U "$BRAND_SLUG" --encoding=UTF8 --locale=en_US.UTF-8 \
    --auth-local=trust --auth-host=scram-sha-256 >>"$log" 2>&1 || die "initdb failed; see $log"
  sock="$(mktemp -d /tmp/kfm.XXXXXX)"
  postgres_up
  "$pgbin/createdb" -h "$sock" -U "$BRAND_SLUG" "$BRAND_SLUG"
  restore() { "$pgbin/pg_restore" --no-owner --no-privileges --exit-on-error -h "$sock" -U "$BRAND_SLUG" -d "$BRAND_SLUG" "$@" "$backup/silo.dump" >>"$log" 2>&1 || die "pg_restore failed; see $log"; }
  restore --section=pre-data
  restore --section=data -j 4
  postgres_down
  before=$(($(wc -l <"$log") + 1))
  count_sql | sql_target
  report "$before" | sed 's/^  //' >"$backup/$rows_app"
  cmp -s "$backup/rows-silo.txt" "$backup/$rows_app" || die "row counts differ; compare rows-silo.txt and $rows_app in $backup"
  say "  $(awk '{ n += $2 } END { print n " rows in " NR " tables, the same as in Silo" }' "$backup/rows-silo.txt")"
  before=$(($(wc -l <"$log") + 1))
  # normalized_title is recomputed on restore, and macOS classifies a few characters (such as the numeral II) differently
  # from Linux, so alternative titles that differed there can be equal here and break the unique index.
  sql_target <<'SQL'
DO $$
DECLARE n bigint;
BEGIN
  DELETE FROM media_item_aliases WHERE id IN (SELECT id FROM (SELECT id, row_number() OVER
    (PARTITION BY content_id, normalized_title, language, kind, provider, snapshot_language ORDER BY id) AS copy FROM media_item_aliases
    WHERE normalized_title IS NOT NULL AND snapshot_language IS NOT NULL) d WHERE copy > 1);
  GET DIAGNOSTICS n = ROW_COUNT;
  RAISE WARNING 'KF: duplicate alternative titles removed: %', n;
END $$;

SQL
  postgres_up
  restore --section=post-data -j 4
  postgres_down

  step "Adjusting paths and settings for this Mac"
  { remap_sql; settings_sql; } | sql_target
  report "$before"

  step "Putting the data in place"
  if [ -e "$root" ]; then
    [ -n "$replace" ] || die "$root appeared meanwhile"
    ! app_running || die "$BRAND_NAME Server was started meanwhile"
    mv "$root" "$root.before-$ts"
    say "  the previous data is now $root.before-$ts"
  fi
  mv "$new" "$root"
  finished=1
  say "  $root"

  say
  say "Done. Silo is stopped and intact; $BRAND_NAME Server has not been started."
  say "Next steps, in this order:"
  if [ -n "$web_port" ] && [ "$web_port" != "$app_port" ]; then
    say "  - Keep Silo's address: defaults write $BRAND_BUNDLE_ID port -int $web_port"
  fi
  if launchctl print "$node_job" >/dev/null 2>&1; then
    say "  - Stop the old transcode node, now and at login: launchctl bootout $node_job; launchctl disable $node_job"
    say "    (to have it back: launchctl enable $node_job; launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/org.siloserver.node.plist)"
  fi
  say "  - Make sure the media is mounted: $(printf '%s  ' "${map_new[@]}")"
  say "  - Open $BRAND_NAME Server, allow access to the media when macOS asks, and play something."
  say "  - Update anything that calls Silo by its container name, and the addresses listed as WARN above."
  [ -z "$updaters" ] || say "  - See the notes above before starting$updaters again."
  [ -n "$single" ] || say "  - $pg and any Redis container still run; nothing uses them now, so you can stop them with docker stop."
  say "To go back to Silo: quit $BRAND_NAME Server, then run: $0 rollback"
  say "The dump in $backup holds your whole library and accounts; keep it private."
}

# --- rollback -----------------------------------------------------------------

rollback() {
  local list="" f c containers=()
  ! app_running || die "quit $BRAND_NAME Server first; it uses the same ports"
  for f in "$work"/*/containers; do [ ! -f "$f" ] || list="$f"; done
  if [ -n "$list" ]; then while read -r c; do containers+=("$c"); done <"$list"
  else find_containers; containers=($([ -n "$single" ] || echo "$pg") "$silo" ${nodes[@]+"${nodes[@]}"}); fi
  for c in "${containers[@]}"; do
    if is_running "$c" && [ "$(silo_service "$c")" = "false false" ]; then
      docker restart -t 120 "$c" >/dev/null || die "could not restart $c"; say "restarted $c"
    else docker start "$c" >/dev/null || die "could not start $c"; say "started $c"; fi
  done
  say "Silo is back as it was when it was stopped. Anything watched or changed in $BRAND_NAME since then is not in it."
  [ ! -e "$root" ] || say "$BRAND_NAME's data is still in $root; a new migration needs --replace-existing."
}

command -v docker >/dev/null || die "docker not found; is OrbStack installed and running?"
docker ps >/dev/null 2>&1 || die "docker does not answer; start OrbStack"
case "$stage" in
  plan) setup_app; plan ;;
  migrate) setup_app; migrate ;;
  rollback) rollback ;;
esac
