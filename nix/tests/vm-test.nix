{ self }:
{
  name = "kaneo-vm-test";

  nodes.machine =
    { ... }:
    {
      imports = [
        self.nixosModules.default
        ./kaneo-config.nix
      ];

      virtualisation = {
        memorySize = 3072;
        diskSize = 8192;
        graphics = false;
      };
      swapDevices = [
        {
          device = "/var/swapfile";
          size = 2048;
        }
      ];
    };

  testScript = ''
    import json

    base = "http://localhost:8080"

    def wait_health(url, timeout=120):
        machine.wait_until_succeeds(
            f"curl -fsS {url} | grep -q '\"status\":\"ok\"'", timeout=timeout
        )

    def assert_spa():
        # Assert in Python: `curl | grep -q` can hit a SIGPIPE race (exit 23).
        spa = machine.succeed(f"curl -fsS {base}/")
        assert "<!doctype html>" in spa.lower(), f"SPA not served: {spa[:200]}"

    machine.start()

    machine.wait_for_unit("kaneo-api.service", timeout=600)
    wait_health("http://127.0.0.1:1337/api/health", timeout=300)

    unit_env = machine.succeed("systemctl cat kaneo-api.service")
    assert "DATABASE_URL=" in unit_env, "DATABASE_URL missing from kaneo-api unit"
    assert "AUTH_SECRET=" in unit_env, "AUTH_SECRET missing from kaneo-api unit"

    mcp_desc = machine.succeed(f"curl -fsS {base}/mcp-oauth-authorization.json")
    assert "localhost:8080" in mcp_desc, f"web substitution missing public URI: {mcp_desc}"

    # API must bind loopback only.
    lan_ip = machine.succeed("hostname -I | tr ' ' '\\n' | grep -v '^127\\.' | head -n1").strip()
    assert lan_ip, "no non-loopback address found"
    machine.fail(f"curl -fsS --max-time 5 http://{lan_ip}:1337/api/health")

    db_owner = machine.succeed(
      "sudo -u postgres psql -tAc \"SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname='kaneo'\""
    ).strip()
    assert db_owner == "kaneo", f"database kaneo owned by {db_owner}, expected kaneo"

    tables = machine.succeed(
      "sudo -u postgres psql -d kaneo -tAc \"SELECT string_agg(table_name, ' ') FROM information_schema.tables WHERE table_schema='public'\""
    )
    for expected in ["user", "session", "workspace", "task"]:
        assert expected in tables, f"expected table {expected} in\n{tables}"

    status = json.loads(machine.wait_until_succeeds(
      f"curl -fsS {base}/api/instance/status", timeout=120
    ))
    assert status["hasUsers"] is False, f"instance status: {status}"

    wait_health(f"{base}/api/health", timeout=60)
    assert_spa()

    headers = machine.succeed(f"curl -fsSI {base}/api/health")
    for name in ["X-Content-Type-Options", "X-Frame-Options", "X-XSS-Protection", "Referrer-Policy"]:
        assert sum(1 for line in headers.splitlines() if line.lower().startswith(name.lower())) == 1, (
            f"{name} headers: {headers}"
        )

    signup = json.loads(machine.succeed(
      f"curl -s -X POST {base}/api/auth/sign-up/email "
      "-H 'Content-Type: application/json' -c /tmp/kaneo-jar "
      "-d '{\"name\":\"Admin\",\"email\":\"admin@nixos.test\",\"password\":\"Correct-Horse-42-Battery!!\"}'"
    ))
    assert signup.get("user", {}).get("id"), f"sign-up returned: {signup}"
    status = json.loads(machine.succeed(f"curl -fsS {base}/api/instance/status"))
    assert status["hasUsers"] is True, f"instance status after signup: {status}"

    # --max-time lets curl exit after the 101 upgrade while the socket idles.
    ws_status = machine.execute(
      "curl -s -o /dev/null -w '%{http_code}' --max-time 10 --http1.1 "
      f"-b /tmp/kaneo-jar -H 'Origin: {base}' "
      "-H 'Upgrade: websocket' -H 'Connection: Upgrade' "
      "-H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' -H 'Sec-WebSocket-Version: 13' "
      f"{base}/api/ws/user"
    )[1].strip()
    assert ws_status == "101", f"/api/ws/user returned {ws_status}, expected 101"

    machine.succeed("systemctl restart kaneo-api.service")
    machine.wait_for_unit("kaneo-api.service", timeout=300)
    wait_health("http://127.0.0.1:1337/api/health", timeout=120)
    assert_spa()
  '';
}
