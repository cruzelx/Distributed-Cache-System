# Working notes

What broke, the exact error, what was tried, and what fixed it.

## Phase 0: reading the code

**Probe script died on macOS.**
- Error: `declare: -A: invalid option`, then `a1: unbound variable`.
- Cause: macOS ships bash 3.2, which has no associative arrays.
- Fix: plain variables. Scripts that run on the Mac must work in bash 3.2 or get
  their bash from Nix.

## Phase 1: Nix

**Starting the Linux builder.** It builds the packages that go inside the VMs. It
needs no sudo after the one-time setup, and must be running for Linux builds:
```bash
cd ~/.local/state/linux-builder
nix run 'github:NixOS/nixpkgs/nixos-26.11#darwin.linux-builder.run-builder'
```

**Vendor hashes.** The first build of each server fails on purpose with
`hash mismatch in fixed-output derivation`; the `got:` line is the value to put in
`nix/packages.nix`. This happens again whenever a `go.sum` changes.

**One Go test is skipped in the Nix build.** `TestHashRing_Performance` hashes 10
million keys twice, which is too heavy for the 3 GB builder VM. All the others run.

**Go version differs from the Dockerfiles.** They use Go 1.23; nixpkgs 26.11 builds
with Go 1.27.4.

**VM hostnames resolve to IPv6 first.** A two-VM trial showed
`64 bytes from b (2001:db8:1::2)`. Faults that only block IPv4 would leave the IPv6
path open and look like the store survived. To fix in Phase 2: turn IPv6 off in the
VMs, then prove a partition really blocks traffic before trusting any result.

## Things Claude got wrong

- Phase 0: wrote that probe script with bash 4 syntax and ran it without checking
  the version first. Its cleanup trap failed for the same reason and left five
  `aux` processes running, which were then stopped by PID.
- Phase 1: waited for the builder with `ssh-keyscan`, which only ever printed
  `write (localhost): Broken pipe`, so the wait ran to its limit although the VM was
  up. A real build through the builder worked first time. The cause of the broken
  pipe was not investigated.
