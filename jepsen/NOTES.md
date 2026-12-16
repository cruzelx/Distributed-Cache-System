# Working notes

What broke, the exact error, what was tried, and what fixed it.

## Phase 0: reading the code

**Probe script died on macOS.**
- Error: `declare: -A: invalid option`, then `a1: unbound variable`.
- Cause: macOS ships bash 3.2, which has no associative arrays.
- Fix: plain variables. Scripts that run on the Mac must work in bash 3.2 or get
  their bash from Nix.

## Things Claude got wrong

- Phase 0: wrote that probe script with bash 4 syntax and ran it without checking
  the version first. Its cleanup trap failed for the same reason and left five
  `aux` processes running, which were then stopped by PID.
