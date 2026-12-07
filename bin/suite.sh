#!/bin/sh
# Statische Pruefung (Linux, ohne Windows/bats/wine) fuer Issue #2:
#  1. Jedes `call :X` hat ein Label `:X` in DERSELBEN Datei.
#  2. Der Bootstrap ruft die Engine mit einem Label auf (call "<engine>" :X),
#     und die Engine bietet :X als Einsprungpunkt an (Label + Dispatch `goto %~1`).
# rc=0 gruen, sonst rc=1.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BOOT="$ROOT/bootstrap/bootstrap_minimal.cmd"
ENGINE="$ROOT/lib/auto_update_engine.cmd"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
ok() { echo "ok:   $*"; }

# --- 1. call :X <-> Label :X je Datei (Bootstrap + Engine) ---
for f in "$BOOT" "$ENGINE"; do
    name=${f#"$ROOT"/}
    [ -f "$f" ] || { fail "$name fehlt"; continue; }
    labels=$(grep -oE '^[[:space:]]*:[A-Za-z_][A-Za-z0-9_]*' "$f" | tr -d ' \t\r' | sort -u)
    calls=$(grep -oiE 'call[[:space:]]+:[A-Za-z_][A-Za-z0-9_]*' "$f" | sed -E 's/^[Cc][Aa][Ll][Ll][[:space:]]+//' | sort -u)
    bad=0
    for c in $calls; do
        if ! printf '%s\n' "$labels" | grep -qxF "$c"; then
            fail "$name: 'call $c' ohne Label $c in derselben Datei"
            bad=1
        fi
    done
    [ "$bad" -eq 0 ] && ok "$name: alle call :X haben ein lokales Label"
done

# --- 2. Bootstrap -> Engine-Einsprung ---
[ -f "$BOOT" ] && [ -f "$ENGINE" ] || { echo "SUITE ROT"; exit 1; }
entries=$(grep -oiE 'call[[:space:]]+"[^"]*"[[:space:]]+:[A-Za-z_][A-Za-z0-9_]*' "$BOOT" | grep -oE ':[A-Za-z_][A-Za-z0-9_]*$' | sort -u)
if [ -z "$entries" ]; then
    fail "Bootstrap ruft die Engine nirgends mit Label-Argument auf (call \"<engine>\" :Funktion)"
else
    elabels=$(grep -oE '^[[:space:]]*:[A-Za-z_][A-Za-z0-9_]*' "$ENGINE" | tr -d ' \t\r' | sort -u)
    for e in $entries; do
        if printf '%s\n' "$elabels" | grep -qxF "$e"; then
            ok "Engine bietet Einsprung $e"
        else
            fail "Bootstrap ruft Engine-Funktion $e, Engine hat kein Label $e"
        fi
    done
fi

# Dispatch muss VOR dem ersten Label stehen und darf nicht sofort zurueckkehren
first_label=$(grep -nE '^[[:space:]]*:[A-Za-z_]' "$ENGINE" | head -1 | cut -d: -f1)
disp=$(grep -nE '^[[:space:]]*goto[[:space:]]+%~?1[[:space:]]*$' "$ENGINE" | head -1 | cut -d: -f1)
if [ -z "$disp" ]; then
    fail "Engine hat keinen Dispatch (goto %~1)"
elif [ -n "$first_label" ] && [ "$disp" -ge "$first_label" ]; then
    fail "Engine-Dispatch (Zeile $disp) steht nicht vor dem ersten Label (Zeile $first_label)"
else
    ok "Engine-Dispatch goto %~1 in Zeile $disp vor erstem Label (Zeile $first_label)"
fi
# Vor dem Dispatch darf kein nacktes 'goto :eof' stehen
if [ -n "$disp" ] && head -n "$((disp - 1))" "$ENGINE" | grep -qE '^[[:space:]]*goto[[:space:]]+:eof[[:space:]]*$'; then
    fail "Engine kehrt vor dem Dispatch per 'goto :eof' zurueck"
fi

# --- 3. Issues #3/#4: statische Batch-Fallen in allen .cmd/.bat ---
#  (a) %ERRORLEVEL% innerhalb eines Klammerblocks wird beim Parsen des ganzen
#      Blocks expandiert (also VOR dem Befehl) -> `if errorlevel` / `exit /b` nutzen.
#  (b) `for /f ... in (datei)` ohne usebackq + Quotes scheitert bei Leerzeichen im Pfad.
#      (Kommando-Eingaben in '...' sind keine Datei und werden nicht geprueft.)
SCAN='
function report(msg) { printf "FAIL: %s:%d: %s\n   %s\n", FILENAME, FNR, msg, raw; bad = 1 }
FNR == 1 { depth = 0 }
{
    raw = $0; sub(/\r$/, "", raw)
    t = raw; sub(/^[ \t]+/, "", t)
    lt = tolower(t)
    if (lt ~ /^(rem|::)([ \t]|$)/) next
    if (depth > 0 && lt ~ /%errorlevel%/) report("%ERRORLEVEL% innerhalb eines Klammerblocks (Tiefe " depth ")")
    if (match(lt, /^for[ \t]+\/f[ \t]/)) {
        p = index(lt, " in (")
        if (p > 0) {
            arg = substr(t, p + 5); sub(/^[ \t]+/, "", arg)
            opts = substr(lt, 1, p)
            if (substr(arg, 1, 1) != "\047" && (opts !~ /usebackq/ || substr(arg, 1, 1) != "\"")) \
                report("for /f liest Datei ohne usebackq bzw. ohne Quotes")
        }
    }
    s = raw; gsub(/\^[()]/, "", s); gsub(/"[^"]*"/, "", s)
    o = gsub(/\(/, "(", s); c = gsub(/\)/, ")", s)
    depth += o - c; if (depth < 0) depth = 0
}
END { exit bad }'
SCANNED=$(find "$ROOT" -path "$ROOT/.git" -prune -o \( -name '*.cmd' -o -name '*.bat' \) -type f -print | sort)
[ -n "$SCANNED" ] || fail "keine .cmd/.bat-Dateien gefunden"
# shellcheck disable=SC2086
if out=$(awk "$SCAN" $SCANNED 2>&1); then
    ok "kein %ERRORLEVEL% in Klammerbloecken, kein for /f ohne usebackq"
else
    printf '%s\n' "$out" | sed "s#$ROOT/##"
    fail "statische Batch-Pruefung (#3/#4) hat Treffer"
fi

# --- 4. Issues #5/#6: Migrationsskript (tools/migrate_script_to_repo.sh) ---
MIG="$ROOT/tools/migrate_script_to_repo.sh"
if [ ! -f "$MIG" ]; then
    fail "tools/migrate_script_to_repo.sh fehlt"
else
    # (a) #5: Branch nicht hart verdrahtet
    if grep -nE 'git[[:space:]]+push[[:space:]]+origin[[:space:]]+main|branches:[[:space:]]*\[[[:space:]]*main' "$MIG" >/dev/null; then
        grep -nE 'git[[:space:]]+push[[:space:]]+origin[[:space:]]+main|branches:[[:space:]]*\[[[:space:]]*main' "$MIG" | sed 's/^/   /'
        fail "#5: Branch 'main' ist im Migrationsskript hart verdrahtet (push/workflow)"
    else
        ok "#5: kein hart verdrahtetes 'push origin main' / 'branches: [ main ]'"
    fi
    grep -qE '^MIGRATION_BRANCH="\$\{MIGRATION_BRANCH:-main\}"' "$MIG" \
        && ok "#5: MIGRATION_BRANCH mit Default main, ueberschreibbar" \
        || fail "#5: MIGRATION_BRANCH-Variable mit Default main fehlt"
    grep -qE 'git[[:space:]]+symbolic-ref[[:space:]]+HEAD[[:space:]]+"refs/heads/\$MIGRATION_BRANCH"|git[[:space:]]+init[[:space:]]+(-q[[:space:]]+)?-b[[:space:]]+"\$MIGRATION_BRANCH"' "$MIG" \
        && ok "#5: git init legt den Branch ausdruecklich fest" \
        || fail "#5: Branch wird bei git init nicht festgelegt"
    grep -qE 'git[[:space:]]+push[[:space:]]+origin[[:space:]]+"\$MIGRATION_BRANCH"[[:space:]]*\|\|[[:space:]]*\{[^}]*exit 1' "$MIG" \
        && ok "#5: push auf \$MIGRATION_BRANCH, Fehler -> exit 1" \
        || fail "#5: push auf \$MIGRATION_BRANCH mit exit 1 bei Fehler fehlt"
    grep -qE 'rev-parse --verify.*refs/heads/\$MIGRATION_BRANCH' "$MIG" \
        && ok "#5: Existenz des Branches wird vor dem Push geprueft" \
        || fail "#5: keine Pruefung, ob der Branch existiert"
    grep -qE 'git check-ref-format --branch "\$MIGRATION_BRANCH"' "$MIG" \
        && ok "#5: Branchname wird validiert" \
        || fail "#5: Branchname wird nicht validiert"

    # (b) #6: Versionserfassung mit Formatcheck, Logs nicht auf stdout
    grep -qE '\^\[0-9\]\+\\\.\[0-9\]\+\\\.\[0-9\]\+\$' "$MIG" \
        && ok "#6: Formatcheck ^N.N.N\$ in der Versionserfassung" \
        || fail "#6: Formatcheck fuer die Version fehlt"
    logbad=$(awk '/^log_(info|success|warn|error)\(\)/ { inlog = 1; next } inlog && /echo/ { if ($0 !~ />&2[[:space:]]*$/) print FNR ": " $0; inlog = 0 }' "$MIG")
    if [ -n "$logbad" ]; then
        printf '   %s\n' "$logbad"
        fail "#6: log_*-Funktion schreibt nach stdout statt stderr"
    else
        ok "#6: alle log_*-Funktionen schreiben nach stderr"
    fi
    if grep -nE 'local[[:space:]]+version=\$\(' "$MIG" >/dev/null; then
        fail "#6: 'local version=\$(...)' maskiert den Exitcode"
    else
        ok "#6: kein 'local version=\$(...)'"
    fi
    grep -qE 'version=\$\(extract_version_windows[^)]*\)[[:space:]]*\|\|[[:space:]]*exit 1' "$MIG" \
        && ok "#6: Versionsfehler -> exit 1 (fail-closed)" \
        || fail "#6: Versionsermittlung ohne '|| exit 1'"

    # (c) Fehlerpfade: jedes log_error endet innerhalb von 2 Zeilen in exit 1
    #     (ausser in log_error selbst und in Funktionen mit return).
    errbad=$(awk '
        /^log_error\(\)/ { skip = 1 }
        skip { if ($0 ~ /^}/) skip = 0; next }
        /log_error/ { pend = FNR; line = $0; if ($0 ~ /exit 1/) pend = 0; next }
        pend && /exit 1/ { pend = 0; next }
        pend && FNR - pend > 2 { print pend ": " line; pend = 0 }
        END { if (pend) print pend ": " line }' "$MIG")
    if [ -n "$errbad" ]; then
        printf '   %s\n' "$errbad"
        fail "Fehlerpfad (log_error) ohne exit 1"
    else
        ok "jedes log_error im Migrationspfad endet in exit 1"
    fi
    grep -nE 'release create' "$MIG" >/dev/null && ! grep -qE '\|\|[[:space:]]*log_warn' "$MIG" \
        && ok "Release-Fehler wird nicht mehr per log_warn verschluckt" \
        || fail "gh release create: Fehler wird per '|| log_warn' verschluckt"
fi

if [ "$FAIL" -eq 0 ]; then echo "SUITE GRUEN"; exit 0; fi
echo "SUITE ROT"; exit 1
