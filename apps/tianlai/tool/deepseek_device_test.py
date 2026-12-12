"""Run the opt-in TL-030 Android integration test from apps/tianlai."""

import getpass
import hmac
import http.client
import http.server
import json
import secrets
import shutil
import subprocess
import sys
import threading


class Relay(http.server.BaseHTTPRequestHandler):
    """Forward only this test's requests to the fixed HTTPS API."""

    def log_message(self, *args):
        pass  # Do not log request lines, headers, or model data.

    def read_body(self):
        self.connection.settimeout(10)
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            body = bytearray()
            while True:
                size = int(self.rfile.readline(64).split(b";")[0], 16)
                if not 0 <= size <= 131072 - len(body):
                    raise ValueError()
                body.extend(self.rfile.read(size))
                if self.rfile.read(2) != b"\r\n":
                    raise ValueError()
                if not size:
                    return bytes(body)
        length = int(self.headers.get("Content-Length", "0"))
        if not 0 < length <= 131072:
            raise ValueError()
        return self.rfile.read(length)

    def do_POST(self):
        if self.path != "/v1/chat/completions" or not hmac.compare_digest(
            self.headers.get("Authorization", ""), "Bearer " + self.server.token
        ):
            self.send_error(403)
            return
        if self.server.remaining <= 0:
            self.send_error(429)
            return
        self.server.remaining -= 1
        try:
            body = self.read_body()
            data = json.loads(body)
        except (ValueError, TimeoutError):
            self.send_error(400)
            return
        text = json.dumps(data, ensure_ascii=False)
        if (data.get("model") != "deepseek-flash" or
                any(marker in text for marker in ("紫色石头", "tl032-local-only.jpg", "mediaPath"))):
            self.send_error(400)
            return
        api = http.client.HTTPSConnection("api.deepseek.com", timeout=25)
        try:
            api.request("POST", self.path, body, {
                "Content-Type": "application/json",
                "Authorization": "Bearer " + self.server.key,
            })
            response = api.getresponse()
            self.send_response(response.status)
            self.send_header("Content-Type", response.getheader("Content-Type", "application/json"))
            self.end_headers()
            if response.status == 200:
                while chunk := response.read1(8192):
                    self.wfile.write(chunk)
        finally:
            api.close()


def main(serial):
    if not sys.stdin.isatty():
        raise SystemExit("Use an interactive terminal for the API key.")
    with http.server.HTTPServer(("127.0.0.1", 0), Relay) as server:
        server.key = getpass.getpass("DeepSeek test key: ").strip()
        if not server.key:
            raise SystemExit("Missing key")
        server.token = "tl030-" + secrets.token_hex(24)
        server.remaining = 14
        port = server.server_port
        adb = ["adb", "-s", serial, "reverse"]
        endpoint = f"tcp:{port}"
        subprocess.run(adb + ["--no-rebind", endpoint, endpoint], check=True)
        try:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            return subprocess.call([
                shutil.which("flutter"), "test", "--no-pub", "--no-version-check", "-r", "expanded",
                "--flavor", "uitest", "-d", serial,
                f"--dart-define=TL030_RELAY_TOKEN={server.token}",
                f"--dart-define=TL030_RELAY_PORT={port}",
                "integration_test/deepseek_agent_android_test.dart",
            ])
        finally:
            server.shutdown()
            subprocess.run(adb + ["--remove", endpoint], check=True)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
