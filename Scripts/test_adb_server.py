#!/usr/bin/env python3
"""Local loopback mock ADB server for visual UI verification (no real phone needed)."""
import socket
import struct
import sys
import threading
import time

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 15037
MODE = sys.argv[2] if len(sys.argv) > 2 else "connected"  # connected | empty | unauthorized

DEVICES_CONNECTED = "R5CT987654Z\tdevice product:tokay model:Pixel_9_Pro device:tokay transport_id:1\n"
DEVICES_UNAUTH = "R5CT987654Z\tunauthorized usb:1-2 transport_id:1\n"
DEVICES_EMPTY = ""

NOW = int(time.time())
S_IFDIR = 0o040000
S_IFREG = 0o100000

FS = {
    "/storage/emulated/0": [
        ("DCIM", S_IFDIR | 0o755, 0, NOW - 86400 * 2),
        ("Download", S_IFDIR | 0o755, 0, NOW - 3600 * 4),
        ("Movies", S_IFDIR | 0o755, 0, NOW - 86400),
        ("Music", S_IFDIR | 0o755, 0, NOW - 86400 * 5),
        ("Pictures", S_IFDIR | 0o755, 0, NOW - 86400 * 3),
        ("Documents", S_IFDIR | 0o755, 0, NOW - 86400 * 7),
        ("Recordings", S_IFDIR | 0o755, 0, NOW - 86400 * 12),
        ("DJI_4K_Trip_Highlights.mp4", S_IFREG | 0o644, 14_280_000_000, NOW - 7200),
        ("Full_Backup_2026.tar", S_IFREG | 0o644, 38_420_000_000, NOW - 86400 * 4),
        ("DroidBridge_Companion.apk", S_IFREG | 0o644, 18_400_000, NOW - 1800),
    ],
    "/storage/emulated/0/Download": [
        ("Travel_Itinerary_2026.pdf", S_IFREG | 0o644, 4_820_000, NOW - 3600),
        ("Linux_ISO_Arm64.iso", S_IFREG | 0o644, 5_640_000_000, NOW - 86400),
        ("Podcast_Ep142.flac", S_IFREG | 0o644, 184_500_000, NOW - 86400 * 2),
        ("RAW_Photos_Batch.zip", S_IFREG | 0o644, 9_120_000_000, NOW - 86400 * 3),
    ],
}


def devices_text():
    if MODE == "empty":
        return DEVICES_EMPTY
    if MODE == "unauthorized":
        return DEVICES_UNAUTH
    return DEVICES_CONNECTED


def recv_exact(conn, n):
    data = bytearray()
    while len(data) < n:
        chunk = conn.recv(n - len(data))
        if not chunk:
            return None
        data.extend(chunk)
    return bytes(data)


def send_hex(conn, text):
    b = text.encode("utf-8")
    conn.sendall(f"{len(b):04x}".encode("ascii") + b)


def read_req(conn):
    hdr = recv_exact(conn, 4)
    if not hdr:
        return None
    length = int(hdr.decode("ascii"), 16)
    payload = recv_exact(conn, length)
    return payload.decode("utf-8", errors="replace") if payload is not None else None


def handle_sync(conn):
    while True:
        hdr = recv_exact(conn, 4)
        if not hdr:
            break
        cmd = hdr.decode("ascii", errors="replace")
        len_b = recv_exact(conn, 4)
        if not len_b:
            break
        plen = struct.unpack("<I", len_b)[0]
        path_b = recv_exact(conn, plen)
        if path_b is None:
            break
        path = path_b.decode("utf-8", errors="replace")
        if cmd == "LIS2":
            for name, mode, size, mtime in FS.get(path, []):
                nb = name.encode("utf-8")
                pkt = b"DNT2" + struct.pack(
                    "<IQQIIIIQqqqI",
                    0, 0, 0, mode, 1, 0, 0, size, mtime, mtime, mtime, len(nb)
                ) + nb
                conn.sendall(pkt)
            conn.sendall(b"DONE" + b"\x00" * 72)
        elif cmd == "STA2":
            pkt = b"STA2" + struct.pack("<IQQIIIIQqqq", 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
            conn.sendall(pkt)
        else:
            msg = b"unsupported"
            conn.sendall(b"FAIL" + struct.pack("<I", len(msg)) + msg)


def handle_client(conn):
    try:
        cmd = read_req(conn)
        if not cmd:
            return
        if cmd == "host:version":
            conn.sendall(b"OKAY")
            send_hex(conn, "0029")
        elif cmd == "host:devices-l":
            conn.sendall(b"OKAY")
            send_hex(conn, devices_text())
        elif cmd == "host:track-devices-l":
            conn.sendall(b"OKAY")
            send_hex(conn, devices_text())
            while True:
                time.sleep(5)
        elif cmd.startswith("host-serial:") and cmd.endswith(":features"):
            conn.sendall(b"OKAY")
            send_hex(conn, "shell_v2,cmd,stat_v2,ls_v2,sendrecv_v2,delayed_ack")
        elif cmd.startswith("host:transport:"):
            conn.sendall(b"OKAY")
            sub = read_req(conn)
            if sub == "sync:":
                conn.sendall(b"OKAY")
                handle_sync(conn)
            elif sub and sub.startswith("shell:"):
                sh = sub[6:]
                conn.sendall(b"OKAY")
                if "getprop ro.product.manufacturer" in sh:
                    conn.sendall(b"MFG=Google\nMDL=Pixel 9 Pro\nREL=16\nSDK=36\n")
                elif sh.startswith("df -k"):
                    conn.sendall(b"Filesystem 1K-blocks Used Available Use% Mounted on\n/dev/fuse 250000000 112000000 138000000 45% /storage/emulated\n")
                elif "__DB_RC=" in sh:
                    conn.sendall(b"__DB_RC=0\n")
    except (BrokenPipeError, ConnectionResetError, OSError):
        pass
    finally:
        conn.close()


def main():
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", PORT))
    srv.listen(32)
    print(f"Mock ADB server listening on 127.0.0.1:{PORT} (mode={MODE})", flush=True)
    try:
        while True:
            conn, _ = srv.accept()
            threading.Thread(target=handle_client, args=(conn,), daemon=True).start()
    except KeyboardInterrupt:
        pass
    finally:
        srv.close()


if __name__ == "__main__":
    main()
