"""Upload the packaged addon to CurseForge (WoW Forever), as the Release workflow runs it.

Environment: CF_API_KEY (the upload token, from the repository secret CURSEFORGE), PROJECT (CurseForge
project ID), GAME (the game version, e.g. 1.60.1), VERSION, TYPE (release | beta | alpha),
ZIP (the file), CHANGELOG (a Markdown file).
"""
import json
import os
import sys
import urllib.error
import urllib.request
import uuid

HOST = "https://wow.curseforge.com"
RAW_TOKEN = os.environ.get("CF_API_KEY", "")
TOKEN = RAW_TOKEN.strip()
PROJECT = os.environ["PROJECT"]
GAME = os.environ["GAME"]
VERSION = os.environ["VERSION"]
TYPE = os.environ["TYPE"]
ZIP = os.environ["ZIP"]
CHANGELOG = os.environ["CHANGELOG"]

# the addons Gusso Map shows more with (none of them needed)
OPTIONAL = ["questie", "handynotes", "gathermate2"]


def refused(e):
    """What CurseForge said, and what to check (the token itself never shown: only its length)."""
    body = e.read().decode(errors="replace")[:500]
    hint = ""
    if e.code in (401, 403):
        hint = (f" The token was refused: check the repository secret CURSEFORGE (an API token from "
                f"authors.curseforge.com > Settings > API Tokens; {len(TOKEN)} characters here"
                f"{', whitespace round it taken off' if TOKEN != RAW_TOKEN else ''}).")
    return f"HTTP {e.code} {e.reason}: {body}{hint}"


def get(path):
    req = urllib.request.Request(HOST + path, headers={"X-Api-Token": TOKEN})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"CurseForge {path}: {refused(e)}")


def game_version_id():
    """The ID of this game version in the WoW Forever flavor (CurseForge has a 1.60.1 nowhere else,
    or the Forever version type tells them apart)."""
    versions = [v for v in get("/api/game/versions") if v.get("name") == GAME]
    if len(versions) > 1:
        try:
            forever = {t["id"] for t in get("/api/game/version-types")
                       if "forever" in (str(t.get("name", "")) + " " + str(t.get("slug", ""))).lower()}
        except SystemExit:
            forever = set()
        versions = [v for v in versions if v.get("gameVersionTypeID") in forever]
    if len(versions) != 1:
        sys.exit(f"Game version {GAME}: {len(versions)} matches on CurseForge, expected 1: {versions}")
    return versions[0]["id"]


def upload():
    if not TOKEN:
        sys.exit("The repository secret CURSEFORGE is missing or empty (GitHub: Settings > Secrets and variables > Actions)")
    if not PROJECT.isdigit():
        sys.exit("No CurseForge project ID: add '## X-Curse-Project-ID: <id>' to GussoMap.toc")
    with open(CHANGELOG, encoding="utf-8") as f:
        changelog = f.read().strip()
    metadata = {
        "changelog": changelog,
        "changelogType": "markdown",
        "displayName": f"Gusso Map {VERSION}",
        "gameVersions": [game_version_id()],
        "releaseType": TYPE,
        "relations": {"projects": [{"slug": s, "type": "optionalDependency"} for s in OPTIONAL]},
    }
    with open(ZIP, "rb") as f:
        data = f.read()
    boundary = uuid.uuid4().hex
    body = b"".join([
        f"--{boundary}\r\nContent-Disposition: form-data; name=\"metadata\"\r\n\r\n".encode(),
        json.dumps(metadata).encode(),
        f"\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"{os.path.basename(ZIP)}\"\r\n"
        "Content-Type: application/zip\r\n\r\n".encode(),
        data,
        f"\r\n--{boundary}--\r\n".encode(),
    ])
    req = urllib.request.Request(f"{HOST}/api/projects/{PROJECT}/upload-file", data=body, method="POST", headers={
        "X-Api-Token": TOKEN, "Content-Type": f"multipart/form-data; boundary={boundary}"})
    try:
        with urllib.request.urlopen(req, timeout=300) as r:
            answer = r.read().decode()
    except urllib.error.HTTPError as e:
        sys.exit(f"CurseForge upload failed: {refused(e)}")
    print(f"Uploaded {os.path.basename(ZIP)} to CurseForge: {answer}")


if __name__ == "__main__":
    upload()
