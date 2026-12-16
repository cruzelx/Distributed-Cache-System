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

## Phase 2: the cluster in VMs

**Run it:** `nix build .#checks.aarch64-darwin.cluster -L` (about 25 s once built;
add `--rebuild` to run it again when nothing has changed).

**IPv6, as feared in Phase 1.** The first run failed with
`'2001:' unexpectedly found in '2001:db8:1::5   STREAM master1`.
`networking.enableIPv6 = false` alone is not enough, because the test framework also
writes the IPv6 addresses into `/etc/hosts`; `nix/cluster.nix` clears those too.

**The NixOS firewall would have hidden every partition.** Jepsen cuts the network by
appending `iptables -A INPUT -s <ip> -j DROP`. The NixOS firewall's own chain sits
earlier in `INPUT` and accepts open ports first. Tried in a throwaway test with the
same drop rule on two servers:
```
firewall on:  curl exit 0   (request still answered)
firewall off: curl exit 28  (timed out, as a partition should)
```
Fix: the firewall is off on every node.

**`/state` does not prove the ring is right.** It lists health flags. So the test
also writes through each master and compares where the copies land with a ring worked
out separately in Python.

**The test was checked by breaking things.** Each change was made in a scratch copy,
and each made the test fail:

| Change | Failure |
|---|---|
| `LRU_CAPACITY` back to 128 | keys missing from their aux nodes (evicted) |
| `backup` removed from the nginx write pool | master1 served 50 of 100 writes |
| aux3 removed from master2's ring only | keys on the wrong aux nodes |
| aux1 started after master1 | `dynamically added aux node` in the master's log |

**For Phase 5.** nginx and Jepsen share the control machine, so a full
control/primary partition would also cut Jepsen's SSH connection to that node. The
nginx/primary fault has to block port 8000 only.

**Hypothesis, not reproduced.** master2 copies master1's aux list once, at startup. If
master1 has not finished its first health checks, the copy is incomplete and nothing
sends the rest later (`master/controller.go`: `initFromPrimary`, `handleAliveAuxServer`).
The test waits for master1's list to be complete before starting master2.

## Things Claude got wrong

- Phase 0: wrote that probe script with bash 4 syntax and ran it without checking
  the version first. Its cleanup trap failed for the same reason and left five
  `aux` processes running, which were then stopped by PID.
- Phase 1: waited for the builder with `ssh-keyscan`, which only ever printed
  `write (localhost): Broken pipe`, so the wait ran to its limit although the VM was
  up. A real build through the builder worked first time. The cause of the broken
  pipe was not investigated.
- Phase 2: wrote the firewall explanation as a comment in `nix/cluster.nix` before
  testing it. The throwaway test above was run afterwards and confirmed it.
