# Proc-Spawner: design notes (EXPERIMENTAL, included for now)

Working documents of the posix_spawn executor, written while it was designed with Claude (prefix `pspawn-`).
The newest describe the current state; older ones may use the former module names (table at the top of
`pspawn-spawner.md`: `ShellSpawn` is now `Proc::ShellSpawn`, the binding `PosixSpawn` is part of `Proc::Spawner`, …).

| File | What |
|---|---|
| `pspawn-spawner.md` | the current architecture: `Proc::Spawner`, `Proc::Spawner::Graph`, `Proc::ShellSpawn`; the rename; what is not done |
| `pspawn-known-issues.md` | open and fixed issues (X…, L…, E…) |
| `pspawn-design.md` | the executor's internals: posix_spawn, file actions, the event loop, which posix_spawn features are used |
| `pspawn-graph.md` | the spawn-graph notation, its pictures, hand-written graphs (`t/sgraph/`) |
| `pspawn-extensions.md` | the extension points (handlers named by sub names, `%KIND`, `%CMD`) and decisions D1–D3, E1–E5 |
| `perl-signals-findings.md` | Perl's signal model and its defects, met while writing the event loop; candidate Perl bug reports |
| `pspawn-run-shortcomings.md` | why the earlier executor (Run) was replaced |
| `pspawn-upstream-reports.md` | reports to the parser session (`Proc::ShellSubset::Large`) |
| `checklists/*.html` | the decision pages ("Child Exit Wake-up", "Run Graph API", "Spawn Graph Notation"): their items and Claude's answers. Self-contained HTML, but the marks and notes lived in the published page's database, so here they show empty. |
