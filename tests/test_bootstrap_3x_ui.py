import json
import subprocess
import tempfile
import sqlite3
import textwrap
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "scripts" / "vps" / "bootstrap_3x_ui.sh"


class Bootstrap3XUITest(unittest.TestCase):
    def write_env(self) -> Path:
        tmpdir = Path(tempfile.mkdtemp(prefix="bootstrap-3x-ui-"))
        env_file = tmpdir / "bootstrap.env"
        env_file.write_text(
            textwrap.dedent(
                """
                SERVER_HOST=racknerd.example.com
                SSH_PUBLIC_KEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMockKeyForTestingOnly user@example"
                PANEL_USERNAME=admin
                PANEL_PASSWORD=strong-password
                PANEL_PORT=22829
                PANEL_BASE_PATH=/panel-secret/
                PANEL_LISTEN_IP=127.0.0.1
                REALITY_DEST=www.microsoft.com:443
                REALITY_SERVER_NAME=www.microsoft.com
                CLIENT_FINGERPRINT=chrome
                MAIN_REMARK=main-443
                MAIN_PORT=443
                MAIN_UUID=11111111-1111-1111-1111-111111111111
                MAIN_EMAIL=main-443
                MAIN_FLOW=xtls-rprx-vision
                ENABLE_XHTTP=true
                XHTTP_REMARK=xhttp-3443
                XHTTP_PORT=3443
                XHTTP_UUID=22222222-2222-2222-2222-222222222222
                XHTTP_EMAIL=xhttp-3443
                XHTTP_PATH=/xhttp443
                REALITY_PRIVATE_KEY=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
                REALITY_PUBLIC_KEY=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB
                REALITY_SHORT_ID=0123456789abcdef
                """
            ).strip()
            + "\n",
            encoding="utf-8",
        )
        return env_file

    def test_render_outputs_expected_manifest(self) -> None:
        env_file = self.write_env()
        result = subprocess.run(
            ["bash", str(SCRIPT), "render", str(env_file)],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

        payload = json.loads(result.stdout)
        self.assertEqual(payload["panel"]["listen_ip"], "127.0.0.1")
        self.assertEqual(payload["ufw_allow_tcp"], [22, 443, 3443])
        self.assertEqual(payload["ufw_allow_udp"], [])

        self.assertEqual(len(payload["inbounds"]), 2)
        main = payload["inbounds"][0]
        xhttp = payload["inbounds"][1]

        self.assertEqual(main["remark"], "main-443")
        self.assertEqual(main["port"], 443)
        self.assertEqual(main["stream_settings"]["network"], "tcp")
        self.assertEqual(main["stream_settings"]["security"], "reality")
        self.assertEqual(
            main["settings"]["clients"][0]["flow"], "xtls-rprx-vision"
        )

        self.assertEqual(xhttp["remark"], "xhttp-3443")
        self.assertEqual(xhttp["port"], 3443)
        self.assertEqual(xhttp["stream_settings"]["network"], "xhttp")
        self.assertEqual(xhttp["stream_settings"]["xhttpSettings"]["path"], "/xhttp443")
        self.assertEqual(xhttp["settings"]["clients"][0]["flow"], "")

        self.assertIn("main-443", payload["links"])
        self.assertIn("xhttp-3443", payload["links"])
        self.assertIn("security=reality", payload["links"]["main-443"])
        self.assertIn("type=xhttp", payload["links"]["xhttp-3443"])

    def test_render_compose_uses_upstream_version(self) -> None:
        env_file = self.write_env()
        result = subprocess.run(
            ["bash", str(SCRIPT), "render-compose", str(env_file)],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        
        version_file = ROOT / "scripts" / "vps" / "upstream.version"
        expected_version = version_file.read_text().strip()
        
        self.assertIn(f"ghcr.io/mhsanaei/3x-ui:{expected_version}", result.stdout)
        self.assertIn("network_mode: host", result.stdout)
        self.assertIn("- /etc/x-ui:/etc/x-ui:rw", result.stdout)

    def test_deploy_remote_help(self) -> None:
        deploy_script = ROOT / "scripts" / "vps" / "deploy_remote.sh"
        result = subprocess.run(
            ["bash", str(deploy_script), "--help"],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0)
        self.assertIn("Usage:", result.stdout)

    @unittest.skipIf(not subprocess.run(["docker", "ps"], capture_output=True).returncode == 0, "Docker not available")
    def test_docker_integration(self) -> None:
        import time
        import shutil

        # Need to create a temp dir to hold the db
        tmpdir = Path(tempfile.mkdtemp(prefix="3xui-integration-"))
        try:
            # 1. Provide an empty db structure or just wait for docker
            # But the panel image will create it. Let's start the container.
            
            # Start
            version_file = ROOT / "scripts" / "vps" / "upstream.version"
            expected_version = version_file.read_text().strip()
            container_name = f"3xui-test-{int(time.time())}"
            
            subprocess.run([
                "docker", "run", "-d", "--name", container_name,
                "-v", f"{tmpdir}:/etc/x-ui:rw",
                f"ghcr.io/mhsanaei/3x-ui:{expected_version}"
            ], check=True)
            
            db_path = tmpdir / "x-ui.db"
            
            # wait for DB
            for _ in range(30):
                if db_path.exists():
                    time.sleep(1) # wait a bit for tables to be created
                    break
                time.sleep(1)
                
            self.assertTrue(db_path.exists(), "DB should be created by the container")
            
            # 2. Render manifest and apply state
            env_file = self.write_env()
            result = subprocess.run(
                ["bash", str(SCRIPT), "render", str(env_file)],
                cwd=ROOT,
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 0)
            manifest_json = result.stdout
            
            apply_script = ROOT / "scripts" / "vps" / "apply_3x_ui_state.py"
            apply_result = subprocess.run(
                ["python3", str(apply_script), str(db_path), manifest_json],
                capture_output=True,
                text=True
            )
            self.assertEqual(apply_result.returncode, 0, apply_result.stderr)
            
            # 3. Verify SQLite
            conn = sqlite3.connect(db_path)
            cur = conn.cursor()
            
            rows = cur.execute("select remark, port from inbounds").fetchall()
            remarks = [r[0] for r in rows]
            self.assertIn("main-443", remarks)
            self.assertIn("xhttp-3443", remarks)
            
            user_row = cur.execute("select username from users limit 1").fetchone()
            self.assertEqual(user_row[0], "admin")
            
            conn.close()
            
        finally:
            subprocess.run(["docker", "rm", "-f", container_name], capture_output=True)
            shutil.rmtree(tmpdir, ignore_errors=True)


if __name__ == "__main__":
    unittest.main()
