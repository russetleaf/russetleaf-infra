## Summary

<!-- What the change does and why, in a few sentences. -->

## Links

- **Issue:** <!-- "Closes #<number>" for this repo's issue, or the link to the russetleaf-docs issue; "none" if there is none -->
- **Spec:** <!-- the link to docs/specs/phase-1/<step>-<name>.md in russetleaf-docs; "none" if the change has no spec -->

## Change

For a production change ([ADR 1063](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1063-change-management/)); for any other change, replace this paragraph and the list with only the one line "Not a production change", with nothing else in the section, and give the reasons in **Summary**; any other text here counts as a production change, which only the operator merges.

- **Type:** <!-- standard (name the catalog entry), normal or emergency (link the incident thread) -->
- **Risk:** <!-- low, medium or high, and why; high: can take the site down or lose data, changes a security control, touches Talos, etcd, Cilium, Argo CD, storage or the databases, or cannot be undone -->
- **Impact:** <!-- what could break, and the effect on security and privacy -->
- **Tested:** <!-- the required checks; for medium and high risk, also the staging run or the local Talos-in-Docker or kind rehearsal -->
- **Rollback:** <!-- how it is undone and about how long that takes; for a change that cannot be undone, the backup or snapshot taken first -->
- **Window:** <!-- high risk: the maintenance window, in New York time; otherwise "when merged" -->
- **Verified:** <!-- after the merge, add a comment saying what showed the change worked, or that it was rolled back -->

## Checklist

Tick each item, or leave it empty and say why under it.

- [ ] **Docs updated, or not needed:** this repo's `docs/` for what belongs with its code, and `russetleaf-docs` for the plans, ADRs, setup guides and runbooks; the `russetleaf-docs` pull request linked here
- [ ] **Decisions recorded,** or none made: in the plan's [decision log](https://docs.russetleaf.dev/phase-1-russetleaf-dev/plan/#decision-log), and significant ones as ADRs
- [ ] **Deferred work recorded,** or none: in the phase's [improvements list](https://docs.russetleaf.dev/phase-1-russetleaf-dev/improvements/)
- [ ] **Checks pass locally:** `pre-commit run --all-files` and markdownlint
