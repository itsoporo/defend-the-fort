"""Upload every .wav/.mp3/.ogg in a folder to Roblox as Audio assets and record the ids.

usage: python tools/audio/upload.py assets/audio            (skips names already in the manifest)
Key: read from ~/.claude/roblox_cloud_key.txt (Assets read+write, never committed, never printed).
Manifest: assets/audio/manifest.json  { "<file name>": { "assetId": "...", "state": "..." } }
Roblox moderates audio: a freshly uploaded id may say Reviewing for a while; check again later.
"""
import json, os, sys, time, uuid, urllib.request, mimetypes

USER_ID = "143096970"
KEY = open(os.path.expanduser("~/.claude/roblox_cloud_key.txt")).read().strip()
API = "https://apis.roblox.com/assets/v1"

def call(url, data=None, headers=None):
    req = urllib.request.Request(url, data=data, headers={"x-api-key": KEY, **(headers or {})})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)

def upload(path):
    name = os.path.splitext(os.path.basename(path))[0]
    meta = json.dumps({"assetType": "Audio", "displayName": ("BW " + name)[:50], "description": "Hold the Fort sound",
                       "creationContext": {"creator": {"userId": USER_ID}}})
    b = uuid.uuid4().hex
    ctype = mimetypes.guess_type(path)[0] or "audio/wav"
    body = (f'--{b}\r\nContent-Disposition: form-data; name="request"\r\nContent-Type: application/json\r\n\r\n{meta}\r\n'
            f'--{b}\r\nContent-Disposition: form-data; name="fileContent"; filename="{os.path.basename(path)}"\r\nContent-Type: {ctype}\r\n\r\n').encode()
    body += open(path, "rb").read() + f"\r\n--{b}--\r\n".encode()
    op = call(f"{API}/assets", body, {"Content-Type": f"multipart/form-data; boundary={b}"})
    for _ in range(30):
        time.sleep(2)
        op = call(f"{API}/operations/{op['operationId']}")
        if op.get("done"):
            r = op["response"]
            return {"assetId": r["assetId"], "state": r.get("moderationResult", {}).get("moderationState", "?")}
    return {"assetId": None, "state": "timeout"}

if __name__ == "__main__":
    folder = sys.argv[1] if len(sys.argv) > 1 else "assets/audio"
    mpath = os.path.join(folder, "manifest.json")
    manifest = json.load(open(mpath)) if os.path.exists(mpath) else {}
    for f in sorted(os.listdir(folder)):
        if f.lower().endswith((".wav", ".mp3", ".ogg")) and f not in manifest:
            try:
                manifest[f] = upload(os.path.join(folder, f))
                print(f, manifest[f])
            except Exception as e:  # one bad file must not stop the batch
                print(f, "FAILED", e)
            json.dump(manifest, open(mpath, "w"), indent=1)
