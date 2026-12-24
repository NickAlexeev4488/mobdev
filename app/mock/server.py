"""Локальный учебный сервер. Только стандартная библиотека Python 3.9+."""
import argparse
import datetime as dt
import functools
import hashlib
import json
import math
import re
import secrets
import sqlite3
import struct
import sys
import threading
import time
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

USERS = ("demo", "guest", "alice", "bob")
SEED = (("lobby", 58), ("gallery", 26))
AUTHORS = ("Лена", "Илья", "Маша")
CHANNELS = [
    dict(id="lobby", name="Общий", description="Основная группа"),
    dict(id="gallery", name="Фото", description="Фотографии"),
    dict(id="ideas", name="Новая тема", description="Чат пока пуст"),
]
SAMPLES = ["Сверим план на следующую встречу?", "Готовлю наброски к разбору.",
           "Есть идея: сравним две версии.", "Положу материалы в общую подборку.",
           "Спасибо за комментарии!", "Проверили результат на маленьком экране."]
def now():
    return dt.datetime.now(dt.timezone.utc).isoformat()

@functools.lru_cache(maxsize=2)
def landscape(full):
    """Два действительно разных PNG одного пейзажа, без сети и внешних ассетов."""
    w, h = (800, 450) if full else (224, 126)
    rows = bytearray()
    for y in range(h):
        rows.append(0)
        v = y / h
        for x in range(w):
            u = x / w
            c = (int(225-46*v), int(222-42*v), int(195+30*v))
            if (u-.7)**2 + ((v-.27)*h/w)**2 < .056**2: c = (251, 182, 91)
            if v > .53 + .11*math.sin(7*u): c = (105,147,138)
            if v > .64 + .14*math.cos(9*u+.4): c = (64,111,105)
            if v > .82 + .1*math.sin(6*u-1): c = (32,75,78)
            rows.extend(c)
    def chunk(t, data):
        return struct.pack(">I",len(data))+t+data+struct.pack(">I",zlib.crc32(t+data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR",struct.pack(">IIBBBBB",w,h,8,2,0,0,0))
            + chunk(b"IDAT",zlib.compress(rows,6)) + chunk(b"IEND",b""))

class LocalServer(ThreadingHTTPServer):
    allow_reuse_address = False

class Store:
    def __init__(self, path=":memory:"):
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        self.lock = threading.RLock()
        self.mode = set()
        self.count = {}
        self.db.executescript("""
        CREATE TABLE IF NOT EXISTS sessions (digest TEXT PRIMARY KEY, user TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS messages (id INTEGER PRIMARY KEY, channel TEXT, author TEXT,
                                            createdAt TEXT, text TEXT, image TEXT);
        """)
        if not self.db.execute("SELECT COUNT(*) FROM messages").fetchone()[0]:
            start = dt.datetime.now(dt.timezone.utc) - dt.timedelta(hours=3)
            for c, n in SEED:
                for i in range(1, n+1):
                    pic = (i in (11, 26, 58))
                    self.db.execute("INSERT INTO messages(channel,author,createdAt,text,image) VALUES(?,?,?,?,?)",
                                    (c, AUTHORS[i % len(AUTHORS)], (start+dt.timedelta(minutes=i)).isoformat(),
                                     "Этюд: холмы на закате." if pic else SAMPLES[i % len(SAMPLES)],
                                     "hills.png" if pic else None))
        else:
            for channel, size in SEED:
                for i in range(1, size + 1):
                    sample = SAMPLES[i % len(SAMPLES)]
                    self.db.execute(
                        "UPDATE messages SET text=? WHERE channel=? AND author=? AND text=? AND image IS NULL",
                        (sample, channel, AUTHORS[i % len(AUTHORS)], f"{sample} · {i}"))
        self.db.commit()

    def control(self, cmd):
        with self.lock:
            if cmd.startswith("msg "):
                parts = cmd.split(maxsplit=3)
                if len(parts) != 4 or parts[1] not in {c['id'] for c in CHANNELS} or parts[2] not in USERS:
                    return "msg lobby|gallery|ideas demo|guest|alice|bob text"
                _, channel, user, text = parts
                self.db.execute("INSERT INTO messages(channel,author,createdAt,text) VALUES(?,?,?,?)",
                                (channel, user, now(), text))
                self.db.commit()
                return "OK"
            if cmd == "reset": self.mode.clear()
            elif cmd == "expire":
                self.db.execute("DELETE FROM sessions")
                self.db.commit()
            elif cmd == "stats": return json.dumps(self.count, ensure_ascii=False)
            elif cmd in ("offline","lost","delay","empty","error","image-error"):
                self.mode.add(cmd)
            else: return "msg gallery bob Hello | offline | lost | delay | empty | error | image-error | expire | stats | reset"
        return "OK"

def service(store):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args): pass  # Никогда не пишем логины, пароли и токены.
        def reply(self, status, data=None, mime="application/json; charset=utf-8"):
            raw = data if isinstance(data, bytes) else (json.dumps(data,ensure_ascii=False).encode() if data is not None else b"")
            self.send_response(status)
            origin = self.headers.get("Origin", "")
            if re.fullmatch(r"https?://(localhost|127\.0\.0\.1)(:\d+)?", origin):
                self.send_header("Access-Control-Allow-Origin",origin)
                self.send_header("Vary","Origin")
            self.send_header("Access-Control-Allow-Headers","Content-Type, Authorization")
            self.send_header("Access-Control-Allow-Methods","GET, POST, OPTIONS")
            self.send_header("Cache-Control","no-store")
            self.send_header("Content-Type",mime)
            self.send_header("Content-Length",str(len(raw)))
            self.end_headers()
            if raw:
                try: self.wfile.write(raw)
                except (ConnectionResetError,BrokenPipeError): pass
        def do_OPTIONS(self): self.reply(204)
        def do_GET(self): self.handle_api("GET")
        def do_POST(self): self.handle_api("POST")
        def handle_api(self, method):
            url = urlsplit(self.path)
            path = url.path
            with store.lock:
                key = method+" "+path
                store.count[key] = store.count.get(key,0)+1
                modes = store.mode.copy()
                for flag in ["delay","error"]:
                    store.mode.discard(flag)
            if "delay" in modes: time.sleep(2)
            if "offline" in modes: self.close_connection = True; return
            if "error" in modes: self.reply(503); return
            try:
                payload = {}
                if method == "POST":
                    length = int(self.headers.get("Content-Length","0"))
                    if not 0 < length <= 262144: self.reply(400); return
                    payload = json.loads(self.rfile.read(length))
                    if not isinstance(payload,dict): raise ValueError()
                with store.lock:
                    if method == "POST" and path == "/login":
                        user = payload.get("user")
                        if user not in USERS or payload.get("password") != "lab3":
                            self.reply(401); return
                        token = secrets.token_urlsafe(32)
                        store.db.execute("INSERT INTO sessions VALUES(?,?)",(self.digest(token),user))
                        store.db.commit()
                        self.reply(200,dict(user=user,token=token)); return
                    header = self.headers.get("Authorization","")
                    rec = store.db.execute("SELECT user FROM sessions WHERE digest=?",(self.digest(header[7:]),)).fetchone() if header.startswith("Bearer ") else None
                    if not rec: self.reply(401); return
                    if method == "GET" and path == "/channels":
                        tips = dict(store.db.execute("SELECT channel, MAX(id) FROM messages GROUP BY channel"))
                        self.reply(200, [] if "empty" in modes else
                                   [dict(c, latestId=tips.get(c["id"], 0)) for c in CHANNELS])
                        return
                    if method == "GET" and path in ("/thumb/hills.png","/img/hills.png"):
                        if "image-error" in store.mode:
                            store.mode.discard("image-error"); self.reply(503); return
                        self.reply(200,landscape(path.startswith("/img/")),"image/png"); return
                    match = re.fullmatch(r"/channels/(lobby|gallery|ideas)/messages",path)
                    if not match: self.reply(404); return
                    channel = match[1]
                    fields = "id,author,createdAt,text,image"
                    if method == "POST":
                        text = payload.get("text")
                        if not isinstance(text,str) or not text.strip(): self.reply(400); return
                        sid = store.db.execute("INSERT INTO messages(channel,author,createdAt,text) VALUES(?,?,?,?)",(channel,rec[0],now(),text)).lastrowid
                        store.db.commit()
                        if "lost" in store.mode:
                            store.mode.discard("lost"); self.close_connection = True; return
                        self.reply(201,dict(store.db.execute("SELECT "+fields+" FROM messages WHERE id=?",(sid,)).fetchone())); return
                    query = parse_qs(url.query)
                    limit = min(20,max(1,int(query.get("limit",["20"])[0])))
                    before = query.get("before"); after = query.get("after")
                    if before and after: self.reply(400); return
                    cond, args, order = "",[channel],"DESC"
                    if before: cond=" AND id<?"; args.append(int(before[0]))
                    if after: cond=" AND id>?"; args.append(int(after[0])); order="ASC"
                    rows = store.db.execute("SELECT "+fields+" FROM messages WHERE channel=?"+cond+" ORDER BY id "+order+" LIMIT ?",[*args,limit+1]).fetchall()
                    page = [dict(r) for r in rows[:limit]]
                    cursor = page[-1]["id"] if not after and len(rows)>limit else None
                    self.reply(200,dict(messages=page,nextBefore=cursor))
            except (ValueError,TypeError,UnicodeDecodeError):
                self.reply(400)
        @staticmethod
        def digest(token): return hashlib.sha256(token.encode()).hexdigest()
    return Handler

def main():
    sys.stdout.reconfigure(encoding='utf-8', errors='backslashreplace')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port",type=int,default=8083)
    parser.add_argument("--db",default=str(Path(__file__).with_name("demo.sqlite")))
    args = parser.parse_args()
    state = Store(args.db)
    server = LocalServer(("127.0.0.1",args.port),service(state))
    print(f"Mock: http://127.0.0.1:{server.server_port} | {', '.join(USERS)} / lab3", flush=True)
    print("Команды в этом терминале:",state.control("help"),flush=True)
    def console():
        while True:
            try: line=input()
            except (EOFError,KeyboardInterrupt): return
            print(state.control(line.strip()),flush=True)
    threading.Thread(target=console,daemon=True).start()
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally: server.server_close()
if __name__ == "__main__": main()
