# Correctness properties

Agreed on 2026-12-16, before any test code was written, and frozen. If a run
violates one of these, first rule out a harness bug, then record the finding.
The property does not change.

## How client results are recorded

| Result | Recorded as |
|---|---|
| Write or delete: timeout, 5xx, dropped connection | `:info` (may or may not have happened) |
| Delete: 404 | `:info` (the master also turns replica timeouts into 404) |
| Write or delete: connection refused, or 400 | `:fail` (definitely did not happen) |
| Read: any error | `:fail` (reads change nothing) |
| Read: 404 | key absent; counted separately while a fault is active |

## Properties

**P1. No invented values.** A read never returns a value that nobody wrote, or
one whose write was recorded as `:fail`.

**P2. Reads are fresh, with one writer per key.** A read returns the last
acknowledged value, or one from a write that is concurrent or `:info`. This
decides pass or fail for fault-free runs and for the final reads after healing.
Stale reads while a fault is active are counted and reported, but do not fail the
run, because the README documents them as possible.

**P3. Acknowledged writes survive the loss of one aux.** One aux is down at a
time, and the cluster settles before the next fault. After healing, a 404 on an
acknowledged key and an older acknowledged value both count as loss.

**P4. The cluster converges after healing and settling.** For single-writer keys,
the two aux nodes that currently own a key hold the same value, both masters give
the same answers, and exactly one master is primary. Stale copies on nodes that do
not own the key are reported separately.

**P5. Linearizability per key.** Knossos register with several writers. Reported
only; it never decides pass or fail. Violations are expected even without faults.

**P6. TTLs are honoured (TTL workload only).** Timed on the control node, whose
clock is never changed. A key is readable until its TTL has passed since the write
was sent, and gone once its TTL plus 1 second has passed since the write was
acknowledged.

## Starting order

aux nodes, then master1, then master2, matching `depends_on` in
`docker-compose.yml`. Starting an aux after the primary is its own scenario.
