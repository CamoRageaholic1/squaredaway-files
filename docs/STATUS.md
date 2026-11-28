# Status board

One line per landed step: `YYYY-MM-DD HH:MM  <pane>  <what landed>  <next or blocked>`

2026-11-27 23:xx  chief  scaffold, API.swift contract, build.sh, briefs  panes launching
2026-11-27 23:07  opus  scripts/test.sh works: ./scripts/test.sh [Tests/<dir>] [-- --filter X]; builds ArborCore -enable-testing, one runner binary per test dir  next: scanner
2026-11-27 23:17  grok  README.md and CONTRIBUTING.md  next: rules, privacy, permissions, keyboard
2026-11-27 23:20  grok  RULES PRIVACY PERMISSIONS KEYBOARD  JSON shape measured on Swift 6.4.2: unlabeled payloads use _0, moveToTrash is {}. Date/seq/name/ext tokens and nameRegex match semantics are not in API.swift, so not guessed. RuleSet has no version field. next: GitHub templates, SECURITY, CHANGELOG
2026-11-27 23:22  astra  adversarial safety suite written: mutation races, undo, crash subprocess, scanner/packages, rule import, tags/xattrs  compiling now; engine tests explicitly disabled until ArborEngine.live lands; no Sources edits
2026-11-27 23:24  grok  issue forms, PR checklist, .github/SECURITY.md, CHANGELOG.md; keyboard doc checked against the app  placeholder: <security-contact> (Friday, ask David). SQLite filename not in the API. Docs quote the contract path list; the mock also blocks /sbin and the inside of the system paths. Mock import assigns a new rule-set id; not documented as a promise. bundle.sh not in the tree. Done.
2026-11-27 23:24  astra  AS-001 HIGH reproduced: Paths.canonicalFolder collapses symlink/.. before realpath, returns granted root instead of actual outside path; see docs/SAFETY_AUDIT.md  Friday route to Opus; no source edits; live engine still absent
2026-11-27 23:25  astra  56 safety test declarations compile; path subset 3 pass/2 fail confirms AS-001 protected-path misclassification; 50 live-engine tests gated  UNCOMMITTED: sandbox blocks .git/index.lock; Friday commit Tests/ArborCoreSafetyTests + docs/SAFETY_AUDIT.md; waiting for live engine
2026-11-27 23:25  grok  README run steps now use scripts/bundle.sh  the 23:24 note that bundle.sh was missing is stale. Checkout still applies through the in-memory engine.
2026-11-27 23:26  grok  README states the checkout browses real folders and does not apply to them yet  docs pass complete. Placeholder still <security-contact>.
