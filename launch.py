import configparser, os, subprocess, sys, time

FROZEN = getattr(sys, "frozen", False)   # True when running as a PyInstaller .exe
ROOT = os.path.dirname(sys.executable if FROZEN else os.path.abspath(__file__))


def fail(msg):
    print(msg)
    input("Press Enter to close...")   # keeps the window open when double-clicked
    sys.exit(1)


cfg_name = sys.argv[1] if len(sys.argv) > 1 else "config.ini"
cfg = configparser.ConfigParser()
if not cfg.read(os.path.join(ROOT, cfg_name)):
    fail("Cannot read " + cfg_name + " in " + ROOT)


def path(key):
    p = os.path.join(ROOT, cfg["paths"][key])
    if not os.path.isfile(p):
        fail("File not found (check [paths] %s in %s): %s" % (key, cfg_name, p))
    return p


bizhawk, rom, lua = path("bizhawk"), path("rom"), path("lua")
tcp = cfg["network"]["tcp_port"]

if FROZEN:
    helper_cmd = [os.path.join(ROOT, "helper.exe")]
else:
    helper_cmd = [sys.executable, os.path.join(ROOT, "helper.py")]
if not os.path.isfile(helper_cmd[-1]):
    fail("Helper not found: " + helper_cmd[-1])

helper = subprocess.Popen(helper_cmd + [
    "--name", cfg["player"]["name"],
    "--tcp", tcp,
    "--udp", cfg["network"]["udp_port"],
    "--peer", cfg["network"]["peer"],
    "--udp-bind", cfg["network"]["udp_bind"],
    "--udp-bind", cfg["network"]["udp_bind"],
    "--video-dir", os.path.dirname(lua),
])
time.sleep(1.5)   # let the helper start listening before BizHawk connects

try:
    emu = subprocess.Popen([
        bizhawk,
        "--socket_ip=127.0.0.1", "--socket_port=" + tcp,
        "--lua=" + lua,
        rom,
    ], cwd=os.path.dirname(bizhawk))
    emu.wait()
except KeyboardInterrupt:
    pass
finally:
    # /T kills the whole process tree (a one-file .exe starts a child process)
    subprocess.run(["taskkill", "/PID", str(helper.pid), "/T", "/F"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)