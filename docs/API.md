# Reference HTTP API

> The Android app does not launch this loopback HTTP server. It calls the
> in-process Bend engine through `BPlayEngine` (`core/effs/engine_ipc.c`).
> This document describes the reference `core/main.bend` server kept for
> desktop experiments and compatibility tests.

The reference core is an HTTP/1.1 server bound to `0.0.0.0` (override with the
`BPLAY_BIND` environment variable), so devices on the LAN can fetch media
streams. Responses use `Connection: close` unless stated otherwise. All JSON is
UTF-8. Every response is JSON except `/api/stream` and `/api/raw`, which return
media bytes.

Requests with a body use `application/x-www-form-urlencoded`
(`key=value&key=value`, percent-encoded). Unknown keys are ignored.

## URIs

`uri` values are opaque to the app:

```
smb://<share-id>/<path inside the share>
ftp://<share-id>/<path>
http://<share-id>/<path>        WebDAV over plain HTTP
https://<share-id>/<path>       WebDAV over TLS
file://<absolute path>
```

`<share-id>` is a short lowercase hex id created by `/api/shares/add`.
Paths are `/`-separated and percent-encoded; `+` is not a space.

## Endpoints

### `GET /api/ping`

```json
{"ok":true,"name":"bplay-core","version":"0.1.0","proto":1}
```

### `GET /api/shares`

```json
{"ok":true,"shares":[{"id":"a1b2c3","name":"NAS","scheme":"smb","host":"nas.example.com","share":"media","path":"","user":"bob","domain":"WORKGROUP","hasPass":true}]}
```

`pass` is never returned.

### `POST /api/shares/add`

Fields: `name`, `scheme` (`smb`|`ftp`|`http`|`https`), `host`, `share`, `path`,
`user`, `pass`, `domain`. `share` may be empty for `ftp`/`http`.

```json
{"ok":true,"id":"a1b2c3"}
```

### `POST /api/shares/delete`

Field: `id` → `{"ok":true}`.

### `POST /api/shares/test`

Same fields as add. Tries to connect and list the root.

```json
{"ok":true,"detail":"connected, 12 entries"}
{"ok":false,"error":"authentication failed"}
```

### `GET /api/browse?uri=...`

```json
{"ok":true,"uri":"smb://a1b2c3/movies","entries":[
  {"name":"Alien (1979)","uri":"smb://a1b2c3/movies/Alien%20(1979)","dir":true,"size":0,"kind":"dir"},
  {"name":"alien.mkv","uri":"smb://a1b2c3/movies/alien.mkv","dir":false,"size":734003200,"kind":"video"}
]}
```

`kind` is one of `dir`, `video`, `audio`, `image`, `sub`, `other`, derived from
the extension. Entries are sorted directories first, then case-insensitive name
order.

### `GET /api/stream?uri=...`

Returns media bytes. Supports `Range: bytes=a-b`, `bytes=a-`, and `bytes=-n`,
answering `206 Partial Content` with `Content-Range`, `Accept-Ranges: bytes`,
and a `Content-Type` from the extension. `HEAD` returns headers only.

### `GET /api/raw?uri=...`

Returns the whole file without range handling (subtitles, nfo, images).

### `GET /api/subtitles?uri=...`

Lists sibling subtitle files (same directory, base-name prefix).

```json
{"ok":true,"subs":[{"name":"alien.en.srt","uri":"smb://a1b2c3/movies/alien.en.srt"}]}
```

### `GET /api/discover?what=hosts`

Best-effort LAN discovery (NetBIOS name service broadcast, port 137).

```json
{"ok":true,"hosts":[{"name":"NAS","addr":"nas.example.com","kind":"smb"}]}
```

### Playlist

- `GET /api/playlist` → `{"ok":true,"items":[{"uri":"...","title":"Alien","duration":0}]}`
- `POST /api/playlist/add` — fields `uri`, `title`, `duration`
- `POST /api/playlist/remove` — field `index`
- `POST /api/playlist/move` — fields `from`, `to`
- `POST /api/playlist/clear`

### History

- `GET /api/history?limit=50` → `{"ok":true,"items":[{"uri":"...","title":"Alien","pos":412.5,"dur":6900.0,"at":1731700000}]}`
- `POST /api/history/put` — fields `uri`, `title`, `pos`, `dur`

### Config

- `GET /api/config` → `{"ok":true,"config":{"sort":"name","hwdec":"auto"}}`
- `POST /api/config/set` — fields `key`, `value`

## Errors

```json
{"ok":false,"error":"no such share"}
```

Status codes are 400 for bad input, 404 for a missing path, and 500 for backend
failure. An unreachable backend answers 502 with `{"ok":false,"error":"..."}`.
