# ✅ `TODO`s - `libsh`

## ➕ Additions

- Add sources of archived (private) project `vpsman`
- Plan the next package-manager enhancements as a separate feature batch

## ✏️ Planned Changes

- [ ] Build a container-based end-to-end harness for operational scripts, using BATS `setup_suite` for shared setup
- [ ] Test `lib::net::http_probe` against a released `respondr` (adnoctem/netory); its backend is covered only by a
      contract stub, and `test/integration/http.sh` exercises the `curl` backend alone

## 💡 Ideas

- Add public URL to use the `install` executable like `get.libsh.adnoctem.co` using GitHub Pages
- Consider native Bash array helpers inspired by [`krebs/array`](https://github.com/krebs/array), starting with
  membership and first-index lookup. Review empty arrays, literal values and Bash 4.0 compatibility before implementation.

## 🔗 Links

_TBA.._
