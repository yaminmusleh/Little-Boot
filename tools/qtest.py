#!/usr/bin/env python3
"""Headless QEMU test harness: boot, type commands, dump the VGA text screen."""
import socket, subprocess, sys, time, os, re

class QEMU:
    def __init__(self, img, serial="/tmp/serial.log", extra=()):
        self.sock = "/tmp/qmon.sock"
        if os.path.exists(self.sock): os.remove(self.sock)
        if os.path.exists(serial): os.remove(serial)
        self.serial = serial
        self.p = subprocess.Popen(
            ["qemu-system-i386", "-drive", f"format=raw,file={img}", "-display", "none",
             "-serial", f"file:{serial}", "-monitor", f"unix:{self.sock},server,nowait",
             "-no-reboot", *extra], stderr=subprocess.PIPE)
        for _ in range(50):
            if os.path.exists(self.sock): break
            time.sleep(0.1)
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(self.sock)
        self.s.settimeout(2); self._read()
    def _read(self):
        data = b""
        try:
            while True:
                d = self.s.recv(65536)
                if not d: break
                data += d
                if data.rstrip().endswith(b"(qemu)"): break
        except socket.timeout: pass
        return data.decode(errors="replace")
    def cmd(self, c):
        self.s.sendall((c + "\n").encode()); time.sleep(0.05); return self._read()
    def type(self, text, delay=0.12):
        keymap = {" ": "spc", "\n": "ret", "-": "minus", ".": "dot", "=": "equal"}
        for ch in text:
            k = keymap.get(ch, ch)
            self.cmd(f"sendkey {k}"); time.sleep(delay)
    def screen(self):
        out = self.cmd("xp /2000xh 0xb8000")
        words = []
        for line in out.splitlines():
            m = re.match(r"[0-9a-f]+:\s+(.*)", line)
            if m: words += [int(x, 16) for x in m.group(1).split()]
        rows = []
        for r in range(25):
            row = words[r*80:(r+1)*80]
            rows.append("".join(chr(w & 0xFF) if 32 <= (w & 0xFF) < 127 else ("#" if (w&0xFF) else " ") for w in row).rstrip())
        return "\n".join(rows)
    def alive(self): return self.p.poll() is None
    def close(self):
        try: self.cmd("quit")
        except Exception: pass
        try: self.p.wait(timeout=3)
        except Exception: self.p.kill()

if __name__ == "__main__":
    img = sys.argv[1]; cmds = sys.argv[2:]
    q = QEMU(img); time.sleep(1.5)
    for c in cmds:
        if c.startswith("@wait"): time.sleep(float(c[5:])); continue
        if c.startswith("@key "): q.cmd("sendkey " + c[5:]); time.sleep(0.5); continue
        q.type(c + "\n"); time.sleep(0.6)
    print(q.screen()); print("--- serial ---")
    print(open(q.serial, errors="replace").read()); q.close()
