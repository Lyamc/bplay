# bplay core API

The Bend core (`core/`) is a small HTTP server bound to `0.0.0.0` (override with
`BPLAY_BIND`) on a port the Android app picks, so devices on the LAN can fetch
media streams. It speaks HTTP/1.1 with `Connection: close` on every response
unless stated otherwise. All JSON is UTF-8. Every response is JSON except
`/api/stream` and `/api/raw`, which return the bytes of a media file.

Requests with a body use `application/x-www-form-urlencoded`
(`key=value&key=value`, percent-encoded). Unknown keys are ignored.

Field values that must reach the UI unchanged (paths, titles) are
percent-encoded inside JSON strings for the URIs only; plain text fields are
JSON-escaped as usual.

## URIs

`uri` values are opaque to the app. They have the shape

```
smb://<share-id>/<path inside the share>
ftp://<share-id>/<path>
http://<share-id>/<path>        (WebDAV over plain HTTP)
https://<share-id>/<path>       (WebDAV over TLS — not supported by the core yet)
file://<absolute path>
```

`<share-id>` is a short lowercase hex id created by `/api/shares/add`.
Paths are `/`-separated and percent-encoded, `+` is not a space.

## Endpoints

### GET /api/ping
```json
{"ok":true,"name":"bplay-core","version":"0.1.0","proto":1}
```

### GET /api/shares
```json
{"ok":true,"shares":[{"id":"a1b2c3","name":"NAS","scheme":"smb","host":"192.0.2.10","share":"media","path":"","user":"bob","domain":"WORKGROUP","hasPass":true}]}
```
`pass` is never returned.

### POST /api/shares/add
Fields: `name`, `scheme` (`smb`|`ftp`|`http`|`https`), `host`, `share`,
`path`, `user`, `pass`, `domain`. `share` may be empty for `ftp`/`http`.
```json
{"ok":true,"id":"a1b2c3"}
```

### POST /api/shares/delete
Field: `id`. -> `{"ok":true}`

### POST /api/shares/test
Same fields as add. Tries to connect and list the root.
```json
{"ok":true,"detail":"connected, 12 entries"}
{"ok":false,"error":"authentication failed"}
```

### GET /api/browse?uri=...
```json
{"ok":true,"uri":"smb://a1b2c3/movies","entries":[
  {"name":"Alien (1979)","uri":"smb://a1b2c3/movies/Alien%20(1979)","dir":true,"size":0,"kind":"dir"},
  {"name":"alien.mkv","uri":"smb://a1b2c3/movies/alien.mkv","dir":false,"size":734003200,"kind":"video"}
]}
```
`kind` is one of `dir`, `video`, `audio`, `image`, `sub`, `other`; it is derived
from the extension. Entries are sorted: directories first, then case-insensitive
name order.

### GET /api/stream?uri=...
The media bytes. Supports `Range: bytes=a-b`, `bytes=a-`, `bytes=-n`, answers
`206 Partial Content` with `Content-Range`, `Accept-Ranges: bytes`, and a
`Content-Type` from the file extension. `HEAD` returns the headers only.

### GET /api/raw?uri=...
The whole file, no range handling (subtitles, nfo, images).

### GET /api/subtitles?uri=...
Lists sibling subtitle files (same directory, base name prefix).
```json
{"ok":true,"subs":[{"name":"alien.en.srt","uri":"smb://a1b2c3/movies/alien.en.srt"}]}
```

### GET /api/discover?what=hosts
Best-effort LAN discovery (NetBIOS name service broadcast, port 137).
```json
{"ok":true,"hosts":[{"name":"NAS","addr":"192.0.2.10","kind":"smb"}]}
```

### GET /api/playlist
```json
{"ok":true,"items":[{"uri":"...","title":"Alien","duration":0}]}
```
### POST /api/playlist/add   fields: `uri`, `title`, `duration`
### POST /api/playlist/remove  field: `index`
### POST /api/playlist/move    fields: `from`, `to`
### POST /api/playlist/clear

### GET /api/history?limit=50
```json
{"ok":true,"items":[{"uri":"...","title":"Alien","pos":412.5,"dur":6900.0,"at":1731700000}]}
```
### POST /api/history/put  fields: `uri`, `title`, `pos`, `dur`

### GET /api/config
```json
{"ok":true,"config":{"sort":"name","hwdec":"auto"}}
```
### POST /api/config/set  fields: `key`, `value`

## Errors

```json
{"ok":false,"error":"no such share"}
```
with status 400 for bad input, 404 for a missing path, 500 for backend failure.
A backend that cannot be reached answers 502 with `{"ok":false,"error":"..."}`.
