# Vendored Bend libraries

The Bend modules under `core/` import a small, transitive closure of shared
Bend libraries. They are vendored here so a fresh clone of this repository is
standalone-buildable with no sibling checkouts.

The directory layout mirrors the original workspace layout. Relative imports
inside the vendored files therefore stay unchanged, while `core/` imports use
`../vendor/...`:

| Path | Upstream | Files | Notes |
| --- | --- | --- | --- |
| `networking/bnet/bnet_smb/` | `Lyamc/bnet` (`3a507b6` + sanitized local cleanup) | 12 | SMB1/SMB2, FTP, WebDAV, TLS client glue and crypto helpers, plus the NTLMv1 DES effect (`effs/des_encrypt.{c,js}`) referenced by its `@unsafe` block. License: MIT, see `networking/bnet/LICENSE`. |
| `networking/bend-tls/src/` | `hypermemetic/bend-tls` (`d761bcb`) | 19 | Hashing and AEAD primitives imported by bdb and bcrypto. Only the imported `src/` closure is included. |
| `databases/bdb/` | local `bdb` tree | 5 | `bdb_storage`, `bdb_sql`, `bdb_value`, `bdb_engine` modules used by the app store. License: MIT-0, see `databases/bdb/LICENSE`. |
| `security/bcrypto/` | local `bcrypto` tree | 54 | Symmetric/hash primitives imported by `bnet_smb/crypto.bend`; only the transitive closure is included. This tree did not ship a license file, so no license is asserted here beyond the upstream authors' terms. |
| `native/` | libsmb2 6.2 + mpv headers | 16 | Vendored arm64-android libsmb2 static library/headers and mpv C headers for a hermetic native build. See `native/README.md` and `native/SHA256SUMS`; libmpv runtime binaries remain the pinned Gradle AAR. |

Only the transitive closure required by `core/` is copied, not whole upstream
repositories. `build.ps1` and `tools/native_smoke.ps1` hash all `*.bend` files
under `vendor/` together with `core/` when deciding whether cached native
artifacts are stale.

To refresh a vendored library after an upstream change, replace the affected
files under the matching directory and re-run the proof/tests; avoid changing
the directory hierarchy, because relative imports rely on it.
