import configparser, os, subprocess, sys, time

ROOT = os.path.dirname(os.path.abspath(__file__))
cfg_name = sys.argv[1] if len(sys.argv) > 1 else "config.ini"

cfg = configparser.ConfigParser()
if not cfg.read(os.path.join(ROOT, cfg_name)):
    sys.exit("Cannot read " + cfg_name)

def path(key):
    p = os.path.join(ROOT, cfg["paths"][key])
    if not os.path.isfile(p):
        sys.exit("File not found (check [paths] %s): %s" % (key, p))
    return p

bizhawk, rom, lua = path("bizhawk"), path("rom"), path("lua")
tcp = cfg["network"]["tcp_port"]

helper = subprocess.Popen([
    sys.executable, os.path.join(ROOT, "helper.py"),
    "--name", cfg["player"]["name"],
    "--tcp", tcp,
    "--udp", cfg["network"]["udp_port"],
    "--peer", cfg["network"]["peer"],
    "--udp-bind", cfg["network"]["udp_bind"],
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
    helper.terminate()