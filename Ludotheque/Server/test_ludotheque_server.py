"""Tests du serveur Ludothèque : python3 -m unittest -v (depuis ce dossier)."""
import http.client
import io
import json
import os
import plistlib
import shutil
import tempfile
import threading
import unittest
import zipfile
from urllib.parse import quote

import ludotheque_server as srv

TOKEN = "secret-éà"
ICON_BIG = b"\x89PNG\r\n\x1a\n" + b"icon" * 100


def make_ipa(path, name="Super Jeu", bundle="com.exemple.superjeu", version="2.1"):
    info = {
        "CFBundleIdentifier": bundle,
        "CFBundleShortVersionString": version,
        "CFBundleVersion": "42",
        "CFBundleDisplayName": name,
        "MinimumOSVersion": "15.0",
        "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["AppIcon60x60"]}},
    }
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("Payload/Jeu.app/Info.plist", plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
        archive.writestr("Payload/Jeu.app/Jeu", b"\xcf\xfa\xed\xfe" + b"\0" * 100)
        archive.writestr("Payload/Jeu.app/AppIcon60x60@2x.png", ICON_BIG)
        archive.writestr("Payload/Jeu.app/AppIcon60x60.png", b"\x89PNG small")
        archive.writestr("Payload/Jeu.app/Assets/Other.png", b"\x89PNG" + b"x" * 5000)


class ServerTestCase(unittest.TestCase):
    read_only = False

    def setUp(self):
        self.root = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.root, "PS2"))
        os.makedirs(os.path.join(self.root, "iOS"))
        os.makedirs(os.path.join(self.root, "Game Boy Advance", "covers"))
        os.makedirs(os.path.join(self.root, "@eaDir"))
        self.iso = bytes(range(256)) * 400  # 102 400 octets
        with open(os.path.join(self.root, "PS2", "God of War.iso"), "wb") as f:
            f.write(self.iso)
        with open(os.path.join(self.root, "PS2", "God of War.jpg"), "wb") as f:
            f.write(b"\xff\xd8\xff")
        with open(os.path.join(self.root, "Game Boy Advance", "Pokemon_Emeraude.gba"), "wb") as f:
            f.write(b"x" * 10)
        with open(os.path.join(self.root, "Game Boy Advance", "covers", "Pokemon_Emeraude.png"), "wb") as f:
            f.write(b"\x89PNG")
        with open(os.path.join(self.root, "loose.iso"), "wb") as f:
            f.write(b"y" * 5)
        with open(os.path.join(self.root, "notes.txt"), "w") as f:
            f.write("pas un jeu")
        with open(os.path.join(self.root, "@eaDir", "hidden.iso"), "wb") as f:
            f.write(b"z")
        with open(os.path.join(self.root, "partial.iso.part"), "wb") as f:
            f.write(b"z")
        make_ipa(os.path.join(self.root, "iOS", "superjeu_decrypted.ipa"))

        self.server = srv.LudothequeServer(("127.0.0.1", 0), self.root, TOKEN, "Test", self.read_only, quiet=True)
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        shutil.rmtree(self.root)

    def request(self, method, path, body=None, headers=None, auth=True):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
        hdrs = dict(headers or {})
        if auth:
            hdrs["Authorization"] = "Bearer " + TOKEN
        conn.request(method, path, body=body, headers=hdrs)
        resp = conn.getresponse()
        data = resp.read()
        conn.close()
        return resp, data

    def get_json(self, path):
        resp, data = self.request("GET", path)
        self.assertEqual(resp.status, 200, data)
        return json.loads(data)


class LibraryTests(ServerTestCase):
    def test_games_listing_and_platforms(self):
        games = {g["path"]: g for g in self.get_json("/api/games")["games"]}
        self.assertEqual(
            set(games),
            {"PS2/God of War.iso", "Game Boy Advance/Pokemon_Emeraude.gba", "loose.iso", "iOS/superjeu_decrypted.ipa"},
        )
        gow = games["PS2/God of War.iso"]
        self.assertEqual(gow["platform"], "ps2")
        self.assertEqual(gow["kind"], "rom")
        self.assertEqual(gow["size"], len(self.iso))
        self.assertEqual(gow["cover"], "PS2/God of War.jpg")
        self.assertEqual(gow["name"], "God of War")

        poke = games["Game Boy Advance/Pokemon_Emeraude.gba"]
        self.assertEqual(poke["platform"], "gba")
        self.assertEqual(poke["name"], "Pokemon Emeraude")
        self.assertEqual(poke["cover"], "Game Boy Advance/covers/Pokemon_Emeraude.png")

        self.assertEqual(games["loose.iso"]["platform"], "disc")
        self.assertIsNone(games["loose.iso"]["cover"])

        ipa = games["iOS/superjeu_decrypted.ipa"]
        self.assertEqual(ipa["kind"], "ipa")
        self.assertEqual(ipa["platform"], "ios")
        self.assertEqual(ipa["name"], "Super Jeu")
        self.assertEqual(ipa["ipa"]["bundleId"], "com.exemple.superjeu")
        self.assertEqual(ipa["ipa"]["version"], "2.1")

    def test_corrupt_ipa_is_still_listed(self):
        with open(os.path.join(self.root, "iOS", "broken.ipa"), "wb") as f:
            f.write(b"not a zip")
        self.server.library.invalidate()
        games = {g["path"]: g for g in self.get_json("/api/games")["games"]}
        self.assertIsNone(games["iOS/broken.ipa"]["ipa"])
        self.assertEqual(games["iOS/broken.ipa"]["name"], "broken")

    def test_info(self):
        info = self.get_json("/api/info")
        self.assertEqual(info["name"], "Test")
        self.assertEqual(info["gameCount"], 4)
        self.assertTrue(info["uploadsEnabled"])
        self.assertGreater(info["storage"]["total"], 0)

    def test_folders(self):
        folders = self.get_json("/api/folders")["folders"]
        self.assertIn("PS2", folders)
        self.assertIn("iOS", folders)
        self.assertNotIn("@eaDir", folders)
        self.assertNotIn("Game Boy Advance/covers", folders)

    def test_index_page(self):
        resp, data = self.request("GET", "/?token=" + quote(TOKEN), auth=False)
        self.assertEqual(resp.status, 200)
        self.assertIn("God of War", data.decode())
        resp, data = self.request("GET", "/", auth=False)
        self.assertIn("protégé", data.decode())


class SourceTests(ServerTestCase):
    def test_icon_field_and_endpoint(self):
        games = {g["path"]: g for g in self.get_json("/api/games")["games"]}
        ipa = games["iOS/superjeu_decrypted.ipa"]
        self.assertEqual(ipa["icon"], "iOS/superjeu_decrypted.ipa")
        self.assertNotIn("iconEntry", ipa["ipa"])
        self.assertIsNone(games["loose.iso"]["icon"])
        resp, data = self.request("GET", "/icons/" + quote("iOS/superjeu_decrypted.ipa"))
        self.assertEqual(resp.status, 200)
        self.assertEqual(resp.getheader("Content-Type"), "image/png")
        self.assertEqual(data, ICON_BIG)
        resp, _ = self.request("GET", "/icons/" + quote("PS2/God of War.iso"))
        self.assertEqual(resp.status, 404)

    def test_altstore_source(self):
        resp, data = self.request("GET", "/source.json?token=" + quote(TOKEN), auth=False,
                                  headers={"Host": "192.168.1.20:8765"})
        self.assertEqual(resp.status, 200)
        source = json.loads(data)
        self.assertIn("Test", source["name"])
        self.assertEqual(len(source["apps"]), 1)
        app = source["apps"][0]
        self.assertEqual(app["name"], "Super Jeu")
        self.assertEqual(app["bundleIdentifier"], "com.exemple.superjeu")
        expected = "http://192.168.1.20:8765/files/iOS/superjeu_decrypted.ipa?token=" + quote(TOKEN, safe="")
        self.assertEqual(app["downloadURL"], expected)
        self.assertEqual(app["versions"][0]["downloadURL"], expected)
        self.assertEqual(app["versions"][0]["version"], "2.1")
        self.assertEqual(app["versions"][0]["size"], app["size"])
        self.assertTrue(app["iconURL"].startswith("http://192.168.1.20:8765/icons/"))

    def test_source_download_url_works(self):
        source = self.get_json("/source.json")
        url = source["apps"][0]["downloadURL"]
        path = url.split("127.0.0.1:%d" % self.port, 1)[1]
        resp, data = self.request("GET", path, auth=False)
        self.assertEqual(resp.status, 200)
        with zipfile.ZipFile(io.BytesIO(data)) as archive:
            self.assertIn("Payload/Jeu.app/Info.plist", archive.namelist())

    def test_source_requires_token(self):
        resp, _ = self.request("GET", "/source.json", auth=False)
        self.assertEqual(resp.status, 401)


class AuthTests(ServerTestCase):
    def test_missing_token_rejected(self):
        resp, _ = self.request("GET", "/api/games", auth=False)
        self.assertEqual(resp.status, 401)

    def test_query_token_accepted(self):
        resp, _ = self.request("GET", "/api/games?token=" + quote(TOKEN), auth=False)
        self.assertEqual(resp.status, 200)

    def test_wrong_token_rejected(self):
        resp, _ = self.request("GET", "/api/info", headers={"Authorization": "Bearer nope"}, auth=False)
        self.assertEqual(resp.status, 401)


class DownloadTests(ServerTestCase):
    path = "/files/" + quote("PS2/God of War.iso")

    def test_full_download(self):
        resp, data = self.request("GET", self.path)
        self.assertEqual(resp.status, 200)
        self.assertEqual(data, self.iso)
        self.assertEqual(resp.getheader("Accept-Ranges"), "bytes")
        self.assertIn("God%20of%20War.iso", resp.getheader("Content-Disposition"))

    def test_range_download(self):
        resp, data = self.request("GET", self.path, headers={"Range": "bytes=100-199"})
        self.assertEqual(resp.status, 206)
        self.assertEqual(data, self.iso[100:200])
        self.assertEqual(resp.getheader("Content-Range"), "bytes 100-199/%d" % len(self.iso))

    def test_open_and_suffix_ranges(self):
        resp, data = self.request("GET", self.path, headers={"Range": "bytes=102000-"})
        self.assertEqual(data, self.iso[102000:])
        resp, data = self.request("GET", self.path, headers={"Range": "bytes=-50"})
        self.assertEqual(resp.status, 206)
        self.assertEqual(data, self.iso[-50:])

    def test_unsatisfiable_range(self):
        resp, _ = self.request("GET", self.path, headers={"Range": "bytes=999999-"})
        self.assertEqual(resp.status, 416)

    def test_if_range_mismatch_sends_full_file(self):
        resp, data = self.request("GET", self.path, headers={"Range": "bytes=0-9", "If-Range": '"autre"'})
        self.assertEqual(resp.status, 200)
        self.assertEqual(len(data), len(self.iso))

    def test_if_range_match_sends_range(self):
        head, _ = self.request("HEAD", self.path)
        etag = head.getheader("ETag")
        resp, data = self.request("GET", self.path, headers={"Range": "bytes=0-9", "If-Range": etag})
        self.assertEqual(resp.status, 206)
        self.assertEqual(data, self.iso[:10])

    def test_head(self):
        resp, data = self.request("HEAD", self.path)
        self.assertEqual(resp.status, 200)
        self.assertEqual(data, b"")
        self.assertEqual(int(resp.getheader("Content-Length")), len(self.iso))

    def test_path_traversal_rejected(self):
        for bad in ("/files/..%2F..%2Fetc%2Fpasswd", "/files/PS2/../../x", "/files/.ssh/id_rsa", "/files/"):
            resp, _ = self.request("GET", bad)
            self.assertIn(resp.status, (400, 404), bad)

    def test_missing_file(self):
        resp, _ = self.request("GET", "/files/nope.iso")
        self.assertEqual(resp.status, 404)

    def test_keep_alive_multiple_requests(self):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
        headers = {"Authorization": "Bearer " + TOKEN}
        for _ in range(3):
            conn.request("GET", "/api/info", headers=headers)
            resp = conn.getresponse()
            self.assertEqual(resp.status, 200)
            resp.read()
        conn.request("GET", self.path, headers=dict(headers, Range="bytes=0-3"))
        resp = conn.getresponse()
        self.assertEqual(resp.read(), self.iso[:4])
        conn.close()


class UploadTests(ServerTestCase):
    def test_upload_with_content_length(self):
        payload = os.urandom(300000)
        resp, data = self.request("PUT", "/files/" + quote("Depuis iPad/sauvegarde é.sav"), body=payload)
        self.assertEqual(resp.status, 201, data)
        with open(os.path.join(self.root, "Depuis iPad", "sauvegarde é.sav"), "rb") as f:
            self.assertEqual(f.read(), payload)
        leftovers = [n for n in os.listdir(os.path.join(self.root, "Depuis iPad")) if n.endswith(".part")]
        self.assertEqual(leftovers, [])

    def test_uploaded_game_appears_in_library(self):
        self.get_json("/api/games")
        resp, _ = self.request("PUT", "/files/PS2/Nouveau.iso", body=b"abc")
        self.assertEqual(resp.status, 201)
        paths = {g["path"] for g in self.get_json("/api/games")["games"]}
        self.assertIn("PS2/Nouveau.iso", paths)

    def test_upload_chunked(self):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
        conn.putrequest("PUT", "/files/chunked.bin")
        conn.putheader("Authorization", "Bearer " + TOKEN)
        conn.putheader("Transfer-Encoding", "chunked")
        conn.endheaders()
        for piece in (b"hello ", b"chunked ", b"world"):
            conn.send(b"%x\r\n%s\r\n" % (len(piece), piece))
        conn.send(b"0\r\n\r\n")
        resp = conn.getresponse()
        resp.read()
        conn.close()
        self.assertEqual(resp.status, 201)
        with open(os.path.join(self.root, "chunked.bin"), "rb") as f:
            self.assertEqual(f.read(), b"hello chunked world")

    def test_upload_conflict_and_overwrite(self):
        resp, _ = self.request("PUT", "/files/loose.iso", body=b"new")
        self.assertEqual(resp.status, 409)
        resp, _ = self.request("PUT", "/files/loose.iso?overwrite=1", body=b"new")
        self.assertEqual(resp.status, 201)
        with open(os.path.join(self.root, "loose.iso"), "rb") as f:
            self.assertEqual(f.read(), b"new")

    def test_upload_traversal_rejected(self):
        resp, _ = self.request("PUT", "/files/..%2Fevil.txt", body=b"x")
        self.assertEqual(resp.status, 400)
        self.assertFalse(os.path.exists(os.path.join(os.path.dirname(self.root), "evil.txt")))

    def test_upload_requires_auth(self):
        resp, _ = self.request("PUT", "/files/x.bin", body=b"x", auth=False)
        self.assertEqual(resp.status, 401)
        self.assertFalse(os.path.exists(os.path.join(self.root, "x.bin")))


class ReadOnlyTests(ServerTestCase):
    read_only = True

    def test_upload_refused(self):
        resp, _ = self.request("PUT", "/files/x.bin", body=b"x")
        self.assertEqual(resp.status, 403)
        self.assertFalse(self.get_json("/api/info")["uploadsEnabled"])


class ParseRangeTests(unittest.TestCase):
    def test_cases(self):
        self.assertEqual(srv.parse_range("bytes=0-9", 100), (0, 9))
        self.assertEqual(srv.parse_range("bytes=90-200", 100), (90, 99))
        self.assertEqual(srv.parse_range("bytes=-10", 100), (90, 99))
        self.assertEqual(srv.parse_range("bytes=-500", 100), (0, 99))
        self.assertEqual(srv.parse_range("bytes=100-", 100), "unsatisfiable")
        self.assertIsNone(srv.parse_range("bytes=5-1", 100))
        self.assertIsNone(srv.parse_range("bytes=0-1,5-6", 100))
        self.assertIsNone(srv.parse_range("items=0-1", 100))
        self.assertIsNone(srv.parse_range("bytes=abc", 100))


class SafeJoinTests(unittest.TestCase):
    def test_cases(self):
        self.assertEqual(srv.safe_join("/r", "a/b.iso"), os.path.join("/r", "a", "b.iso"))
        self.assertEqual(srv.safe_join("/r", "/a//b.iso"), os.path.join("/r", "a", "b.iso"))
        for bad in ("../x", "a/../../x", ".hidden", "", "a\\..\\x"):
            with self.assertRaises(ValueError, msg=bad):
                srv.safe_join("/r", bad)


if __name__ == "__main__":
    unittest.main()
