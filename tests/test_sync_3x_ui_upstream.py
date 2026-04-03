import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "scripts" / "vps" / "sync_3x_ui_upstream.sh"
VERSION_FILE = ROOT / "scripts" / "vps" / "upstream.version"

class Sync3XUIUpstreamTest(unittest.TestCase):
    def test_sync_dry_run_or_same_version(self) -> None:
        # We assume the current version is already valid or latest, 
        # so calling the script should succeed and output either "Already up to date" or update it.
        # But for test deterministic behaviour without making external API calls, 
        # we can't easily mock Python's urllib inside a bash script call directly 
        # without overriding urlopen. Let's just run it to see if it succeeds.
        
        # Save original version
        original_version = VERSION_FILE.read_text().strip()
        
        try:
            result = subprocess.run(
                ["bash", str(SCRIPT)],
                cwd=ROOT,
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("Current version:", result.stdout)
            
            # The API call works and either matches or updates
            self.assertTrue("Already up to date" in result.stdout or "->" in result.stdout)
        finally:
            # Restore original version
            VERSION_FILE.write_text(original_version + "\n")

if __name__ == "__main__":
    unittest.main()
