import json
import threading
import unittest
from http.client import RemoteDisconnected
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
from http.server import ThreadingHTTPServer
from server import Store, service

class MockTest(unittest.TestCase):
    def setUp(self):
        self.state=Store()
        self.http=ThreadingHTTPServer(("127.0.0.1",0),service(self.state))
        self.base="http://127.0.0.1:%s"%self.http.server_port
        self.t=threading.Thread(target=self.http.serve_forever,daemon=True); self.t.start()
        self.addCleanup(self.close)
        self.token=self.call("/login",{"user":"demo","password":"lab3"})["token"]
        self.path="/channels/lobby/messages"
    def close(self):
        self.http.shutdown(); self.http.server_close(); self.t.join(); self.state.db.close()
    def call(self,path,body=None):
        headers={"Authorization":"Bearer "+getattr(self,"token",""),"Content-Type":"application/json"}
        r=Request(self.base+path,data=None if body is None else json.dumps(body).encode(),headers=headers)
        with urlopen(r,timeout=4) as resp:
            raw=resp.read()
            return raw if resp.headers["Content-Type"]=="image/png" else json.loads(raw)
    def test_accounts_and_sample_text(self):
        for user in ("demo", "guest", "alice", "bob"):
            session = self.call("/login", {"user": user, "password": "lab3"})
            self.token = session["token"]
            self.assertEqual(self.call(self.path, {"text": "Встреча · 55"})["author"], user)
        messages = self.call(self.path)["messages"]
        self.assertEqual(messages[0]["text"], "Встреча · 55")
        for message in messages[4:]:
            self.assertNotRegex(message["text"], r" · [0-9]+$")

    def test_incoming(self):
        cursor = self.call('/channels')[1]['latestId']
        self.assertEqual(self.state.control('msg gallery bob Hello world'), 'OK')
        page = self.call('/channels/gallery/messages?after=' + str(cursor))['messages']
        self.assertEqual([(m['author'], m['text']) for m in page], [('bob', 'Hello world')])
        self.assertEqual(self.call('/channels')[1]['latestId'], page[0]['id'])

    def test_auth_channels_and_expiry(self):
        with self.assertRaises(HTTPError) as err: self.call("/login",{"user":"demo","password":"bad"})
        self.assertEqual(err.exception.code,401)
        self.assertEqual(len(self.call("/channels")),3)
        self.state.control("empty"); self.assertEqual(self.call("/channels"),[])
        self.state.control("expire")
        with self.assertRaises(HTTPError) as err: self.call("/channels")
        self.assertEqual(err.exception.code,401)
    def test_pages_images_and_delta(self):
        page=self.call(self.path+"?limit=999")
        self.assertEqual(len(page["messages"]),20)
        newest=page["messages"][0]["id"]; ids=set()
        while True:
            batch={m["id"] for m in page["messages"]}
            self.assertFalse(ids.intersection(batch)); ids.update(batch)
            if page["nextBefore"] is None: break
            page=self.call(self.path+"?before="+str(page["nextBefore"]))
        self.assertEqual(len(ids),58)
        sent=self.call(self.path,{"text":"новый текст"})
        self.assertEqual([sent],self.call(self.path+"?after="+str(newest))["messages"])
        self.assertLess(len(self.call("/thumb/hills.png")),len(self.call("/img/hills.png")))
    def test_lost_ack_keeps_exactly_one_post(self):
        self.state.control("lost")
        with self.assertRaises((RemoteDisconnected, URLError)): self.call(self.path,{"text":"уже принято"})
        self.assertEqual(self.call(self.path)["messages"][0]["text"],"уже принято")
        self.assertEqual(self.state.count["POST "+self.path],1)
if __name__=="__main__": unittest.main()
