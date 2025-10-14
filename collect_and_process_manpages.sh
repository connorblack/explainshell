#!/bin/bash

set -euo pipefail

# Purpose: Collect manpages for all executables discoverable via PATH and import into the explainshell DB
# Default behavior is safe, incremental, and scoped for testing.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$SCRIPT_DIR"

# Defaults (tunable via flags)
SECTIONS="1,1posix,1ssl,1x,1m,8" # prefer common user/admin sections; expandable
MAX_CMDS=0                       # 0 means unlimited; override with --max N
DRY_RUN=false
OVERWRITE=true
DROP_DB=false
YES=false
AUGMENT_MANINDEX=false
INCLUDE_DIRS=""           # comma-separated patterns to include PATH entries
EXCLUDE_DIRS=""           # comma-separated patterns to exclude PATH entries
EXCLUDE_BASENAME_REGEX="" # regex to skip certain basenames (e.g., version-suffixed)

# Paths
STAGING_DIR="$SCRIPT_DIR/.staging_gz"
MANIFEST="$SCRIPT_DIR/.staging_manifest.tsv"
PROCESSED_LOG="$SCRIPT_DIR/manpages_collection/processed.log"
CLASSIFIER_BSON="$ROOT_DIR/dump/explainshell/classifier.bson"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

usage() {
    cat << USAGE
Usage: $(basename "$0") [options]

Options:
  -s, --sections "1,8"      Comma-separated manual sections to prefer (default: 1,8)
  -n, --max N                Max number of commands to process (default: unlimited; 0 = unlimited)
  -y, --yes                  Non-interactive import (skip prompt)
  -o, --overwrite            Overwrite existing manpages (default: true)
  -D, --drop                 Drop manpage collections before import (dangerous)
      --dry-run              Do not import; just list planned actions
      --augment-manindex     Also traverse manpath directories and ingest all entries for chosen sections
      --include-dirs globs   Comma-separated glob patterns to include PATH dirs
      --exclude-dirs globs   Comma-separated glob patterns to exclude PATH dirs
      --exclude-pattern re   Regex to skip command basenames (e.g., '.*@[0-9]+$')

Examples:
  $(basename "$0") --max 50 --dry-run
  $(basename "$0") -n 150 -y --overwrite
USAGE
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -s | --sections)
                SECTIONS="$2"
                shift 2
                ;;
            -n | --max)
                MAX_CMDS="$2"
                shift 2
                ;;
            -y | --yes)
                YES=true
                shift
                ;;
            -o | --overwrite)
                OVERWRITE=true
                shift
                ;;
            -D | --drop)
                DROP_DB=true
                shift
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --augment-manindex)
                AUGMENT_MANINDEX=true
                shift
                ;;
            --include-dirs)
                INCLUDE_DIRS="$2"
                shift 2
                ;;
            --exclude-dirs)
                EXCLUDE_DIRS="$2"
                shift 2
                ;;
            --exclude-pattern)
                EXCLUDE_BASENAME_REGEX="$2"
                shift 2
                ;;
            -h | --help)
                usage
                exit 0
                ;;
            *)
                echo -e "${RED}Unknown option: $1${NC}"
                usage
                exit 1
                ;;
        esac
    done
}

log() { echo -e "${CYAN}==>${NC} $*"; }
ok() { echo -e "${GREEN}✓${NC} $*"; }
warn() { echo -e "${YELLOW}!${NC} $*"; }
err() { echo -e "${RED}✗${NC} $*"; }

# Resolve docker compose service container id
compose_cid() {
    local svc="$1"
    docker compose ps -q "$svc" 2> /dev/null || true
}

# Filter PATH dirs by include/exclude globs
filter_path_dirs() {
    local path_dirs
    IFS=':' read -r -a path_dirs <<< "$PATH"
    for d in "${path_dirs[@]}"; do
        [ -n "$d" ] && [ -d "$d" ] || continue
        local include_ok=true
        if [ -n "$INCLUDE_DIRS" ]; then
            include_ok=false
            IFS=',' read -r -a incs <<< "$INCLUDE_DIRS"
            for g in "${incs[@]}"; do
                if [[ $d == $g ]]; then
                    include_ok=true
                    break
                fi
            done
        fi
        $include_ok || continue
        local exclude_ok=true
        if [ -n "$EXCLUDE_DIRS" ]; then
            IFS=',' read -r -a excs <<< "$EXCLUDE_DIRS"
            for g in "${excs[@]}"; do
                if [[ $d == $g ]]; then
                    exclude_ok=false
                    break
                fi
            done
        fi
        $exclude_ok || continue
        echo "$d"
    done
}

# Discover unique executables by basename, respecting PATH order
discover_commands() {
    local dirs=("$(filter_path_dirs | tr '\n' ' ')")
    # Print dir<TAB>basename<TAB>fullpath for all executables (no dedupe here)
    for d in ${dirs[*]}; do
        [ -d "$d" ] || continue
        find "$d" -maxdepth 1 \( -type f -o -type l \) -perm -111 -print 2> /dev/null \
            | awk -v dir="$d" -F/ '{print dir"\t"$NF"\t"$0}'
    done
}

# Choose one preferred executable per basename based on directory and version policies
choose_preferred_commands() {
    awk -v home="$HOME" '
function dirprio(dir, home,   p){
  if (dir=="/usr/bin") return 1;
  if (dir=="/opt/homebrew/bin") return 2;
  if (dir=="/opt/conda/bin") return 3;
  if (dir=="/usr/local/bin") return 4;
  if (dir==(home"/bin")) return 5;
  if (dir==(home"/.local/bin")) return 6;
  return 0;
}
function is_unversioned(name){
  # treat unversioned if it does not end with @ver, -ver or numeric tail
  return name !~ /(@[0-9]+(\.[0-9]+)*)$/ && name !~ /-([0-9]+(\.[0-9]+)*)$/ && name !~ /[0-9]+(\.[0-9]+)*$/;
}
function parsever(name,   ver,n,i,sum,mul,a){
  ver="";
  if (match(name, /@[0-9.]+$/))      ver=substr(name, RSTART+1, RLENGTH-1);
  else if (match(name, /-[0-9.]+$/)) ver=substr(name, RSTART+1, RLENGTH-1);
  else if (match(name, /[0-9.]+$/))  ver=substr(name, RSTART,   RLENGTH);
  if (ver=="") return 0;
  n=split(ver, a, /\./); sum=0; mul=1000000; for (i=1;i<=n;i++){ sum+=a[i]*mul; mul/=1000 }
  return sum;
}
{
  dir=$1; name=$2; path=$3;
  pr=dirprio(dir, home);
  uv=is_unversioned(name)?1:0;
  ver=parsever(name);
  key=name;
  if (!(key in best) || pr>best_pr[key] || (pr==best_pr[key] && (uv>best_uv[key] || (uv==best_uv[key] && ver>best_ver[key])))){
    best[key]=path; best_pr[key]=pr; best_uv[key]=uv; best_ver[key]=ver; best_dir[key]=dir;
  }
}
END{ for (k in best) print k"\t"best_dir[k]"\t"best[k] }
'
}

# Resolve a manpage path for a command basename, preferring sections
manpath_for_dir() {
    local bindir="$1"
    local parent base cand
    parent="${bindir%/*}"
    base="${bindir##*/}"
    cand=""
    if [ "$base" = "bin" ]; then
        cand="$parent/share/man"
    fi
    if [ -d "$cand" ]; then
        echo "$cand"
    else
        echo ""
    fi
}

resolve_manpath() {
    local cmd="$1"
    local sections_csv="$2"
    local bindir_hint="$3"
    local mp=""
    local manprefix
    manprefix=$(manpath_for_dir "$bindir_hint")
    local envprefix=""
    if [ -n "$manprefix" ]; then envprefix="MANPATH=$manprefix:$MANPATH"; fi
    # get all candidates (-a), split on whitespace into lines, keep files only
    if [ -n "$envprefix" ]; then
        mp=$(env $envprefix man -w -a "$cmd" 2> /dev/null || true)
    else
        mp=$(man -w -a "$cmd" 2> /dev/null || true)
    fi
    [ -n "$mp" ] || return 1
    # Build ordered list by preferred sections, preferring paths under manprefix
    local best="" best_rank=999 best_pref=0
    local tok
    # turn into lines without using a pipeline (avoid subshell)
    while IFS= read -r tok; do
        [ -f "$tok" ] || continue
        local sec
        sec=$(extract_section "$tok")
        local rank=999 i=0 found=0
        IFS=',' read -r -a secs <<< "$sections_csv"
        for s in "${secs[@]}"; do
            if [ "$sec" = "$s" ]; then
                rank=$i
                found=1
                break
            fi
            i=$((i + 1))
        done
        local pref=0
        if [ -n "$manprefix" ] && [[ $tok == "$manprefix"* ]]; then pref=1; fi
        # choose if better: lower rank, then prefer in-prefix, else keep earliest
        if [ -z "$best" ] || [ "$found" -eq 1 -a "$rank" -lt "$best_rank" ] || { [ "$rank" -eq "$best_rank" ] && [ "$pref" -gt "$best_pref" ]; }; then
            best="$tok"
            best_rank=$rank
            best_pref=$pref
        fi
    done < <(printf "%s\n" $mp)
    if [ -n "$best" ]; then
        echo "$best"
        return 0
    fi
    return 1
}

# Extract section from a manpage filename
extract_section() {
    local f="$1"
    local b
    b="${f##*/}"
    # match like name.1, name.1posix, name.8 etc
    echo "$b" | sed -E 's/.*\.([0-9A-Za-z]+)(\.gz)?$/\1/'
}

ensure_classifier() {
    if [ ! -f "$CLASSIFIER_BSON" ]; then
        warn "classifier dump not found at $CLASSIFIER_BSON; skipping classifier import"
        return 0
    fi
    local dbcid
    dbcid=$(compose_cid db)
    if [ -z "$dbcid" ]; then
        err "db service is not running. Start with: docker compose up -d"
        exit 1
    fi
    log "Importing classifier training set into MongoDB (dropping existing)"
    docker cp "$CLASSIFIER_BSON" "$dbcid:/tmp/classifier.bson"
    docker compose exec -T db sh -lc "mongorestore --drop --nsInclude explainshell.classifier --collection classifier --db explainshell /tmp/classifier.bson" > /dev/null
    ok "classifier imported"
}

import_batch() {
    local webcid
    webcid=$(compose_cid web)
    if [ -z "$webcid" ]; then
        err "web service is not running. Start with: docker compose up -d"
        exit 1
    fi
    log "Copying $(ls -1 "$STAGING_DIR"/*.gz 2> /dev/null | wc -l | tr -d ' ') manpages into container"
    docker compose exec -T web sh -lc 'rm -rf /tmp/es_batch && mkdir -p /tmp/es_batch'
    docker cp "$STAGING_DIR/." "$webcid:/tmp/es_batch"

    local flags="--log error"
    $OVERWRITE && flags+=" --overwrite"
    $DROP_DB && flags+=" --drop"

    log "Running manager import inside container"
    docker compose exec -T web bash -lc "PYTHONPATH=. python explainshell/manager.py $flags /tmp/es_batch" | sed 's/^/  /'

    ok "import completed"
}

main() {
    parse_args "$@"
    mkdir -p "$STAGING_DIR" "$(dirname "$PROCESSED_LOG")"
    : > "$MANIFEST"

    local max_label
    if [ "$MAX_CMDS" -eq 0 ]; then max_label="unlimited"; else max_label="$MAX_CMDS"; fi
    log "Discovering commands from PATH (scoped to max: $max_label)"
    # Bash 3 compatible array fill (macOS ships Bash 3)
    rows=()
    while IFS= read -r line; do
        rows+=("$line")
    done < <(discover_commands | choose_preferred_commands)
    local total=${#rows[@]}
    warn "found $total unique commands in PATH"

    local count=0
    for line in "${rows[@]}"; do
        # line: basename<TAB>bindir<TAB>fullpath
        local base bindir path
        base="${line%%\t*}"
        tmp="${line#*\t}"
        bindir="${tmp%%\t*}"
        path="${tmp#*\t}"
        if [ -n "$EXCLUDE_BASENAME_REGEX" ] && [[ $base =~ $EXCLUDE_BASENAME_REGEX ]]; then
            continue
        fi
        if ! mp=$(resolve_manpath "$base" "$SECTIONS" "$bindir"); then
            # Fallback: scan common man directories directly for section hints
            mp=""
            for d in \
                /usr/share/man/man1 \
                /usr/share/man/man8 \
                /usr/local/share/man/man1 \
                /usr/local/share/man/man8 \
                /opt/homebrew/share/man/man1 \
                /opt/homebrew/share/man/man8; do
                [ -d "$d" ] || continue
                cand=$(ls "$d"/"$base".* 2> /dev/null | head -n1 || true)
                if [ -n "$cand" ]; then
                    mp="$cand"
                    break
                fi
            done
            [ -n "$mp" ] || continue
        fi
        # choose the first path if multiple returned
        local first_mp
        first_mp=$(printf "%s\n" "$mp" | awk '{print $1}')
        mp="$first_mp"
        local section
        section=$(extract_section "$mp")
        local out="$STAGING_DIR/${base}.${section}.gz"
        if [ -f "$mp" ] && [[ $mp == *.gz ]]; then
            cp -f "$mp" "$out" 2> /dev/null || true
        else
            # fallback: gzip to staging
            if [ -f "$mp" ]; then
                gzip -c "$mp" > "$out" 2> /dev/null || true
            else
                # some mans print multiple paths separated by spaces; take first existing
                first=$(echo "$mp" | awk '{print $1}')
                if [ -f "$first" ]; then gzip -c "$first" > "$out"; else continue; fi
            fi
        fi
        echo -e "$base\t$section\t$out\t$mp" >> "$MANIFEST"
        count=$((count + 1))
        if [ "$MAX_CMDS" -gt 0 ] && [ "$count" -ge "$MAX_CMDS" ]; then break; fi
    done

    # Augment from MANPATH directories by scanning files directly (sections filter applied)
    if $AUGMENT_MANINDEX; then
        log "Augmenting from MANPATH directories for sections: $SECTIONS"
        IFS=':' read -r -a mpdirs <<< "${MANPATH:-$(manpath 2> /dev/null || true)}"
        for base_dir in "${mpdirs[@]}"; do
            [ -n "$base_dir" ] && [ -d "$base_dir" ] || continue
            IFS=',' read -r -a secs <<< "$SECTIONS"
            for s in "${secs[@]}"; do
                secdir="$base_dir/man$s"
                [ -d "$secdir" ] || continue
                # enumerate files like name.s or name.s.gz
                while IFS= read -r f; do
                    bname="${f##*/}"
                    name="${bname%%.*}"
                    # skip if already in manifest
                    if grep -q "^${name}\t${s}\t" "$MANIFEST" 2> /dev/null; then continue; fi
                    out="$STAGING_DIR/${name}.${s}.gz"
                    if [[ $f == *.gz ]]; then
                        cp -f "$f" "$out" 2> /dev/null || true
                    else
                        gzip -c "$f" > "$out" 2> /dev/null || true
                    fi
                    echo -e "$name\t$s\t$out\t$f" >> "$MANIFEST"
                done < <(ls -1 "$secdir" 2> /dev/null | sed "s|^|$secdir/|")
            done
        done
    fi

    warn "prepared $(wc -l < "$MANIFEST" | tr -d ' ') manpages in $STAGING_DIR"

    if $DRY_RUN; then
        ok "dry-run complete. sample:"
        head -n 10 "$MANIFEST" | sed 's/^/  /'
        echo "staging dir: $STAGING_DIR"
        exit 0
    fi

    if ! $YES; then
        read -r -p "Proceed to import into MongoDB (y/N)? " ans
        case "$ans" in
            [Yy]*) ;;
            *)
                warn "aborted by user"
                exit 0
                ;;
        esac
    fi

    ensure_classifier
    import_batch

    ok "Done"
}

main "$@"
