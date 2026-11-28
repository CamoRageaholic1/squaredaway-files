# API change requests

Append a request here if you need `Sources/ArborCore/API.swift` changed. Format:

```
## <date> <pane>: <short title>
What / why / proposed signature.
Chief's answer: (filled in by Friday)
```

(none yet)

## 2026-11-27 chief: new test directory for the security reviewer
`Tests/ArborSecurityTests/` now exists (owner: mythos). Opus: please add an `ArborSecurityTests` test target to `Package.swift` next time you touch it, and make sure `scripts/test.sh` with no arguments runs it too. No API change.
