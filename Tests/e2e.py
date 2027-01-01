"""Sprawdza zbudowaną aplikację na macOS z udawaną PS4 na porcie 12800."""
import hashlib, http.server, json, os, pathlib, struct, subprocess, sys, threading, time, urllib.request

HOME = pathlib.Path.home()
CONF = HOME / "Library/Application Support/PkgDrop/settings.json"
SHOTS = pathlib.Path("shots")
got = {}


def pkg(size):
    pairs = [("APP_VER", b"01.00\0"), ("CATEGORY", b"gd\0"), ("TITLE", "Górski Szlak".encode() + b"\0"), ("TITLE_ID", b"ABCD12345\0")]
    keys = vals = idx = b""
    for k, v in pairs:
        idx += struct.pack("<HHIII", len(keys), 0x0204, len(v), len(v), len(vals)); keys += k.encode() + b"\0"; vals += v
    ks = 20 + len(idx)
    sfo = b"\0PSF\1\1\0\0" + struct.pack("<III", ks, ks + len(keys), len(pairs)) + idx + keys + vals
    d = bytearray(0x2000)
    d[0:4] = b"\x7fCNT"; d[0x10:0x14] = struct.pack(">I", 1); d[0x18:0x1C] = struct.pack(">I", 0x1000)
    d[0x40:0x64] = b"XX0000-ABCD12345_00-0000000000000000"; d[0x430:0x438] = struct.pack(">Q", size)
    d[0x1000:0x1004] = struct.pack(">I", 0x1000); d[0x1010:0x1018] = struct.pack(">II", 0x1800, len(sfo)); d[0x1800:0x1800 + len(sfo)] = sfo
    return bytes(d) + os.urandom(size - len(d))


def fetch(url, a, b):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"Range": f"bytes={a}-{b}"}), timeout=20).read()


class PS4(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_POST(self):
        d = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        cmd = self.path.split("/")[-1]
        r = '{ "status": "success" }'
        if cmd == "install":
            url = d["packages"][0]
            total = struct.unpack(">Q", fetch(url, 0, 0x1FFF)[0x430:0x438])[0]
            got.update(url=url, total=total, data=b"")
            threading.Thread(target=self.pull, args=(url, total), daemon=True).start()
            r = '{ "status": "success", "task_id": 134, "title": "Test" }'
        elif cmd == "get_task_progress":
            r = '{ "status": "success", "error": 0, "length_total": 0x%X, "transferred_total": 0x%X, "local_copy_percent": %d }' % (got["total"], len(got["data"]), 100 if len(got["data"]) >= got["total"] else 0)
        self.send_response(200); self.send_header("Content-Length", str(len(r))); self.end_headers(); self.wfile.write(r.encode())

    @staticmethod
    def pull(url, total):
        while len(got["data"]) < total:
            a = len(got["data"])
            got["data"] += fetch(url + "?product=01&downloadId=2", a, min(a + (1 << 20), total) - 1)
            time.sleep(0.15)


def api(path, body=b"{}", method="POST", cookie=""):
    q = urllib.request.Request("http://127.0.0.1:8090" + path, data=None if method == "GET" else body, method=method,
                               headers={"X-PkgDrop": "1", "Cookie": cookie, "Content-Type": "application/octet-stream"})
    return urllib.request.urlopen(q, timeout=60)


def osa(s): return subprocess.run(["osascript", "-e", s], capture_output=True, text=True, timeout=30)
def windows():
    r = osa('tell application "System Events" to count windows of process "PkgDrop"')
    return int(r.stdout) if r.returncode == 0 else None
def shot(n): subprocess.run(["screencapture", "-x", str(SHOTS / n)])
def running(): return subprocess.run(["pgrep", "-x", "PkgDrop"], capture_output=True).returncode == 0


def main():
    CONF.parent.mkdir(parents=True, exist_ok=True)
    CONF.write_text(json.dumps({"consoles": [{"id": "11111111-1111-1111-1111-111111111111", "name": "PS4 testowa", "ip": "127.0.0.1", "firmware": "9.00"}],
                                "ready": True, "phone": True, "pin": "482913", "language": "pl"}))
    threading.Thread(target=http.server.ThreadingHTTPServer(("127.0.0.1", 12800), PS4).serve_forever, daemon=True).start()
    subprocess.run(["open", "dist/PkgDrop.app"], check=True)
    time.sleep(6)
    cookie = api("/api/login", b'{"pin":"482913"}').headers["Set-Cookie"].split(";")[0]
    data = pkg(60_000_000)
    api("/api/upload/test.pkg", data, "PUT", cookie)
    time.sleep(4)
    shot("6-wysylanie.png")
    end = time.time() + 60
    while time.time() < end:
        s = json.load(api("/api/state", method="GET", cookie=cookie))
        if s["items"] and s["items"][0]["state"] == "done": break
        time.sleep(0.5)
    print("STAN:", s)
    assert s["items"][0]["state"] == "done"
    assert hashlib.sha256(got["data"]).digest() == hashlib.sha256(data).digest(), "plik zmieniony po drodze"
    print("PLIK: identyczny,", len(data), "B")

    n = windows()
    print("OKNA:", n)
    if n is not None:
        osa('tell application "System Events" to keystroke "," using command down'); time.sleep(2); shot("7-ustawienia.png")
        print("OKNA z ustawieniami:", windows())
        for _ in range(2): osa('tell application "System Events" to keystroke "w" using command down'); time.sleep(1)
        print("OKNA po zamknięciu:", windows(), "program działa:", running())
        assert running() and windows() == 0
        subprocess.run(["open", "dist/PkgDrop.app"]); time.sleep(3)
        print("OKNA po ponownym otwarciu:", windows())
        shot("8-ponownie.png")
        assert windows() >= 1
    osa('tell application id "io.github.mbudzio.pkgdrop" to quit'); time.sleep(3)
    assert not running(), "program nadal działa"
    left = [f for f in os.listdir(CONF.parent / "Files")]
    print("ZAMKNIĘTY, zostało w folderze kopii:", left)
    assert left == []


try: main()
finally: print((HOME / "Library/Logs/PkgDrop.log").read_text())
