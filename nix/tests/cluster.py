import datetime as dt
import json
import zlib

AUX_PORTS = {"aux1": 3001, "aux2": 3002, "aux3": 3003}
AUX_SERVERS = [f"{name}:{port}" for name, port in AUX_PORTS.items()]
MASTERS = ["master1:8000", "master2:8000"]
NGINX = "localhost:3000"
KEYS = 100
HALF_MINUTE = dt.timedelta(seconds=30)
auxes = [aux1, aux2, aux3]


def get_json(url: str):
    return json.loads(control.succeed(f"curl -fsS http://{url}"))


def put_keys(server: str, prefix: str, value: str) -> None:
    """Write prefix-1 .. prefix-KEYS. Any failed write fails the test."""
    control.succeed(
        f"for i in $(seq {KEYS}); do "
        f'curl -fsS --json \'{{"key":"{prefix}-\'$i\'","value":"{value}-\'$i\'"}}\' '
        f"http://{server}/data; done"
    )


def read_keys(server: str, prefix: str) -> dict[str, str]:
    """Read prefix-1 .. prefix-KEYS. Any missing key fails the test."""
    out = control.succeed(
        f"curl -fsS --fail-early 'http://{server}/data/{prefix}-[1-{KEYS}]'"
    )
    rows = [json.loads(line) for line in out.splitlines()]
    return {row["key"]: row["value"] for row in rows}


def expected(prefix: str, value: str) -> dict[str, str]:
    return {f"{prefix}-{i}": f"{value}-{i}" for i in range(1, KEYS + 1)}


def requests_served(master: str, method: str) -> int:
    metrics = control.succeed(f"curl -fsS http://{master}/metrics")
    wanted = f'master_request_total{{method="{method}"}} '
    for line in metrics.splitlines():
        if line.startswith(wanted):
            return int(float(line.removeprefix(wanted)))
    return 0


# The hash ring, worked out here independently of the Go code in hashRing.go.
RING = sorted(
    (zlib.crc32(f"{node}:{i}".encode()), node) for node in AUX_SERVERS for i in range(150)
)


def owners(key: str) -> set[str]:
    """The two aux nodes that should hold key when all three are in the ring."""
    point = zlib.crc32(key.encode())
    clockwise = [n for h, n in RING if h >= point] + [n for h, n in RING if h < point]
    first = clockwise[0]
    second = next(node for node in clockwise if node != first)
    return {first, second}


def check_placement(prefix: str, value: str) -> None:
    """Every key is on its two owners, with the right value, and nowhere else."""
    stored = {node: get_json(f"{node}/mappings") for node in AUX_SERVERS}
    for key, want in expected(prefix, value).items():
        holders = {node for node in AUX_SERVERS if key in stored[node]}
        t.assertEqual(holders, owners(key), f"{key} is on the wrong aux nodes")
        for node in holders:
            t.assertEqual(stored[node][key], want, f"{key} on {node}")


start_all()
for machine in machines:
    machine.wait_for_unit("multi-user.target")

with subtest("Nodes talk over IPv4 only and nothing filters their traffic"):
    for machine in machines:
        hosts = machine.succeed("getent ahosts master1 aux1 control")
        t.assertNotIn("2001:", hosts)
        machine.fail("ip -6 addr show | grep inet6")
        machine.fail("systemctl is-active firewall.service")

with subtest("The aux nodes start, then master1, then master2"):
    for aux in auxes:
        aux.succeed("systemctl start kv-auxiliary")
        aux.wait_for_open_port(AUX_PORTS[aux.name])
    all_alive = {server: True for server in AUX_SERVERS}

    master1.succeed("systemctl start kv-master")
    master1.wait_for_open_port(8000)
    # master2 copies master1's list once, so the list has to be complete first.
    retry(lambda _: get_json("master1:8000/state") == all_alive, timeout=HALF_MINUTE)

    master2.succeed("systemctl start kv-master")
    master2.wait_for_open_port(8000)
    retry(lambda _: get_json("master2:8000/state") == all_alive, timeout=HALF_MINUTE)
    for master in MASTERS:
        print(master, get_json(f"{master}/role"), get_json(f"{master}/state"))

with subtest("master1 is primary and master2 is standby"):
    t.assertEqual(get_json("master1:8000/role"), {"role": "primary"})
    t.assertEqual(get_json("master2:8000/role"), {"role": "standby"})

with subtest("nginx sends writes to the primary and spreads reads over both"):
    control.wait_for_open_port(3000)
    put_keys(NGINX, "nginx", "first")
    t.assertEqual(requests_served("master1:8000", "POST"), KEYS)
    t.assertEqual(requests_served("master2:8000", "POST"), 0)
    t.assertEqual(read_keys(NGINX, "nginx"), expected("nginx", "first"))
    reads = {master: requests_served(master, "GET") for master in MASTERS}
    print("reads served:", reads)
    t.assertEqual(sum(reads.values()), KEYS)
    for master in MASTERS:
        t.assertGreater(reads[master], 0, f"{master} served no reads")

with subtest("Both masters place keys on the same two of the three aux nodes"):
    # /state only lists health flags. Writing through each master shows its ring.
    put_keys("master1:8000", "m1", "first")
    put_keys("master2:8000", "m2", "first")
    for prefix in ["nginx", "m1", "m2"]:
        check_placement(prefix, "first")
        for master in MASTERS:
            t.assertEqual(read_keys(master, prefix), expected(prefix, "first"))
    for node in AUX_SERVERS:
        print(node, "holds", len(get_json(f"{node}/mappings")), "keys")

with subtest("Overwrites and deletes reach both copies"):
    put_keys(NGINX, "nginx", "second")
    check_placement("nginx", "second")
    control.succeed(f"curl -fsS -X DELETE 'http://{NGINX}/data/nginx-[1-{KEYS}]'")
    for node in AUX_SERVERS:
        left = [k for k in get_json(f"{node}/mappings") if k.startswith("nginx-")]
        t.assertEqual(left, [], f"deleted keys still on {node}")
    for master in MASTERS:
        code = control.succeed(
            f"curl -s -o /dev/null -w '%{{http_code}}' http://{master}/data/nginx-1"
        )
        t.assertEqual(code, "404")

with subtest("The aux nodes save their data under /data"):
    for aux in auxes:
        aux.wait_for_file(f"/data/{aux.name}-data.dat")

with subtest("No aux node joined the ring twice"):
    # A late aux node is added twice, which corrupts the ring when it leaves.
    for master in [master1, master2]:
        master.fail("journalctl -u kv-master | grep 'dynamically added aux node'")
