#!/usr/bin/env python3
"""Headless Moonlight HTTP client for tools/e2e (runs inside the client container).

Implements the NvHTTP side of moonlight-qt (app/backend/nvhttp.cpp,
nvpairingmanager.cpp): serverinfo, PIN pairing (PIN submitted through the
host's web API, no human), applist, launch/resume/cancel, then hands the
session to the C binary `e2e-stream` (moonlight-common-c under test).

Subcommands print one JSON object on stdout; logs go to stderr.
"""
import argparse
import base64
import hashlib
import json
import os
import secrets
import ssl
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import xml.etree.ElementTree as ET

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.x509.oid import NameOID

UNIQUE_ID = "0123456789ABCDEF"  # same constant moonlight-qt sends
# The host's base (HTTP) port; use the advertised HTTPS port when present.
# E2E_HTTP_PORT: hosts started with `port = N` (tests/qt-windows.sh).
HTTP_PORT = int(os.environ.get("E2E_HTTP_PORT", "47989"))
LEGACY_HTTPS_PORT, WEB_PORT = HTTP_PORT - 5, HTTP_PORT + 1


def log(*a):
    print("[e2e_client]", *a, file=sys.stderr, flush=True)


class Identity:
    def __init__(self, state_dir):
        os.makedirs(state_dir, exist_ok=True)
        self.cert_path = os.path.join(state_dir, "client.crt")
        self.key_path = os.path.join(state_dir, "client.key")
        if not os.path.exists(self.cert_path):
            key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
            name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "NVIDIA GameStream Client")])
            now = time.time()
            import datetime
            cert = (x509.CertificateBuilder().subject_name(name).issuer_name(name)
                    .public_key(key.public_key()).serial_number(x509.random_serial_number())
                    .not_valid_before(datetime.datetime.fromtimestamp(now - 86400, datetime.timezone.utc))
                    .not_valid_after(datetime.datetime.fromtimestamp(now + 20 * 365 * 86400, datetime.timezone.utc))
                    .sign(key, hashes.SHA256()))
            with open(self.key_path, "wb") as f:
                f.write(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                          serialization.NoEncryption()))
            with open(self.cert_path, "wb") as f:
                f.write(cert.public_bytes(serialization.Encoding.PEM))
        with open(self.cert_path, "rb") as f:
            self.cert_pem = f.read()
        with open(self.key_path, "rb") as f:
            self.key = serialization.load_pem_private_key(f.read(), password=None)
        self.cert = x509.load_pem_x509_certificate(self.cert_pem)


class Host:
    def __init__(self, address, ident, timeout=10):
        self.address = "[" + address + "]" if ":" in address and not address.startswith("[") else address
        self.https_port = None
        self.ident = ident
        self.timeout = timeout
        self.ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        self.ctx.check_hostname = False
        self.ctx.verify_mode = ssl.CERT_NONE  # test harness: server cert pinned only implicitly
        self.ctx.load_cert_chain(ident.cert_path, ident.key_path)

    def _get(self, https, path, query="", timeout=None):
        if https and self.https_port is None:
            self.serverinfo()
        base = "https://%s:%d" % (self.address, self.https_port) if https else "http://%s:%d" % (self.address, HTTP_PORT)
        url = "%s/%s?uniqueid=%s&uuid=%s%s" % (base, path, UNIQUE_ID, uuid.uuid4().hex, ("&" + query) if query else "")
        with urllib.request.urlopen(url, timeout=timeout or self.timeout, context=self.ctx if https else None) as r:
            body = r.read().decode()
        root = ET.fromstring(body)
        if root.get("status_code") != "200":
            raise RuntimeError("%s failed: %s %s" % (path, root.get("status_code"), root.get("status_message")))
        return root

    def serverinfo(self, https=False):
        root = self._get(https, "serverinfo")
        if not https:
            advertised = root.findtext("HttpsPort")
            self.https_port = int(advertised) if advertised else LEGACY_HTTPS_PORT
            if not 0 < self.https_port <= 65535:
                raise ValueError("Invalid advertised HttpsPort")
        return {c.tag: (c.text or "") for c in root}

    # ---- pairing -------------------------------------------------------
    def pair(self, pin, web_user, web_pass, name="e2e"):
        info = self.serverinfo()
        gen = int(info["appversion"].split(".")[0])
        algo, hlen = (hashlib.sha256, 32) if gen >= 7 else (hashlib.sha1, 20)
        salt = secrets.token_bytes(16)
        aes_key = algo(salt + pin.encode()).digest()[:16]

        def enc(b):
            e = Cipher(algorithms.AES(aes_key), modes.ECB()).encryptor()
            return e.update(b) + e.finalize()

        def dec(b):
            d = Cipher(algorithms.AES(aes_key), modes.ECB()).decryptor()
            return d.update(b) + d.finalize()

        def xhex(root, tag):
            el = root.find(tag)
            return bytes.fromhex(el.text) if el is not None and el.text else b""

        result = {}

        def stage1():
            try:
                result["root"] = self._get(False, "pair",
                                           "devicename=%s&updateState=1&phrase=getservercert&salt=%s&clientcert=%s"
                                           % (name, salt.hex(), self.ident.cert_pem.hex()), timeout=60)
            except Exception as e:  # noqa: BLE001
                result["err"] = e

        t = threading.Thread(target=stage1)
        t.start()
        pin_thread = threading.Thread(target=self._submit_pin, args=(pin, web_user, web_pass, name, t), daemon=True)
        pin_thread.start()
        t.join(70)
        if "err" in result or "root" not in result:
            raise RuntimeError("pair stage 1 failed: %s" % result.get("err"))
        r1 = result["root"]
        if r1.findtext("paired") != "1":
            raise RuntimeError("pair stage 1 rejected")
        server_cert_pem = xhex(r1, "plaincert")
        server_cert = x509.load_pem_x509_certificate(server_cert_pem)

        challenge = secrets.token_bytes(16)
        r2 = self._get(False, "pair", "devicename=%s&updateState=1&clientchallenge=%s" % (name, enc(challenge).hex()))
        resp = dec(xhex(r2, "challengeresponse"))
        server_response, server_challenge = resp[:hlen], resp[hlen:hlen + 16]
        client_secret = secrets.token_bytes(16)
        h = algo(server_challenge + self.ident.cert.signature + client_secret).digest().ljust(32, b"\0")
        r3 = self._get(False, "pair", "devicename=%s&updateState=1&serverchallengeresp=%s" % (name, enc(h).hex()))
        ps = xhex(r3, "pairingsecret")
        server_secret, server_sig = ps[:16], ps[16:]
        server_cert.public_key().verify(server_sig, server_secret, padding.PKCS1v15(), hashes.SHA256())
        if algo(challenge + server_cert.signature + server_secret).digest() != server_response:
            self._get(False, "unpair")
            raise RuntimeError("pairing: incorrect PIN")
        sig = self.ident.key.sign(client_secret, padding.PKCS1v15(), hashes.SHA256())
        r4 = self._get(False, "pair", "devicename=%s&updateState=1&clientpairingsecret=%s" % (name, (client_secret + sig).hex()))
        if r4.findtext("paired") != "1":
            raise RuntimeError("pair stage 4 rejected")
        r5 = self._get(True, "pair", "devicename=%s&updateState=1&phrase=pairchallenge" % name)
        if r5.findtext("paired") != "1":
            raise RuntimeError("pair stage 5 rejected")
        return {"paired": True, "server_gen": gen}

    def _web(self, method, path, user, pw, body=None, timeout=10):
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request("https://%s:%d%s" % (self.address, WEB_PORT, path), data=data, method=method)
        req.add_header("Authorization", "Basic " + base64.b64encode(("%s:%s" % (user, pw)).encode()).decode())
        if data is not None:
            req.add_header("Content-Type", "application/json")
        with urllib.request.urlopen(req, timeout=timeout, context=ctx) as r:
            return json.loads(r.read().decode() or "{}")

    def _submit_pin(self, pin, user, pw, name, stage1_thread):
        # Newer Sunshine lists pending pairings (GET /api/pin) and needs the pairing_id;
        # Vibeshine/older Sunshine accept {pin,name} directly.
        deadline = time.time() + 30
        while time.time() < deadline and stage1_thread.is_alive():
            body = {"pin": pin, "name": name}
            try:
                pend = self._web("GET", "/api/pin", user, pw)
                ids = [p.get("id") for p in pend.get("pairings", [])]
                if not ids:
                    time.sleep(0.3)
                    continue
                body["pairing_id"] = ids[-1]
            except urllib.error.HTTPError as e:
                if e.code not in (404, 405):
                    log("GET /api/pin:", e)
                time.sleep(0.5)  # give the host time to register the pairing request
            try:
                r = self._web("POST", "/api/pin", user, pw, body, timeout=40)
                log("POST /api/pin ->", r)
                if r.get("status") in (True, "true"):
                    return
            except Exception as e:  # noqa: BLE001
                log("POST /api/pin failed:", e)
            time.sleep(0.5)

    # ---- apps / sessions -------------------------------------------------
    def applist(self):
        root = self._get(True, "applist")
        return [{"id": int(a.findtext("ID")), "title": a.findtext("AppTitle")} for a in root.findall("App")]

    def launch(self, app, w, h, fps, verb="launch", launch_query="", extra=""):
        rikey = secrets.token_bytes(16)
        rikeyid = int.from_bytes(secrets.token_bytes(4), "big") & 0x7FFFFFFF
        apps = self.applist()
        app_id = None
        for a in apps:
            if str(a["id"]) == str(app) or a["title"] == app:
                app_id = a["id"]
        if app_id is None:
            raise RuntimeError("app %r not in applist %r" % (app, apps))
        q = ("appid=%d&mode=%dx%dx%d&additionalStates=1&sops=0&rikey=%s&rikeyid=%d&localAudioPlayMode=0"
             "&surroundAudioInfo=196610&remoteControllersBitmap=0&gcmap=0&psmap=0&gcpersist=0%s%s"
             % (app_id, w, h, fps, rikey.hex(), rikeyid, extra, launch_query))
        root = self._get(True, verb, q, timeout=60)
        return {"rtsp_url": root.findtext("sessionUrl0") or "", "rikey": rikey.hex(), "rikeyid": rikeyid,
                "app_id": app_id, "raw": {c.tag: (c.text or "") for c in root}}

    def cancel(self):
        root = self._get(True, "cancel", timeout=30)
        return {c.tag: (c.text or "") for c in root}


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", required=True)
    p.add_argument("--state", default=os.environ.get("E2E_STATE", "/tmp/e2e-client"))
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("serverinfo").add_argument("--https", action="store_true")
    sp = sub.add_parser("pair")
    sp.add_argument("--pin", default="%04d" % secrets.randbelow(10000))
    sp.add_argument("--web-user", default="e2e")
    sp.add_argument("--web-pass", default="e2e")
    sub.add_parser("applist")
    sub.add_parser("cancel")
    ss = sub.add_parser("stream", help="launch (or resume) + run e2e-stream; prints merged JSON")
    ss.add_argument("--app", default="Desktop")
    ss.add_argument("--width", type=int, default=1280)
    ss.add_argument("--height", type=int, default=720)
    ss.add_argument("--fps", type=int, default=60)
    ss.add_argument("--resume", action="store_true")
    ss.add_argument("--no-cancel", action="store_true", help="leave the app running afterwards")
    ss.add_argument("--launch-extra", default="", help="extra raw launch query, e.g. '&clientName=x'")
    ss.add_argument("--bin", default=os.environ.get("E2E_STREAM_BIN", "e2e-stream"))
    ss.add_argument("stream_args", nargs=argparse.REMAINDER, help="-- args passed to e2e-stream")
    a = p.parse_args()

    host = Host(a.host, Identity(a.state))
    if a.cmd == "serverinfo":
        out = host.serverinfo(a.https)
    elif a.cmd == "pair":
        out = host.pair(a.pin, a.web_user, a.web_pass)
    elif a.cmd == "applist":
        out = host.applist()
    elif a.cmd == "cancel":
        out = host.cancel()
    else:
        info = host.serverinfo(True)
        lq = subprocess.run([a.bin, "--launch-query"], check=True, capture_output=True, text=True).stdout.strip()
        if a.resume or info.get("currentgame", "0") not in ("", "0"):
            # a previous run left an app running: cancel first unless resume was requested
            if not a.resume:
                host.cancel()
                time.sleep(1)
        sess = host.launch(a.app, a.width, a.height, a.fps, "resume" if a.resume else "launch", lq, a.launch_extra)
        log("launched app", sess["app_id"], "rtsp", sess["rtsp_url"])
        extra = [x for x in a.stream_args if x != "--"]
        cmd = [a.bin, "--address", a.host, "--appver", info["appversion"], "--gfever", info.get("GfeVersion", ""),
               "--rtsp-url", sess["rtsp_url"], "--scm", info.get("ServerCodecModeSupport", "0"),
               "--rikey", sess["rikey"], "--rikeyid", str(sess["rikeyid"]),
               "--width", str(a.width), "--height", str(a.height), "--fps", str(a.fps)] + extra
        log("exec", a.bin, "mode", "%dx%d@%d" % (a.width, a.height, a.fps))
        # e2e-stream output is echoed line by line as it arrives, so a test can watch a running stream
        pr = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=sys.stderr, text=True)
        stats = {"lines": []}
        for line in pr.stdout:
            line = line.rstrip("\n")
            print(line, file=sys.stderr, flush=True)
            if line.startswith("E2E "):
                stats["lines"].append(line[4:])
                for kv in line[4:].split():
                    if "=" in kv:
                        k, v = kv.split("=", 1)
                        stats[k] = v
        stats["rc"] = pr.wait()
        if not a.no_cancel:
            try:
                host.cancel()
            except Exception as e:  # noqa: BLE001
                log("cancel failed:", e)
        out = {"serverinfo": info, "launch": sess["raw"], "stream": stats}
    print(json.dumps(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
