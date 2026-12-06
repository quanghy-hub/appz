# Third-party notices

## fd

- Upstream: https://github.com/sharkdp/fd
- Version: **10.5.2** (release tag `v10.5.2`)
- Vendored artifact: `Resources/bin/fd` — universal Mach-O (arm64 + x86_64),
  6 264 176 bytes, SHA256 `005e4bddb8e57cc03ff73edb460f683604e2327dc2663093435c89c77389e088`
- Manifest (version + per-arch and universal checksums): `Resources/fd-manifest.json`
- Fetched by: `scripts/vendor-fd.sh 10.5.2` (see `seek/README.md` → "Bundled fd")
- License: dual-licensed **MIT** or **Apache-2.0** (the `fd` authors' choice of either):

| File | Upstream file |
| --- | --- |
| `fd-LICENSE-MIT.txt` | https://github.com/sharkdp/fd/blob/v10.5.2/LICENSE-MIT |
| `fd-LICENSE-APACHE.txt` | https://github.com/sharkdp/fd/blob/v10.5.2/LICENSE-APACHE |

Seek ships the binary unmodified except for `lipo`-merging the two official release slices
into one universal executable, which is why the per-arch SHA256 values in the manifest match
the upstream release binaries exactly.

These files are copied into `Seek.app/Contents/Resources/ThirdPartyNotices/` by the app target.
