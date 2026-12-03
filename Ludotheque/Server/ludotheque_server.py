#!/usr/bin/env python3
"""Ludothèque — serveur de jeux pour iPad.

Expose un dossier de jeux (IPA, ISO, ROM…) stocké sur ton serveur pour l'app
Ludothèque sur iPad : liste des jeux, téléchargement reprenable (HTTP Range) et
envoi de fichiers depuis l'iPad vers le serveur.

Aucune dépendance : uniquement la bibliothèque standard de Python 3.8+.

    python3 ludotheque_server.py --root /chemin/vers/Jeux --token monmotdepasse
"""
from __future__ import annotations

import argparse
import hmac
import html
import json
import mimetypes
import os
import plistlib
import shutil
import socket
import stat
import sys
import threading
import time
import zipfile
from email.utils import formatdate, parsedate_to_datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, quote, unquote, urlsplit

VERSION = "1.0.0"
DEFAULT_PORT = 8765
CHUNK = 1024 * 1024
SCAN_TTL = 5.0  # secondes pendant lesquelles un scan de la bibliothèque est réutilisé

PLATFORM_NAMES = {
    "ios": "iOS / iPadOS (IPA)",
    "ps1": "PlayStation",
    "ps2": "PlayStation 2",
    "psp": "PSP",
    "gamecube": "GameCube",
    "wii": "Wii",
    "switch": "Nintendo Switch",
    "3ds": "Nintendo 3DS",
    "nds": "Nintendo DS",
    "gba": "Game Boy Advance",
    "gb": "Game Boy",
    "gbc": "Game Boy Color",
    "nes": "NES",
    "snes": "Super Nintendo",
    "n64": "Nintendo 64",
    "megadrive": "Mega Drive",
    "dreamcast": "Dreamcast",
    "saturn": "Saturn",
    "disc": "Image disque",
    "archive": "Archive",
}

# Extension -> plateforme par défaut (le nom du dossier parent peut la préciser).
EXTENSIONS = {
    ".ipa": "ios",
    ".tipa": "ios",
    ".iso": "disc",
    ".chd": "disc",
    ".cso": "psp",
    ".pbp": "psp",
    ".rvz": "gamecube",
    ".gcm": "gamecube",
    ".gcz": "gamecube",
    ".wbfs": "wii",
    ".wia": "wii",
    ".nsp": "switch",
    ".xci": "switch",
    ".3ds": "3ds",
    ".cia": "3ds",
    ".cci": "3ds",
    ".cxi": "3ds",
    ".nds": "nds",
    ".gba": "gba",
    ".gb": "gb",
    ".gbc": "gbc",
    ".nes": "nes",
    ".sfc": "snes",
    ".smc": "snes",
    ".n64": "n64",
    ".z64": "n64",
    ".v64": "n64",
    ".md": "megadrive",
    ".gen": "megadrive",
    ".smd": "megadrive",
    ".cdi": "dreamcast",
    ".zip": "archive",
    ".7z": "archive",
}

# Noms de dossiers reconnus (en minuscules, sans espaces, tirets ni underscores).
FOLDER_ALIASES = {
    "ios": "ios", "ipa": "ios", "ipas": "ios", "ipados": "ios", "apps": "ios",
    "ps1": "ps1", "psx": "ps1", "psone": "ps1", "playstation": "ps1", "playstation1": "ps1",
    "ps2": "ps2", "playstation2": "ps2",
    "psp": "psp",
    "gc": "gamecube", "ngc": "gamecube", "gamecube": "gamecube",
    "wii": "wii",
    "switch": "switch", "ns": "switch", "nintendoswitch": "switch",
    "3ds": "3ds", "n3ds": "3ds", "nintendo3ds": "3ds",
    "nds": "nds", "ds": "nds", "nintendods": "nds",
    "gba": "gba", "gameboyadvance": "gba",
    "gb": "gb", "gameboy": "gb",
    "gbc": "gbc", "gameboycolor": "gbc",
    "nes": "nes", "famicom": "nes",
    "snes": "snes", "sfc": "snes", "supernintendo": "snes", "superfamicom": "snes",
    "n64": "n64", "nintendo64": "n64",
    "megadrive": "megadrive", "genesis": "megadrive", "md": "megadrive",
    "dreamcast": "dreamcast", "dc": "dreamcast",
    "saturn": "saturn",
}

IMAGE_EXTENSIONS = (".jpg", ".jpeg", ".png", ".webp")
COVER_FOLDERS = ("covers", "_covers", "Covers", "jaquettes")
IGNORED_NAMES = {
    "@eaDir", "#recycle", "#snapshot", "$RECYCLE.BIN", "System Volume Information",
    "lost+found", "Thumbs.db", "desktop.ini",
}


def is_ignored(name: str) -> bool:
    return name.startswith(".") or name in IGNORED_NAMES or name.endswith(".part")


def folder_platform(name: str) -> str | None:
    key = name.lower().replace(" ", "").replace("-", "").replace("_", "")
    return FOLDER_ALIASES.get(key)


def safe_join(root: str, rel: str) -> str:
    """Construit un chemin sous `root` en refusant toute tentative d'en sortir."""
    clean = []
    for part in rel.replace("\\", "/").split("/"):
        if part in ("", "."):
            continue
        if part == ".." or part.startswith(".") or "\x00" in part:
            raise ValueError("chemin invalide")
        if os.name == "nt" and ":" in part:
            raise ValueError("chemin invalide")
        clean.append(part)
    if not clean:
        raise ValueError("chemin vide")
    return os.path.join(root, *clean)


def read_ipa_info(path: str) -> dict | None:
    """Lit l'Info.plist d'une IPA (nom, identifiant, version…)."""
    try:
        with zipfile.ZipFile(path) as archive:
            for entry in archive.infolist():
                parts = entry.filename.split("/")
                if (
                    len(parts) == 3
                    and parts[0] == "Payload"
                    and parts[1].endswith(".app")
                    and parts[2] == "Info.plist"
                    and entry.file_size < 8 * 1024 * 1024
                ):
                    info = plistlib.loads(archive.read(entry))
                    if not isinstance(info, dict):
                        return None

                    def text(key: str) -> str | None:
                        value = info.get(key)
                        return str(value) if value is not None else None

                    return {
                        "bundleId": text("CFBundleIdentifier"),
                        "version": text("CFBundleShortVersionString"),
                        "build": text("CFBundleVersion"),
                        "minOS": text("MinimumOSVersion"),
                        "displayName": text("CFBundleDisplayName") or text("CFBundleName"),
                        "iconEntry": find_icon_entry(archive, "/".join(parts[:2]) + "/", info),
                    }
    except Exception:  # IPA corrompue ou illisible : on l'affiche quand même
        return None
    return None


def find_icon_entry(archive: zipfile.ZipFile, app_dir: str, info: dict) -> str | None:
    """Trouve la plus grande icône PNG à la racine du .app (ex. AppIcon60x60@2x.png)."""
    prefixes = set()
    for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
        icons = info.get(key)
        if isinstance(icons, dict):
            primary = icons.get("CFBundlePrimaryIcon")
            if isinstance(primary, dict):
                for name in primary.get("CFBundleIconFiles") or []:
                    prefixes.add(str(name))
                if primary.get("CFBundleIconName"):
                    prefixes.add(str(primary["CFBundleIconName"]))
    for name in info.get("CFBundleIconFiles") or []:
        prefixes.add(str(name))
    if info.get("CFBundleIconFile"):
        prefixes.add(os.path.splitext(str(info["CFBundleIconFile"]))[0])
    prefixes.update(("AppIcon", "Icon"))

    best = None
    for entry in archive.infolist():
        name = entry.filename
        if not name.startswith(app_dir) or not name.lower().endswith(".png"):
            continue
        base = name[len(app_dir):]
        if "/" in base or not any(base.startswith(prefix) for prefix in prefixes):
            continue
        if best is None or entry.file_size > best.file_size:
            best = entry
    return best.filename if best else None


class Library:
    """Parcourt le dossier racine et décrit les jeux trouvés."""

    def __init__(self, root: str):
        self.root = root
        self._lock = threading.Lock()
        self._ipa_cache: dict[str, tuple[float, int, dict | None]] = {}
        self._games: list[dict] = []
        self._scanned_at = 0.0

    def games(self) -> list[dict]:
        with self._lock:
            if time.monotonic() - self._scanned_at > SCAN_TTL:
                self._games = self._scan()
                self._scanned_at = time.monotonic()
            return self._games

    def invalidate(self):
        with self._lock:
            self._scanned_at = 0.0

    def _cover_for(self, dirpath: str, stem: str, names: set[str]) -> str | None:
        for ext in IMAGE_EXTENSIONS:
            for candidate in (stem + ext, stem + ext.upper()):
                if candidate in names:
                    return self._rel(os.path.join(dirpath, candidate))
        for folder in COVER_FOLDERS:
            sub = os.path.join(dirpath, folder)
            if not os.path.isdir(sub):
                continue
            for ext in IMAGE_EXTENSIONS:
                candidate = os.path.join(sub, stem + ext)
                if os.path.isfile(candidate):
                    return self._rel(candidate)
        return None

    def _rel(self, full: str) -> str:
        return os.path.relpath(full, self.root).replace(os.sep, "/")

    def ipa_details(self, full: str) -> dict | None:
        """Infos d'une IPA (avec l'entrée de son icône), depuis le cache si possible."""
        try:
            st = os.stat(full)
        except OSError:
            return None
        if not stat.S_ISREG(st.st_mode):
            return None
        with self._lock:
            return self._ipa_info(full, st)

    def _ipa_info(self, full: str, st: os.stat_result) -> dict | None:
        cached = self._ipa_cache.get(full)
        if cached and cached[0] == st.st_mtime and cached[1] == st.st_size:
            return cached[2]
        info = read_ipa_info(full)
        self._ipa_cache[full] = (st.st_mtime, st.st_size, info)
        return info

    def _scan(self) -> list[dict]:
        games = []
        seen_dirs = set()
        for dirpath, dirnames, filenames in os.walk(self.root, followlinks=True):
            real = os.path.realpath(dirpath)
            if real in seen_dirs:  # protège contre les boucles de liens symboliques
                dirnames[:] = []
                continue
            seen_dirs.add(real)
            dirnames[:] = sorted(d for d in dirnames if not is_ignored(d) and d not in COVER_FOLDERS)
            names = set(filenames)
            rel_dir = os.path.relpath(dirpath, self.root)
            ancestors = [] if rel_dir == "." else rel_dir.replace(os.sep, "/").split("/")
            for filename in sorted(filenames, key=str.lower):
                if is_ignored(filename):
                    continue
                stem, ext = os.path.splitext(filename)
                base_platform = EXTENSIONS.get(ext.lower())
                if base_platform is None:
                    continue
                full = os.path.join(dirpath, filename)
                try:
                    st = os.stat(full)
                except OSError:
                    continue
                if not stat.S_ISREG(st.st_mode):
                    continue

                platform = base_platform
                if base_platform != "ios":
                    for folder in reversed(ancestors):
                        found = folder_platform(folder)
                        if found and found != "ios":
                            platform = found
                            break

                rel = self._rel(full)
                details = self._ipa_info(full, st) if base_platform == "ios" else None
                ipa = {k: v for k, v in details.items() if k != "iconEntry"} if details else None
                name = (ipa or {}).get("displayName") or stem.replace("_", " ").strip() or filename
                games.append({
                    "id": rel,
                    "name": name,
                    "file": filename,
                    "path": rel,
                    "folder": "/".join(ancestors),
                    "size": st.st_size,
                    "platform": platform,
                    "platformName": PLATFORM_NAMES.get(platform, platform),
                    "kind": "ipa" if base_platform == "ios" else "rom",
                    "modified": st.st_mtime,
                    "cover": self._cover_for(dirpath, stem, names),
                    "icon": rel if details and details.get("iconEntry") else None,
                    "ipa": ipa,
                })
        games.sort(key=lambda g: (g["name"].lower(), g["path"]))
        return games

    def folders(self, max_depth: int = 3) -> list[str]:
        result = []
        for dirpath, dirnames, _ in os.walk(self.root):
            rel = os.path.relpath(dirpath, self.root)
            depth = 0 if rel == "." else rel.count(os.sep) + 1
            dirnames[:] = sorted(d for d in dirnames if not is_ignored(d) and d not in COVER_FOLDERS)
            if depth >= max_depth:
                dirnames[:] = []
            if rel != ".":
                result.append(rel.replace(os.sep, "/"))
        return sorted(result, key=str.lower)


def parse_range(header: str, size: int):
    """Renvoie (début, fin) inclusifs, "unsatisfiable", ou None si l'en-tête est ignoré."""
    header = header.strip()
    if not header.lower().startswith("bytes="):
        return None
    spec = header[6:].strip()
    if "," in spec:  # plages multiples non gérées : on renvoie le fichier entier
        return None
    start_s, sep, end_s = spec.partition("-")
    if not sep:
        return None
    start_s, end_s = start_s.strip(), end_s.strip()
    try:
        if start_s == "":
            suffix = int(end_s)
            if suffix <= 0 or size == 0:
                return "unsatisfiable"
            return max(0, size - suffix), size - 1
        start = int(start_s)
        end = int(end_s) if end_s else size - 1
    except ValueError:
        return None
    if start < 0 or (end_s and end < start):
        return None
    if start >= size:
        return "unsatisfiable"
    return start, min(end, size - 1)


class Handler(BaseHTTPRequestHandler):
    server_version = "Ludotheque/" + VERSION
    protocol_version = "HTTP/1.1"

    # --- utilitaires -------------------------------------------------------

    def log_message(self, fmt, *args):
        if not self.server.quiet:
            sys.stderr.write("%s  %s  %s\n" % (time.strftime("%H:%M:%S"), self.address_string(), fmt % args))

    def send_json(self, obj, status=200, close=False, headers=None):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for key, value in (headers or {}).items():
            self.send_header(key, value)
        if close:
            self.send_header("Connection", "close")
            self.close_connection = True
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def send_error_json(self, status, message, close=False, headers=None):
        self.send_json({"error": message}, status=status, close=close, headers=headers)

    def authorized(self, query) -> bool:
        token = self.server.token
        if not token:
            return True
        expected = token.encode("utf-8")
        auth = self.headers.get("Authorization", "")
        if auth.startswith("Bearer ") and hmac.compare_digest(auth[7:].strip().encode("utf-8"), expected):
            return True
        given = query.get("token", [""])[0]
        return bool(given) and hmac.compare_digest(given.encode("utf-8"), expected)

    # --- routage -----------------------------------------------------------

    def do_GET(self):
        self.route()

    def do_HEAD(self):
        self.route()

    def do_PUT(self):
        self.route()

    def route(self):
        url = urlsplit(self.path)
        query = parse_qs(url.query)
        path = url.path
        is_upload = self.command == "PUT"

        if path in ("/", "/index.html") and not is_upload:
            return self.send_index(query)
        if not self.authorized(query):
            return self.send_error_json(
                401, "Mot de passe (jeton) invalide ou manquant.",
                close=is_upload, headers={"WWW-Authenticate": 'Bearer realm="Ludotheque"'},
            )
        if path.startswith("/files/"):
            rel = unquote(path[len("/files/"):])
            if is_upload:
                return self.receive_file(rel, query)
            return self.send_file(rel)
        if is_upload:
            return self.send_error_json(405, "Méthode non autorisée.", close=True)
        if path == "/api/info":
            return self.send_info()
        if path == "/api/games":
            return self.send_json({"games": self.server.library.games()})
        if path == "/api/folders":
            return self.send_json({"folders": self.server.library.folders()})
        if path in ("/source.json", "/api/source"):
            return self.send_source(query)
        if path.startswith("/icons/"):
            return self.send_icon(unquote(path[len("/icons/"):]))
        return self.send_error_json(404, "Introuvable.")

    # --- API ---------------------------------------------------------------

    def send_info(self):
        usage = shutil.disk_usage(self.server.root)
        self.send_json({
            "name": self.server.display_name,
            "version": VERSION,
            "storage": {"total": usage.total, "free": usage.free},
            "gameCount": len(self.server.library.games()),
            "uploadsEnabled": not self.server.read_only,
        })

    def public_base(self) -> str:
        """Adresse du serveur telle que l'iPad la voit (en-tête Host)."""
        scheme = self.headers.get("X-Forwarded-Proto", "http").split(",")[0].strip() or "http"
        host = self.headers.get("X-Forwarded-Host") or self.headers.get("Host")
        if not host:
            address, port = self.server.server_address[:2]
            host = "%s:%d" % (address, port)
        return "%s://%s" % (scheme, host.split(",")[0].strip())

    def send_source(self, query):
        """Source au format AltStore/SideStore (lue aussi par FlareStore, Feather, ESign…)."""
        base = self.public_base()
        suffix = "?token=" + quote(self.server.token, safe="") if self.server.token else ""
        apps = []
        for game in self.server.library.games():
            if game["kind"] != "ipa":
                continue
            ipa = game.get("ipa") or {}
            bundle_id = ipa.get("bundleId") or "ludotheque." + "".join(
                c if c.isalnum() else "-" for c in game["path"].lower())
            version = ipa.get("version") or "1.0"
            date = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(game["modified"]))
            download = "%s/files/%s%s" % (base, quote(game["path"]), suffix)
            icon = None
            if game.get("icon"):
                icon = "%s/icons/%s%s" % (base, quote(game["icon"]), suffix)
            elif game.get("cover"):
                icon = "%s/files/%s%s" % (base, quote(game["cover"]), suffix)
            description = "%s · %s sur %s" % (game["file"], human_size(game["size"]), self.server.display_name)
            entry = {
                "name": game["name"],
                "bundleIdentifier": bundle_id,
                "developerName": "Ludothèque",
                "subtitle": game["file"],
                "localizedDescription": description,
                "category": "games",
                "tintColor": "6C5CE7",
                "versions": [{
                    "version": version,
                    "buildVersion": ipa.get("build") or version,
                    "date": date,
                    "localizedDescription": description,
                    "downloadURL": download,
                    "size": game["size"],
                    "minOSVersion": ipa.get("minOS") or "14.0",
                }],
                "appPermissions": {"entitlements": [], "privacy": {}},
                # Champs « historiques » pour les clients qui lisent l'ancien format.
                "version": version,
                "versionDate": date,
                "versionDescription": description,
                "downloadURL": download,
                "size": game["size"],
                "screenshotURLs": [],
            }
            if icon:
                entry["iconURL"] = icon
            apps.append(entry)
        self.send_json({
            "name": "Ludothèque · %s" % self.server.display_name,
            "identifier": "ludotheque.%s" % "".join(
                c if c.isalnum() else "-" for c in self.server.display_name.lower()),
            "subtitle": "Les IPA de ton serveur de jeux",
            "description": "Jeux iOS stockés sur %s, servis par Ludothèque." % self.server.display_name,
            "tintColor": "6C5CE7",
            "website": base + "/",
            "apps": apps,
            "news": [],
        })

    def send_icon(self, rel):
        """Icône d'une IPA, extraite à la volée (PNG au format iOS)."""
        try:
            full = safe_join(self.server.root, rel)
        except ValueError:
            return self.send_error_json(400, "Chemin invalide.")
        if not full.lower().endswith((".ipa", ".tipa")):
            return self.send_error_json(404, "Pas une IPA.")
        details = self.server.library.ipa_details(full)
        entry = (details or {}).get("iconEntry")
        if not entry:
            return self.send_error_json(404, "Aucune icône dans cette IPA.")
        try:
            with zipfile.ZipFile(full) as archive:
                data = archive.read(entry)
        except (OSError, KeyError, zipfile.BadZipFile):
            return self.send_error_json(404, "Icône illisible.")
        self.send_response(200)
        self.send_header("Content-Type", "image/png")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "private, max-age=86400")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def send_file(self, rel):
        try:
            full = safe_join(self.server.root, rel)
        except ValueError:
            return self.send_error_json(400, "Chemin invalide.")
        try:
            handle = open(full, "rb")
        except (FileNotFoundError, NotADirectoryError, IsADirectoryError):
            return self.send_error_json(404, "Fichier introuvable.")
        except PermissionError:
            return self.send_error_json(403, "Accès refusé par le système de fichiers.")
        with handle:
            st = os.fstat(handle.fileno())
            if not stat.S_ISREG(st.st_mode):
                return self.send_error_json(404, "Fichier introuvable.")
            size = st.st_size
            etag = '"%x-%x"' % (int(st.st_mtime), size)
            last_modified = formatdate(st.st_mtime, usegmt=True)

            start, end, status = 0, size - 1, 200
            range_header = self.headers.get("Range")
            if range_header and self._if_range_matches(etag, st.st_mtime):
                parsed = parse_range(range_header, size)
                if parsed == "unsatisfiable":
                    return self.send_error_json(416, "Plage demandée invalide.",
                                                headers={"Content-Range": "bytes */%d" % size})
                if parsed is not None:
                    start, end = parsed
                    status = 206
            length = max(0, end - start + 1)

            content_type = mimetypes.guess_type(full)[0] or "application/octet-stream"
            if full.lower().endswith((".ipa", ".tipa")):
                content_type = "application/octet-stream"
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(length))
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("ETag", etag)
            self.send_header("Last-Modified", last_modified)
            if status == 206:
                self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
            if content_type.startswith("image/"):
                self.send_header("Cache-Control", "private, max-age=3600")
            else:
                filename = os.path.basename(full)
                self.send_header("Content-Disposition", "attachment; filename*=UTF-8''" + quote(filename))
            self.end_headers()
            if self.command == "HEAD" or length == 0:
                return
            try:
                self.connection.sendfile(handle, start, length)
            except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError, socket.timeout):
                self.close_connection = True  # téléchargement annulé côté iPad

    def _if_range_matches(self, etag, mtime) -> bool:
        if_range = self.headers.get("If-Range")
        if not if_range:
            return True
        if_range = if_range.strip()
        if if_range.startswith('"') or if_range.startswith("W/"):
            return if_range == etag
        try:
            return int(parsedate_to_datetime(if_range).timestamp()) >= int(mtime)
        except (TypeError, ValueError):
            return False

    def receive_file(self, rel, query):
        if self.server.read_only:
            return self.send_error_json(403, "L'envoi de fichiers est désactivé sur ce serveur.", close=True)
        try:
            full = safe_join(self.server.root, rel)
        except ValueError:
            return self.send_error_json(400, "Chemin invalide.", close=True)
        overwrite = query.get("overwrite", ["0"])[0].lower() in ("1", "true", "yes", "oui")
        if os.path.isdir(full):
            return self.send_error_json(409, "Un dossier porte déjà ce nom.", close=True)
        if os.path.exists(full) and not overwrite:
            return self.send_error_json(409, "Un fichier du même nom existe déjà sur le serveur.", close=True)

        chunked = "chunked" in self.headers.get("Transfer-Encoding", "").lower()
        length_header = self.headers.get("Content-Length")
        if not chunked:
            try:
                length = int(length_header)
                if length < 0:
                    raise ValueError
            except (TypeError, ValueError):
                return self.send_error_json(411, "En-tête Content-Length manquant.", close=True)
            parent = os.path.dirname(full)
            free = shutil.disk_usage(parent if os.path.isdir(parent) else self.server.root).free
            if length > free:
                return self.send_error_json(507, "Pas assez d'espace libre sur le serveur.", close=True)

        os.makedirs(os.path.dirname(full), exist_ok=True)
        temp = "%s.%d-%d.part" % (full, os.getpid(), threading.get_ident())
        try:
            with open(temp, "wb") as out:
                received = self._read_chunked(out) if chunked else self._read_exact(out, length)
            os.replace(temp, full)
        except Exception:
            try:
                os.remove(temp)
            except OSError:
                pass
            self.close_connection = True
            return
        self.server.library.invalidate()
        self.send_json({"path": rel, "size": received}, status=201)

    def _read_exact(self, out, length):
        remaining = length
        while remaining:
            chunk = self.rfile.read(min(CHUNK, remaining))
            if not chunk:
                raise ConnectionError("envoi interrompu")
            out.write(chunk)
            remaining -= len(chunk)
        return length

    def _read_chunked(self, out):
        total = 0
        while True:
            line = self.rfile.readline(65537)
            if not line:
                raise ConnectionError("envoi interrompu")
            size = int(line.split(b";", 1)[0].strip() or b"0", 16)
            if size == 0:
                while self.rfile.readline(65537) not in (b"\r\n", b"\n", b""):
                    pass
                return total
            total += self._read_exact(out, size)
            self.rfile.readline()

    # --- page web de contrôle ----------------------------------------------

    def send_index(self, query):
        token_q = query.get("token", [""])[0]
        if not self.authorized(query):
            body = PAGE % {
                "title": "Ludothèque",
                "content": '<form><p>Ce serveur est protégé.</p>'
                           '<input type="password" name="token" placeholder="Mot de passe">'
                           '<button>Entrer</button></form>',
            }
        else:
            suffix = "?token=" + quote(token_q) if token_q else ""
            games = self.server.library.games()
            usage = shutil.disk_usage(self.server.root)
            rows = []
            for game in games:
                rows.append(
                    '<tr><td><a href="/files/%s%s">%s</a></td><td>%s</td><td class="n">%s</td></tr>' % (
                        quote(game["path"]), suffix, html.escape(game["name"]),
                        html.escape(game["platformName"]), human_size(game["size"]),
                    )
                )
            content = (
                "<p>%d jeux · %s libres sur %s</p>" % (len(games), human_size(usage.free), human_size(usage.total))
                + "<table><tr><th>Jeu</th><th>Plateforme</th><th>Taille</th></tr>%s</table>" % "".join(rows)
            )
            body = PAGE % {"title": html.escape(self.server.display_name), "content": content}
        data = body.encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)


PAGE = """<!doctype html><html lang="fr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>%(title)s</title><style>
body{font-family:-apple-system,system-ui,sans-serif;max-width:900px;margin:2rem auto;padding:0 1rem;color:#222}
table{border-collapse:collapse;width:100%%}td,th{padding:.45rem .6rem;border-bottom:1px solid #ddd;text-align:left}
.n{text-align:right;white-space:nowrap}a{color:#5b4bdb}input,button{font-size:1rem;padding:.4rem .6rem}
</style></head><body><h1>🎮 %(title)s</h1>%(content)s
<p style="color:#888">Ludothèque %(version)s — ouvre l'app Ludothèque sur ton iPad pour jouer.</p></body></html>
""".replace("%(version)s", VERSION)


def human_size(size: float) -> str:
    for unit in ("o", "Ko", "Mo", "Go", "To"):
        if size < 1000 or unit == "To":
            return ("%.0f %s" if unit == "o" else "%.1f %s") % (size, unit)
        size /= 1000.0
    return "%d o" % size


class LudothequeServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, address, root, token="", name="", read_only=False, quiet=False):
        super().__init__(address, Handler)
        self.root = os.path.abspath(root)
        self.token = token or ""
        self.display_name = name or socket.gethostname()
        self.read_only = read_only
        self.quiet = quiet
        self.library = Library(self.root)

    def handle_error(self, request, client_address):
        error = sys.exc_info()[1]
        if isinstance(error, (BrokenPipeError, ConnectionResetError, ConnectionAbortedError, socket.timeout)):
            return
        super().handle_error(request, client_address)


def lan_addresses() -> list[str]:
    addresses = set()
    try:
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        probe.connect(("10.255.255.255", 1))  # aucun paquet n'est envoyé
        addresses.add(probe.getsockname()[0])
        probe.close()
    except OSError:
        pass
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            addresses.add(info[4][0])
    except OSError:
        pass
    return sorted(a for a in addresses if not a.startswith("127."))


def main(argv=None):
    parser = argparse.ArgumentParser(description="Serveur de jeux pour l'app Ludothèque (iPad).")
    parser.add_argument("--root", default=os.environ.get("LUDOTHEQUE_ROOT", "."),
                        help="dossier contenant tes jeux (défaut : dossier courant)")
    parser.add_argument("--port", type=int, default=int(os.environ.get("LUDOTHEQUE_PORT", DEFAULT_PORT)))
    parser.add_argument("--host", default=os.environ.get("LUDOTHEQUE_HOST", "0.0.0.0"))
    parser.add_argument("--token", default=os.environ.get("LUDOTHEQUE_TOKEN", ""),
                        help="mot de passe demandé par l'app (fortement conseillé)")
    parser.add_argument("--name", default=os.environ.get("LUDOTHEQUE_NAME", ""),
                        help="nom affiché dans l'app (défaut : nom de la machine)")
    parser.add_argument("--read-only", action="store_true",
                        default=os.environ.get("LUDOTHEQUE_READ_ONLY", "") in ("1", "true", "yes"),
                        help="refuser l'envoi de fichiers depuis l'iPad")
    parser.add_argument("--quiet", action="store_true", help="ne pas afficher chaque requête")
    args = parser.parse_args(argv)

    root = os.path.abspath(os.path.expanduser(args.root))
    if not os.path.isdir(root):
        parser.error("le dossier %s n'existe pas" % root)

    server = LudothequeServer((args.host, args.port), root, args.token, args.name, args.read_only, args.quiet)
    games = server.library.games()
    print("Ludothèque %s — %d %s dans %s" % (VERSION, len(games), "jeu" if len(games) < 2 else "jeux", root))
    for address in lan_addresses() or ["<adresse-ip-du-serveur>"]:
        print("  Adresse à saisir dans l'app : %s:%d" % (address, args.port))
    if not args.token:
        print("  ⚠️  Aucun mot de passe : toute personne sur ton réseau peut lire tes jeux. Utilise --token.")
    print("  Ctrl+C pour arrêter.")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nArrêt.")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
