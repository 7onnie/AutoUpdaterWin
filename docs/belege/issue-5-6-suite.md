# Belege Issue #5 / #6 (bin/suite.sh Abschnitt 4)

## Ohne Fix (Originalskript aus 6a36e9e, neue Suite) -> SUITE ROT
```
   336:    branches: [ main ]
   529:    git push origin main
FAIL: #5: Branch 'main' ist im Migrationsskript hart verdrahtet (push/workflow)
FAIL: #5: MIGRATION_BRANCH-Variable mit Default main fehlt
FAIL: #5: Branch wird bei git init nicht festgelegt
FAIL: #5: push auf $MIGRATION_BRANCH mit exit 1 bei Fehler fehlt
FAIL: #5: keine Pruefung, ob der Branch existiert
FAIL: #5: Branchname wird nicht validiert
FAIL: #6: Formatcheck fuer die Version fehlt
FAIL: #6: log_*-Funktion schreibt nach stdout statt stderr
FAIL: #6: 'local version=$(...)' maskiert den Exitcode
FAIL: #6: Versionsermittlung ohne '|| exit 1'
FAIL: gh release create: Fehler wird per '|| log_warn' verschluckt
SUITE ROT
```

## Mit Fix -> SUITE GRUEN (12 neue ok-Zeilen, 17 insgesamt, 0 FAIL)

## Einzelmutanten auf dem Fix (je ROT, danach Original wiederhergestellt -> GRUEN)
| Mutant | faengt |
|---|---|
| `git push origin "$MIGRATION_BRANCH"` -> `git push origin main` | "#5: Branch 'main' ist ... hart verdrahtet", "#5: push auf $MIGRATION_BRANCH ..." |
| Formatregex `^[0-9]+\.[0-9]+\.[0-9]+$` -> `^.+$` | "#6: Formatcheck fuer die Version fehlt" |
| `log_info` ohne `>&2` | "#6: log_*-Funktion schreibt nach stdout statt stderr" |
| `exit 1` nach Versionsformat-Fehler -> `true` | "Fehlerpfad (log_error) ohne exit 1" |
