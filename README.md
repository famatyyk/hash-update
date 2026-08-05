# Hash.Update

Własny, odizolowany moduł ekosystemu **Hash** — bezpieczny auto-updater.
Kod napisany samodzielnie — brak zależności od firm trzecich.

## Co robi
- Pobiera/zasadza **manifest** (lista plików + SHA256 + wersja + SourceUrl).
- **Weryfikuje hash każdego pliku PRZED** podmianą.
- W trybie `-Apply`: backup obecnych, pobranie nowych, **ponowna weryfikacja po**,
  rollback z backupu przy niezgodności.
- Nie uruchamia pobranych plików bez weryfikacji.

## Użycie
```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File hash_update.ps1 -VerifyOnly
pwsh -NoProfile -ExecutionPolicy Bypass -File hash_update.ps1 -Apply
pwsh -NoProfile -ExecutionPolicy Bypass -File hash_update.ps1 -ManifestUrl https://.../manifest.json -Apply
```

## CI
```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File ci_check.ps1
```

## Status (SOUL: Polyrepo)
Gotowe (PS1); Apply E2E + podpisy cyfrowe — w tym tygodniu (Śr).

## Scope
Brak auto-exec nieznanego kodu. Backup + rollback to standard.
