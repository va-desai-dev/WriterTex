#!/usr/bin/env python3
"""Launch the actual app, including SwiftUI's DocumentGroup lifecycle.

Uses throwaway preferences and library files; terminates only its own child app.
Usage: python3 Tests/AppLaunchChecks.py <DerivedData>
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import uuid

app = Path(sys.argv[1]).resolve() / "Build/Products/Debug/WriterTex.app/Contents/MacOS/WriterTex"
failures = 0
with tempfile.TemporaryDirectory(prefix="writertex-launch-checks-", dir="/tmp") as temporary:
    for scenario in ("new-library", "legacy-copies"):
        home = Path(temporary) / scenario
        home.mkdir()
        library = home / "Library/Application Support/WriterTex/Library.bibworkspace"
        inbox = home / "CiteTexInbox/citetex-inbox.bib"
        inbox.parent.mkdir()
        inbox.write_text("@article{queuedBeforeLaunch, title = {Pending Safari capture}}\n")
        if scenario == "legacy-copies":
            bibliographies = library / "Bibliographies"
            bibliographies.mkdir(parents=True)
            identities = {}
            for index in range(1, 7):
                name = "Research.bib" if index == 1 else f"Research {index}.bib"
                identities[name] = str(uuid.uuid4())
                (bibliographies / name).write_text("@article{paper, title = {Launch fixture}}\n")
            (library / "workspace.json").write_text(json.dumps({"version": 1, "libraryIDs": identities}))

        log_path = home / "launch.log"
        survived = False
        with log_path.open("w") as log:
            process = subprocess.Popen([str(app)], stdout=log, stderr=subprocess.STDOUT,
                                       env=dict(os.environ, CFFIXED_USER_HOME=str(home),
                                                WRITERTEX_TEST_CITETEX_INBOX=str(home / "CiteTexInbox")))
            try:
                code = process.wait(timeout=6)
                print(f"FAIL: {scenario}: app exited during startup ({code})", flush=True)
                failures += 1
            except subprocess.TimeoutExpired:
                survived = True
            finally:
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait()
        if not survived:
            print(log_path.read_text()[-4000:])
            continue

        metadata = json.loads((library / "workspace.json").read_text())
        valid = metadata.get("consolidatedLegacyCopies") and len(metadata["libraryIDs"]) == 1
        valid = valid and "@article" not in inbox.read_text()
        bibliographies = list((library / "Bibliographies").glob("*.bib"))
        valid = valid and sum("queuedBeforeLaunch" in path.read_text() for path in bibliographies) == 1
        if scenario == "legacy-copies":
            valid = valid and len(metadata.get("aliases", [])) == 10  # UUID-keyed Codable dictionaries are key/value arrays.
        if valid:
            print(f"PASS: {scenario}: actual app initialized its library and persisted the queued Safari capture", flush=True)
        else:
            failures += 1
            print(f"FAIL: {scenario}: library initialization did not finish correctly", flush=True)

sys.exit(1 if failures else 0)
