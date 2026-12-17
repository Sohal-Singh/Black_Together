import argparse, socket, threading, time

ap = argparse.ArgumentParser()
ap.add_argument("--name", required=True, help="this player's name")
ap.add_argument("--tcp", type=int, required=True, help="port BizHawk connects to")
ap.add_argument("--udp", type=int, required=True, help="port to receive peer packets on")
ap.add_argument("--peer", required=True, help="host:port of the other helper's UDP port")
ap.add_argument("--bind", default="127.0.0.1", help="address for the BizHawk TCP port")
ap.add_argument("--udp-bind", default="127.0.0.1", help="address for UDP (0.0.0.0 for LAN)")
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