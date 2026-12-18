#!/usr/bin/env python3
"""xfinder file workspace. Reads $PORT, binds 0.0.0.0."""

import json
import os
import shutil
import stat
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse

PORT = int(os.environ["PORT"])
ROOT = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.expanduser("~")
DEMO = "/tmp/xfinder-files"
WRITE_ROOTS = ("/workspace", "/tmp", "/home/asteam")
BLOCKED_PREFIXES = ("/proc", "/sys", "/dev", "/asteam", "/run", "/var/run")
SKIP_WALK = {".git", "node_modules", "__pycache__", ".venv", "vendor"}
SEARCH_MAX_SECONDS = 0.6
WRITE_LOCK = threading.RLock()
USAGE_CACHE = {}

KIND_MAP = {
    ".txt": "文本",
    ".md": "Markdown",
    ".json": "JSON",
    ".py": "Python 源文件",
    ".js": "JavaScript",
    ".css": "样式表",
    ".html": "HTML",
    ".swift": "Swift 源文件",
    ".png": "PNG 图像",
    ".jpg": "JPEG 图像",
    ".jpeg": "JPEG 图像",
    ".gif": "GIF 图像",
    ".svg": "SVG",
    ".pdf": "PDF",
    ".zip": "ZIP 归档",
    ".csv": "CSV",
}


def norm(path):
    path = os.path.abspath(os.path.expanduser(path or "/"))
    return path


def is_blocked(path):
    real = os.path.realpath(path)
    for prefix in BLOCKED_PREFIXES:
        if real == prefix or real.startswith(prefix + os.sep):
            return True
    base = os.path.basename(real).lower()
    if base in {"shadow", "id_rsa", "id_ed25519", ".env", "credentials.json"}:
        return True
    return False


def is_writable(path):
    real = os.path.realpath(path)
    for root in WRITE_ROOTS:
        if real == root or real.startswith(root + os.sep):
            return True
    return False


def sensitive_name(name):
    low = name.lower()
    return any(token in low for token in ("id_rsa", "id_ed25519", "credentials", ".pem", ".key", ".env"))


def clean_input(raw, base=None):
    text = (raw or "").strip()
    if text.startswith("file://"):
        text = unquote(text[7:])
    if len(text) >= 2 and text[0] == text[-1] and text[0] in {'"', "'"}:
        text = text[1:-1]
    text = text.replace("\\ ", " ")
    if text.startswith("~"):
        text = os.path.expanduser(text)
    if not text:
        return base or HOME
    if not os.path.isabs(text):
        text = os.path.join(base or "/", text)
    return norm(text)


def known_places():
    return [
        (os.path.join(DEMO, "下载"), "下载"),
        (os.path.join(DEMO, "家目录"), "家目录"),
        (os.path.join(DEMO, "外置盘"), "外置盘"),
        (DEMO, "示例"),
        (os.path.join(HOME, "Downloads"), "下载"),
        (os.path.join(HOME, "Documents"), "文稿"),
        (os.path.join(HOME, "Desktop"), "桌面"),
        (HOME, "家目录"),
        ("/workspace", "工作区"),
        ("/tmp", "临时目录"),
        ("/", "电脑"),
    ]


def segments_for(path):
    path = norm(path)
    places = sorted(known_places(), key=lambda item: len(item[0]), reverse=True)
    prefix_path, prefix_name = "/", "电脑"
    for place, name in places:
        place = norm(place)
        if path == place or path.startswith(place.rstrip("/") + os.sep):
            prefix_path, prefix_name = place, name
            break
    segments = [{"name": prefix_name, "path": prefix_path}]
    if path == prefix_path:
        return segments
    rest = path[len(prefix_path):].strip("/").split("/")
    current = prefix_path
    for part in rest:
        if not part:
            continue
        current = os.path.join(current, part)
        segments.append({"name": part, "path": current})
    return segments


def kind_label(name, is_dir, is_link):
    if is_link and is_dir:
        return "符号链接，文件夹"
    if is_link:
        return "符号链接"
    if is_dir:
        return "文件夹"
    ext = os.path.splitext(name)[1].lower()
    return KIND_MAP.get(ext, "文件" if ext == "" else ext.lstrip(".").upper() + " 文件")


def disk_usage(path):
    now = time.time()
    cached = USAGE_CACHE.get(path)
    if cached and now - cached[0] < 20:
        return cached[1]
    try:
        usage = shutil.disk_usage(path)
        info = {"total": usage.total, "free": usage.free, "used": usage.used}
    except OSError:
        info = {"total": 0, "free": 0, "used": 0}
    USAGE_CACHE[path] = (now, info)
    return info


def entry_info(parent, entry):
    name = entry.name
    path = os.path.join(parent, name)
    try:
        st = entry.stat(follow_symlinks=False)
    except OSError:
        return None
    is_link = entry.is_symlink()
    is_dir = False
    target = None
    target_path = None
    if is_link:
        try:
            target = os.readlink(path)
        except OSError:
            target = None
        try:
            is_dir = entry.is_dir(follow_symlinks=True)
        except OSError:
            is_dir = False
        if target:
            target_path = target if os.path.isabs(target) else norm(os.path.join(parent, target))
            if not os.path.exists(target_path):
                target_path = None
    else:
        try:
            is_dir = stat.S_ISDIR(st.st_mode)
        except OSError:
            is_dir = False
    return {
        "name": name,
        "path": path,
        "is_dir": is_dir,
        "is_link": is_link,
        "target": target,
        "target_path": target_path,
        "size": 0 if is_dir and not is_link else st.st_size,
        "mtime": int(st.st_mtime),
        "hidden": name.startswith("."),
        "kind": kind_label(name, is_dir, is_link),
        "follow": target_path if is_link and is_dir and target_path else path,
    }


def list_dir(path):
    path = norm(path)
    if is_blocked(path):
        return None, 403, "没有权限查看这个位置"
    if not os.path.exists(path):
        return None, 404, "找不到这个位置"
    if not os.path.isdir(path):
        return None, 400, "这是文件，不是文件夹"
    entries = []
    truncated = False
    try:
        with os.scandir(path) as scan:
            for entry in scan:
                if sensitive_name(entry.name):
                    continue
                info = entry_info(path, entry)
                if info:
                    entries.append(info)
                if len(entries) >= 2000:
                    truncated = True
                    break
    except PermissionError:
        return None, 403, "没有权限查看这个文件夹"
    except OSError as exc:
        return None, 400, "无法读取这个文件夹：%s" % exc.strerror
    usage = disk_usage(path)
    segs = segments_for(path)
    payload = {
        "path": path,
        "name": os.path.basename(path) or "电脑",
        "parent": None if path == "/" else os.path.dirname(path),
        "parent_name": segs[-2]["name"] if len(segs) >= 2 else "",
        "segments": segs,
        "writable": is_writable(path),
        "free": usage["free"],
        "total": usage["total"],
        "truncated": truncated,
        "entries": entries,
    }
    return payload, 200, None


def ensure_places():
    for sub in ("Desktop", "Documents", "Downloads"):
        os.makedirs(os.path.join(HOME, sub), exist_ok=True)
    if os.path.exists(DEMO):
        return
    src_a = os.path.join(DEMO, "家目录", "项目A", "src")
    src_b = os.path.join(DEMO, "家目录", "项目B", "src")
    deep = os.path.join(src_a, "很深的一层", "再深一层", "还要更深", "终点")
    downloads = os.path.join(DEMO, "下载")
    disk = os.path.join(DEMO, "外置盘")
    for folder in (src_a, src_b, deep, downloads, disk, os.path.join(DEMO, "家目录", "文稿")):
        os.makedirs(folder, exist_ok=True)
    files = {
        os.path.join(src_a, "main.swift"): "import Foundation\n\nprint(\"xfinder\")\n",
        os.path.join(src_a, "util.swift"): "func greet() -> String { \"你好\" }\n",
        os.path.join(src_b, "readme.txt"): "项目B 的说明。可以把左栏的文件移动到这里。\n",
        os.path.join(downloads, "notes.txt"): "示例下载。路径在每栏顶部。\n",
        os.path.join(downloads, "report.md"): "# 周报\n\n路径要能复制。\n",
        os.path.join(downloads, "这份说明的文件名故意写得很长用来检查路径会不会被吃掉.txt"): "长文件名测试。\n",
        os.path.join(deep, "note.txt"): "深层路径。用地址栏粘贴进入这里。\n",
        os.path.join(disk, "backup.txt"): "外置盘示例。\n",
        os.path.join(DEMO, "家目录", "文稿", "hello.txt"): "文稿。\n",
        os.path.join(DEMO, ".hidden-sample"): "隐藏文件。\n",
    }
    for path, body in files.items():
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(body)
    link = os.path.join(src_a, "link.swift")
    if not os.path.lexists(link):
        os.symlink("main.swift", link)


def volumes():
    items = []
    for path, name in (
        ("/", "本机磁盘"),
        ("/workspace", "工作区"),
        ("/tmp", "临时目录"),
        (HOME, "家目录"),
    ):
        if not os.path.isdir(path):
            continue
        usage = disk_usage(path)
        items.append({
            "name": name,
            "path": path,
            "free": usage["free"],
            "total": usage["total"],
            "writable": is_writable(path),
        })
    return items


def favorites():
    rows = [
        ("家目录", HOME),
        ("桌面", os.path.join(HOME, "Desktop")),
        ("文稿", os.path.join(HOME, "Documents")),
        ("下载", os.path.join(HOME, "Downloads")),
        ("工作区", "/workspace"),
        ("示例", DEMO),
        ("示例下载", os.path.join(DEMO, "下载")),
    ]
    return [{"name": name, "path": path, "exists": os.path.isdir(path)} for name, path in rows]


def bootstrap():
    ensure_places()
    deep = os.path.join(DEMO, "家目录", "项目A", "src", "很深的一层", "再深一层", "还要更深", "终点")
    return {
        "home": HOME,
        "demo": DEMO,
        "left": os.path.join(DEMO, "下载"),
        "right": os.path.join(DEMO, "家目录"),
        "deep": deep,
        "favorites": favorites(),
        "locations": volumes(),
        "writable_roots": list(WRITE_ROOTS),
        "prototype": True,
    }


def unique_name(directory, name):
    stem, ext = os.path.splitext(name)
    if not os.path.exists(os.path.join(directory, name)):
        return name
    number = 2
    while True:
        candidate = "%s %d%s" % (stem, number, ext)
        if not os.path.exists(os.path.join(directory, candidate)):
            return candidate
        number += 1


def valid_name(name):
    if not name or name in {".", ".."} or "/" in name or "\x00" in name:
        return False
    return True


def same_or_child(child, parent):
    child = os.path.realpath(child)
    parent = os.path.realpath(parent)
    return child == parent or child.startswith(parent + os.sep)


def remove_path(path):
    if os.path.islink(path) or os.path.isfile(path):
        os.remove(path)
    elif os.path.isdir(path):
        shutil.rmtree(path)


def copy_path(source, dest):
    if os.path.islink(source):
        os.symlink(os.readlink(source), dest)
        return
    if os.path.isdir(source):
        shutil.copytree(source, dest, symlinks=True)
        return
    shutil.copy2(source, dest)


def transfer(op, sources, dest, policy):
    dest = norm(dest)
    if is_blocked(dest) or not is_writable(dest):
        return 403, {"error": "这个位置只能查看，不能写入"}
    if not os.path.isdir(dest):
        return 400, {"error": "目标不是文件夹"}
    cleaned = []
    for source in sources:
        source = norm(source)
        if is_blocked(source) or not os.path.exists(source):
            return 404, {"error": "找不到要处理的项目：%s" % os.path.basename(source)}
        if not is_writable(source) and op == "move":
            return 403, {"error": "不能从只读位置移走文件"}
        if same_or_child(dest, source):
            return 400, {"error": "不能把文件夹放进它自己里面"}
        cleaned.append(source)
    conflicts = []
    for source in cleaned:
        target = os.path.join(dest, os.path.basename(source))
        if os.path.exists(target) or os.path.islink(target):
            conflicts.append({
                "name": os.path.basename(source),
                "source": source,
                "dest": target,
                "is_dir": os.path.isdir(source) and not os.path.islink(source),
            })
    if conflicts and policy in (None, "", "ask"):
        return 409, {"error": "conflict", "conflicts": conflicts}
    done = []
    skipped = []
    with WRITE_LOCK:
        for source in cleaned:
            name = os.path.basename(source)
            target = os.path.join(dest, name)
            if op == "move" and os.path.dirname(source) == dest:
                skipped.append(name)
                continue
            exists = os.path.lexists(target)
            action = policy or "ask"
            if exists:
                if action == "skip":
                    skipped.append(name)
                    continue
                if action == "keep":
                    name = unique_name(dest, name)
                    target = os.path.join(dest, name)
                elif action == "merge" and os.path.isdir(source) and os.path.isdir(target) and not os.path.islink(source):
                    status, payload = transfer("copy", [os.path.join(source, child) for child in os.listdir(source)], target, "keep")
                    if status != 200:
                        return status, payload
                    if op == "move":
                        remove_path(source)
                    done.append(name)
                    continue
                elif action == "replace":
                    remove_path(target)
                else:
                    return 409, {"error": "conflict", "conflicts": conflicts}
            if op == "move":
                shutil.move(source, target)
            else:
                copy_path(source, target)
            done.append(os.path.basename(target))
    return 200, {"ok": True, "names": done, "skipped": skipped}


def search(root, query):
    root = norm(root)
    if is_blocked(root) or not os.path.isdir(root):
        return 400, {"error": "不能在这个位置搜索"}
    if root == "/":
        return 400, {"error": "请先进入一个具体目录再搜索"}
    needle = query.strip().lower()
    if not needle:
        return 400, {"error": "请输入要搜索的名字"}
    hits = []
    started = time.monotonic()
    visited = 0
    for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
        visited += 1
        if visited > 4000 or len(hits) >= 200 or time.monotonic() - started > SEARCH_MAX_SECONDS:
            break
        rel = os.path.relpath(dirpath, root)
        depth = 0 if rel == "." else rel.count(os.sep) + 1
        dirnames[:] = [name for name in dirnames if name not in SKIP_WALK and not name.startswith(".")]
        if depth >= 4:
            dirnames[:] = []
        for name in list(dirnames) + filenames:
            if sensitive_name(name):
                continue
            if needle in name.lower():
                path = os.path.join(dirpath, name)
                try:
                    st = os.lstat(path)
                except OSError:
                    continue
                is_link = stat.S_ISLNK(st.st_mode)
                is_dir = os.path.isdir(path)
                hits.append({
                    "name": name,
                    "path": path,
                    "parent": dirpath,
                    "is_dir": is_dir,
                    "is_link": is_link,
                    "size": 0 if is_dir and not is_link else st.st_size,
                    "mtime": int(st.st_mtime),
                    "kind": kind_label(name, is_dir, is_link),
                    "hidden": name.startswith("."),
                })
                if len(hits) >= 200:
                    break
    return 200, {"query": query, "root": root, "hits": hits, "capped": len(hits) >= 200}


def complete(raw, base):
    text = (raw or "").strip()
    if text.startswith("file://"):
        text = unquote(text[7:])
    if text.startswith("~"):
        expanded = os.path.expanduser(text)
    elif text and not text.startswith("/"):
        expanded = os.path.join(base or "/", text)
    else:
        expanded = text or (base or "/")
    directory, prefix = os.path.split(expanded)
    if text.endswith("/"):
        directory, prefix = expanded, ""
    directory = norm(directory or "/")
    if is_blocked(directory) or not os.path.isdir(directory):
        return []
    rows = []
    try:
        names = sorted(os.listdir(directory), key=lambda item: item.lower())
    except OSError:
        return []
    for name in names:
        if name.startswith(".") and not prefix.startswith("."):
            continue
        if prefix and not name.lower().startswith(prefix.lower()):
            continue
        path = os.path.join(directory, name)
        is_dir = os.path.isdir(path)
        rows.append({"name": name + ("/" if is_dir else ""), "path": path, "is_dir": is_dir})
        if len(rows) >= 12:
            break
    return rows


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        return

    def send_json(self, code, payload):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def send_bytes(self, code, body, content_type, cache=False):
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store" if not cache else "public, max-age=60")
        self.end_headers()
        self.wfile.write(body)

    def read_json(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length > 1_000_000:
            return None
        raw = self.rfile.read(length) if length else b"{}"
        try:
            return json.loads(raw.decode("utf-8"))
        except json.JSONDecodeError:
            return None

    def do_GET(self):
        parsed = urlparse(self.path)
        path = parsed.path
        query = parse_qs(parsed.query)
        if path == "/api/bootstrap":
            self.send_json(200, bootstrap())
            return
        if path == "/api/list":
            raw = query.get("path", ["/"])[0]
            base = query.get("base", [None])[0]
            target = clean_input(raw, base)
            if os.path.isfile(target) and not os.path.isdir(target):
                parent = os.path.dirname(target)
                payload, code, message = list_dir(parent)
                if message:
                    self.send_json(code, {"error": message, "path": target})
                else:
                    payload["select"] = os.path.basename(target)
                    self.send_json(200, payload)
                return
            payload, code, message = list_dir(target)
            if message:
                self.send_json(code, {"error": message, "path": target})
            else:
                self.send_json(200, payload)
            return
        if path == "/api/complete":
            raw = query.get("q", [""])[0]
            base = query.get("base", [HOME])[0]
            self.send_json(200, {"items": complete(raw, base)})
            return
        if path == "/api/search":
            root = clean_input(query.get("path", [HOME])[0])
            code, payload = search(root, query.get("q", [""])[0])
            self.send_json(code, payload)
            return
        if path == "/api/raw":
            self.serve_raw(query.get("path", [""])[0])
            return
        self.serve_static(path)

    def serve_raw(self, raw_path):
        target = clean_input(raw_path)
        if is_blocked(target) or sensitive_name(os.path.basename(target)) or not os.path.isfile(target):
            self.send_json(404, {"error": "无法预览"})
            return
        if os.path.getsize(target) > 4_000_000:
            self.send_json(413, {"error": "文件太大，不能在这里预览"})
            return
        ext = os.path.splitext(target)[1].lower()
        types = {
            ".png": "image/png",
            ".jpg": "image/jpeg",
            ".jpeg": "image/jpeg",
            ".gif": "image/gif",
            ".svg": "image/svg+xml",
            ".webp": "image/webp",
            ".txt": "text/plain; charset=utf-8",
            ".md": "text/plain; charset=utf-8",
            ".json": "application/json",
            ".swift": "text/plain; charset=utf-8",
            ".py": "text/plain; charset=utf-8",
        }
        content_type = types.get(ext, "application/octet-stream")
        with open(target, "rb") as handle:
            body = handle.read()
        self.send_bytes(200, body, content_type)

    def serve_static(self, path):
        if path == "/":
            path = "/index.html"
        if path not in {"/index.html", "/app.css", "/app.js", "/icon.svg"}:
            self.send_json(404, {"error": "没有这个页面"})
            return
        file_path = os.path.join(ROOT, path.lstrip("/"))
        types = {".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".svg": "image/svg+xml"}
        with open(file_path, "rb") as handle:
            body = handle.read()
        self.send_bytes(200, body, types[os.path.splitext(path)[1]], cache=True)

    def do_POST(self):
        parsed = urlparse(self.path)
        data = self.read_json()
        if data is None:
            self.send_json(400, {"error": "请求无法读取"})
            return
        if parsed.path == "/api/transfer":
            code, payload = transfer(data.get("op"), data.get("sources") or [], data.get("dest") or "", data.get("policy") or "ask")
            self.send_json(code, payload)
            return
        if parsed.path == "/api/mkdir":
            self.create_item(data, directory=True)
            return
        if parsed.path == "/api/touch":
            self.create_item(data, directory=False)
            return
        if parsed.path == "/api/rename":
            self.rename_item(data)
            return
        self.send_json(404, {"error": "没有这个接口"})

    def create_item(self, data, directory):
        parent = clean_input(data.get("parent") or "")
        name = (data.get("name") or "").strip()
        if not valid_name(name):
            self.send_json(400, {"error": "名字不能包含斜杠"})
            return
        if is_blocked(parent) or not is_writable(parent) or not os.path.isdir(parent):
            self.send_json(403, {"error": "不能在这个位置新建"})
            return
        name = unique_name(parent, name)
        target = os.path.join(parent, name)
        try:
            if directory:
                os.mkdir(target)
            else:
                with open(target, "w", encoding="utf-8") as handle:
                    handle.write("")
        except OSError as exc:
            self.send_json(400, {"error": exc.strerror or "新建失败"})
            return
        self.send_json(200, {"ok": True, "name": name, "path": target})

    def rename_item(self, data):
        source = clean_input(data.get("path") or "")
        name = (data.get("name") or "").strip()
        if not valid_name(name):
            self.send_json(400, {"error": "名字不能包含斜杠"})
            return
        parent = os.path.dirname(source)
        if is_blocked(source) or not is_writable(source) or not os.path.exists(source):
            self.send_json(403, {"error": "不能重命名这个项目"})
            return
        target = os.path.join(parent, name)
        if os.path.abspath(target) != os.path.abspath(source) and os.path.lexists(target):
            self.send_json(409, {"error": "已经有同名项目"})
            return
        os.rename(source, target)
        self.send_json(200, {"ok": True, "name": name, "path": target})


def main():
    ensure_places()
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    server.serve_forever()


if __name__ == "__main__":
    main()
