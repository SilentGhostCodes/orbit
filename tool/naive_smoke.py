"""Runs NaiveProxy's client the way NaiveTunnel.kt does and sends requests through it.

A small HTTP/2 CONNECT proxy stands in for the server. Checked: the config file's keys, several
servers in one naive, passwords with special characters, the address given through
host-resolver-rules, the password on the local port, extra headers, the log lines Orbit reads.

    python3 tool/naive_smoke.py path/to/naive        (needs the h2 package and openssl)
"""

import asyncio
import base64
import json
import os
import pathlib
import socket
import ssl
import subprocess
import sys
import tempfile

import h2.config
import h2.connection
import h2.events

USER, PASSWORD = "us@r+1", "p:a%ss w*"
SEEN = []


async def web(reader, writer):
    """The site behind the proxy."""
    await reader.readuntil(b"\r\n\r\n")
    writer.write(b"HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n")
    await writer.drain()
    writer.close()


async def proxy(reader, writer, web_port):
    conn = h2.connection.H2Connection(h2.config.H2Configuration(client_side=False, header_encoding="utf-8"))
    conn.initiate_connection()
    writer.write(conn.data_to_send())
    sites = {}

    async def back(stream, site):
        while data := await site.read(16000):
            conn.send_data(stream, data)
            writer.write(conn.data_to_send())
        try:
            conn.end_stream(stream)
            writer.write(conn.data_to_send())
        except Exception:  # the client has closed it already
            pass

    good = "Basic " + base64.b64encode(f"{USER}:{PASSWORD}".encode()).decode()
    while data := await reader.read(65535):
        for event in conn.receive_data(data):
            if isinstance(event, h2.events.RequestReceived):
                headers = dict(event.headers)
                if headers[":method"] != "CONNECT":  # naive's preamble: it looks around first
                    conn.send_headers(event.stream_id, [(":status", "404")], end_stream=True)
                    continue
                ok = headers.get("proxy-authorization") == good
                SEEN.append((headers[":authority"], ok, headers.get("x-one"), headers.get("x-two")))
                if not ok:
                    refused = [(":status", "407"), ("proxy-authenticate", 'Basic realm="x"')]
                    conn.send_headers(event.stream_id, refused, end_stream=True)
                    continue
                site, sites[event.stream_id] = await asyncio.open_connection("127.0.0.1", web_port)
                conn.send_headers(event.stream_id, [(":status", "200")])
                asyncio.create_task(back(event.stream_id, site))
            elif isinstance(event, h2.events.DataReceived):
                conn.acknowledge_received_data(event.flow_controlled_length, event.stream_id)
                if event.stream_id in sites:
                    sites[event.stream_id].write(event.data)
        writer.write(conn.data_to_send())


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def certificate(folder):
    def openssl(*args):
        subprocess.run(["openssl", *args], check=True, cwd=folder, capture_output=True)

    openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "ca.key", "-out", "ca.crt", "-days", "30",
            "-subj", "/CN=Orbit test CA", "-addext", "keyUsage=critical,keyCertSign")
    openssl("req", "-newkey", "rsa:2048", "-nodes", "-keyout", "s.key", "-out", "s.csr", "-subj", "/CN=one.test")
    (folder / "ext").write_text("subjectAltName=DNS:one.test,DNS:two.test\nextendedKeyUsage=serverAuth\n")
    openssl("x509", "-req", "-in", "s.csr", "-CA", "ca.crt", "-CAkey", "ca.key", "-CAcreateserial", "-days", "30",
            "-extfile", "ext", "-out", "s.crt")


async def fetch(port, login):
    url = f"socks5h://{login}127.0.0.1:{port}"
    curl = await asyncio.create_subprocess_exec(
        "curl", "-s", "-m", "10", "-o", "/dev/null", "-w", "%{http_code}", "--proxy", url, "http://site.example/",
        stdout=subprocess.PIPE)
    return (await curl.communicate())[0].decode()


async def main(naive):
    folder = pathlib.Path(tempfile.mkdtemp())
    certificate(folder)
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain(folder / "s.crt", folder / "s.key")
    tls.set_alpn_protocols(["h2"])
    web_port, server_port, one, two = free_port(), free_port(), free_port(), free_port()
    await asyncio.start_server(web, "127.0.0.1", web_port)
    await asyncio.start_server(lambda r, w: proxy(r, w, web_port), "127.0.0.1", server_port, ssl=tls)

    # as NaiveTunnel.kt writes it; the password as its encode() does: everything but letters and digits
    config = folder / "vpn-0.json"
    config.write_text(json.dumps({
        "listen": [f"socks://aa:bb@127.0.0.1:{one}", f"socks://cc:dd@127.0.0.1:{two}"],
        "proxy": [f"https://us%40r%2B1:p%3Aa%25ss%20w%2A@one.test:{server_port}", f"https://who:x@two.test:{server_port}"],
        "log": "",
        "host-resolver-rules": "MAP one.test 127.0.0.1,MAP two.test 127.0.0.1",
        "extra-headers": "X-One: 1\r\nX-Two: b",
    }))
    log = folder / "log"
    process = subprocess.Popen(
        [os.path.abspath(naive), str(config)], cwd=folder, stdout=log.open("w"), stderr=subprocess.STDOUT,
        env={"SSL_CERT_FILE": str(folder / "ca.crt"), "PATH": os.environ["PATH"]})
    try:
        for _ in range(100):
            if "Listening on" in log.read_text() or process.poll() is not None:
                break
            await asyncio.sleep(0.05)
        config.unlink()  # Orbit deletes it as soon as naive listens
        results = {
            "through the server": (await fetch(one, "aa:bb@"), "204"),
            "again": (await fetch(one, "aa:bb@"), "204"),
            "a wrong password for the server": (await fetch(two, "cc:dd@"), "000"),
            "no password for the local port": (await fetch(one, ""), "000"),
            "another server's password": (await fetch(one, "cc:dd@"), "000"),
        }
    finally:
        process.terminate()
        code = process.wait(10)
    text = log.read_text()
    checks = {name: got == want for name, (got, want) in results.items()}
    checks["the server saw the login"] = ("site.example:80", True, "1", "b") in SEEN
    checks["the log tells that it listens"] = f"Listening on socks5://127.0.0.1:{one}" in text or "Listening on" in text
    checks["the log gives an error code"] = "ERR_" in text
    print(text, SEEN, results, f"exit {code}", sep="\n")
    for name, ok in checks.items():
        print("ok  " if ok else "FAIL", name)
    return 0 if all(checks.values()) else 1


sys.exit(asyncio.run(main(sys.argv[1])))
