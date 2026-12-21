"""Small stdio LSP server for exercising real Neovim requests and encodings."""

import json
import re
import sys
import time

mode = sys.argv[1]
documents = {}


def send(message):
    body = json.dumps(message).encode()
    sys.stdout.buffer.write(f"Content-Length: {len(body)}\r\n\r\n".encode() + body)
    sys.stdout.buffer.flush()


def read():
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        if line == b"\r\n":
            break
        key, value = line.decode().strip().split(":", 1)
        headers[key.lower()] = value.strip()
    return json.loads(sys.stdin.buffer.read(int(headers["content-length"])))


while (message := read()) is not None:
    method = message.get("method")
    params = message.get("params", {})
    result = None
    if method == "initialize":
        result = {"capabilities": {"positionEncoding": "utf-16", "textDocumentSync": 1,
                                   "documentHighlightProvider": mode != "unsupported"}}
    elif method == "textDocument/didOpen":
        document = params["textDocument"]
        documents[document["uri"]] = document["text"]
    elif method == "textDocument/didChange":
        documents[params["textDocument"]["uri"]] = params["contentChanges"][0]["text"]
    elif method == "textDocument/documentHighlight":
        if mode in {"delayed", "delayed_empty"}:
            time.sleep(0.25)
        if mode == "error":
            send({"jsonrpc": "2.0", "id": message["id"],
                  "error": {"code": -32603, "message": "test error"}})
            continue
        result = []
        if mode == "invalid":
            result = [{"range": {"start": {"line": 0, "character": 0},
                                 "end": {"line": 0, "character": 0}}}]
        elif mode not in {"empty", "delayed_empty"}:
            text = documents[params["textDocument"]["uri"]]
            lines = text.splitlines()
            position = params["position"]
            line = lines[position["line"]]
            prefix = line.encode("utf-16-le")[:position["character"] * 2].decode("utf-16-le")
            column = len(prefix)
            word = next((m.group() for m in re.finditer(r"\w+", line)
                         if m.start() <= column < m.end()), "")
            if word:
                for row, line in enumerate(lines):
                    for match in re.finditer(r"\b" + re.escape(word) + r"\b", line):
                        start = len(line[:match.start()].encode("utf-16-le")) // 2
                        end = len(line[:match.end()].encode("utf-16-le")) // 2
                        result.append({"range": {"start": {"line": row, "character": start},
                                                  "end": {"line": row, "character": end}}, "kind": 1})
            result = result + result  # Duplicate ranges must be merged by the plugin.
    elif method == "exit":
        break
    if "id" in message:
        send({"jsonrpc": "2.0", "id": message["id"], "result": result})
