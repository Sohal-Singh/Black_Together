import argparse
import io
import os
import socket
import struct
import threading
import time
import traceback

try:
    from PIL import Image
except ImportError:
    Image = None

ap = argparse.ArgumentParser()
ap.add_argument("--name", required=True, help="this player's name")
ap.add_argument("--tcp", type=int, required=True, help="port BizHawk connects to")
ap.add_argument("--udp", type=int, required=True, help="port to receive peer packets on")
ap.add_argument("--peer", required=True, help="host:port of the other helper's UDP port")
ap.add_argument("--bind", default="127.0.0.1", help="address for the BizHawk TCP port")
ap.add_argument("--udp-bind", default="127.0.0.1", help="address for UDP (0.0.0.0 for LAN)")
ap.add_argument("--video-dir", default="", help="folder of the Lua script (battle viewer images)")
ap.add_argument("--verbose", action="store_true", help="print every message")
args = ap.parse_args()

peer_host, peer_port = args.peer.rsplit(":", 1)
peer_addr = (peer_host, int(peer_port))
TIMEOUT = 3.0   # seconds of silence before a player is dropped

latest = {}     # name -> (time received, seq, "matrix|x|y|xf|yf|dir")
lock = threading.Lock()
seq = 0

usock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
usock.bind((args.udp_bind, args.udp))


def udp_loop():
    while True:
        try:
            data, _ = usock.recvfrom(1024)
            name, s, rest = data.decode().split("|", 2)
            s = int(s)
        except Exception:
            continue
        if name == args.name:
            continue
        now = time.time()
        with lock:
            old = latest.get(name)
            if old and now - old[0] <= TIMEOUT and s <= old[1]:
                continue    # stale or duplicate packet
            latest[name] = (now, s, rest)


threading.Thread(target=udp_loop, daemon=True).start()


def make_reply():
    now = time.time()
    with lock:
        for n in [n for n, v in latest.items() if now - v[0] > TIMEOUT]:
            del latest[n]
        if not latest:
            return "none"
        name, (t, _s, rest) = max(latest.items(), key=lambda kv: kv[1][0])
        return "%s|%s|%d" % (name, rest, (now - t) * 1000)


# ---------------------------------------------------------------- battle viewer
VIDEO = bool(args.video_dir) and Image is not None
if args.video_dir and Image is None:
    print("Pillow is not installed: battle viewer disabled")

CHUNK = 1100
v_sent = [0]
v_got = {0: 0, 1: 0}
last_rx = [0.0]

if VIDEO:
    peer_ip = socket.gethostbyname(peer_host)
    video_peer = (peer_ip, int(peer_port) + 100)
    vsock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    vsock.bind((args.udp_bind, args.udp + 100))
    CAP = os.path.abspath(os.path.join(args.video_dir, "cap.png"))


def guarded(fn):
    def run():
        try:
            fn()
        except Exception:
            traceback.print_exc()
            print("THREAD %s STOPPED" % fn.__name__)
    return run


def save_swap(data, name):
    tmp = name + ".tmp"
    with open(tmp, "wb") as f:
        f.write(data)
    for _ in range(20):
        try:
            os.replace(tmp, name)
            return True
        except PermissionError:
            time.sleep(0.005)   # BizHawk has the file open; wait and retry
    return False


def clear_peer_images():
    ok = True
    for n in ("peer_top.jpg", "peer_bottom.jpg"):
        p = os.path.join(args.video_dir, n)
        if os.path.exists(p):
            try:
                os.remove(p)
            except OSError:
                ok = False   # BizHawk has it open; try again later
    return ok


def video_send_loop():
    last_key = None
    fid = 0
    while True:
        try:
            st = os.stat(CAP)
        except OSError:
            time.sleep(0.02)
            continue
        key = (st.st_mtime_ns, st.st_size)
        if key == last_key:
            time.sleep(0.02)
            continue
        try:
            with open(CAP, "rb") as f:
                data = f.read()
            img = Image.open(io.BytesIO(data)).convert("RGB")
        except Exception:
            time.sleep(0.01)
            continue   # file was still being written, try again
        last_key = key
        fid = (fid + 1) & 0xFFFF
        for screen, box in ((0, (0, 0, 256, 192)), (1, (256, 0, 512, 192))):
            buf = io.BytesIO()
            img.crop(box).save(buf, "JPEG", quality=40)
            jpg = buf.getvalue()
            parts = [jpg[i:i + CHUNK] for i in range(0, len(jpg), CHUNK)]
            for i, p in enumerate(parts):
                vsock.sendto(struct.pack("!HBBB", fid, screen, i, len(parts)) + p, video_peer)
        v_sent[0] += 1


def video_recv_loop():
    cur = {0: None, 1: None}   # screen -> (frame id, chunk count, {index: bytes})
    while True:
        try:
            data, addr = vsock.recvfrom(2048)
        except ConnectionResetError:
            continue            # Windows reports a closed peer port this way; ignore it
        if addr[0] != peer_ip:
            continue            # only accept packets from the configured peer
        if len(data) < 5:
            continue
        fid, screen, idx, count = struct.unpack("!HBBB", data[:5])
        if screen > 1 or count == 0 or idx >= count:
            continue
        c = cur[screen]
        if c is None or c[0] != fid:
            c = cur[screen] = (fid, count, {})
        c[2][idx] = data[5:]
        if len(c[2]) == c[1]:
            jpg = b"".join(c[2][i] for i in range(c[1]))
            name = "peer_top.jpg" if screen == 0 else "peer_bottom.jpg"
            if save_swap(jpg, os.path.join(args.video_dir, name)):
                v_got[screen] += 1
                last_rx[0] = time.time()
            cur[screen] = None


def video_housekeeping_loop():
    printed = (0, 0, 0)
    tick = 0
    while True:
        time.sleep(0.5)
        tick += 1
        if last_rx[0] and time.time() - last_rx[0] > 1.5:
            if clear_peer_images():
                last_rx[0] = 0.0
        if tick % 10 == 0:
            now = (v_sent[0], v_got[0], v_got[1])
            if now != printed:
                print("battle viewer: sent %d | received top %d bottom %d" % now)
                printed = now


if VIDEO:
    clear_peer_images()   # drop leftovers from an earlier run
    try:
        os.remove(CAP)
    except OSError:
        pass
    for fn in (video_send_loop, video_recv_loop, video_housekeeping_loop):
        threading.Thread(target=guarded(fn), daemon=True).start()
    print("battle viewer on: UDP %d, peer port %d" % (args.udp + 100, video_peer[1]))


# ---------------------------------------------------------------- BizHawk link
def handle(conn):
    global seq
    buf = b""
    count = 0
    while True:
        chunk = conn.recv(4096)
        if not chunk:
            return
        buf += chunk
        # BizHawk frames messages as "<len> <text>"
        while True:
            sp = buf.find(b" ")
            if sp < 0:
                break
            n = int(buf[:sp])
            if len(buf) < sp + 1 + n:
                break
            text = buf[sp + 1: sp + 1 + n].decode()
            buf = buf[sp + 1 + n:]

            seq += 1
            usock.sendto(("%s|%d|%s" % (args.name, seq, text)).encode(), peer_addr)

            reply = make_reply().encode()
            conn.sendall(str(len(reply)).encode() + b" " + reply)
            count += 1
            if args.verbose or count % 15 == 0:
                print("mine:", text, "| other:", reply.decode())


srv = socket.socket()
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind((args.bind, args.tcp))
srv.listen(1)

try:
    while True:
        print("[%s] waiting for BizHawk on %s:%d, UDP in %d, peer %s" %
              (args.name, args.bind, args.tcp, args.udp, args.peer))
        conn, addr = srv.accept()
        print("connected", addr)
        try:
            handle(conn)
            print("BizHawk closed the connection")
        except (ConnectionError, OSError) as e:
            print("connection lost:", e)
        finally:
            conn.close()
except KeyboardInterrupt:
    print("bye")