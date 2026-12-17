# Shen/Julia

A [Julia](https://julialang.org) port of the Shen language, on the community
**ShenOSKernel 43.7** kernel by default, with **43.4** still supported.

> **Kernel lineage:** this vendors ShenOSKernel releases from
> [`Shen-Language/shen-sources`](https://github.com/Shen-Language/shen-sources)
> byte-for-byte, one directory per version under `kernels/`. `(version)` reports
> the selected one. Provenance and SHA-256 are in
> [`kernels/PROVENANCE.md`](kernels/PROVENANCE.md).

Shen programs compile to native Julia methods (one `K_<name>` method per Shen
function), so once warmed up this port runs compute-bound code **6–16× faster
than the reference SBCL port** (`shen-cl`) and passes the full official kernel
test suite on both kernels.

> **Heads-up about startup:** Julia compiles to native code *on first use*, so a
> from-source start spends ~10 s booting the kernel and the *first* call into the
> reader/evaluator pays a one-time JIT cost. The fix is a **sysimage** (a
> prebuilt, fully-native snapshot) — see [Startup time & sysimages](#startup-time--sysimages).
> With a sysimage, startup is ~0.5–1.5 s.

---

## Requirements

- **Julia 1.12** (the prebuilt release sysimages are pinned to this version — a
  sysimage built for one Julia minor version will not load on another; CI and
  the from-source path are only tested on 1.12).
- No other dependencies; `Project.toml`/`Manifest.toml` pin everything.

## Install

```bash
git clone git@github.com:pyrex41/shen-julia.git
cd shen-julia
julia --project=. -e 'import Pkg; Pkg.instantiate()'   # one-time dep install
```

The launcher is `bin/shen` (a thin shell wrapper around `julia`). Put `bin/` on
your `PATH` or call it directly.

## Quick start

```bash
# Evaluate an expression (prints the value)
./bin/shen eval -e "(+ 40 2)"                 # => 42

# Load a file, then evaluate against it
./bin/shen eval -l myprog.shen -e "(main)"

# Run a program quietly (no defun echo)
./bin/shen script myprog.shen

# Interactive REPL (Ctrl-D / EOF exits cleanly)
./bin/shen

# Version banner (names the kernel)
./bin/shen --version
```

The CLI mirrors the *standard* Shen launcher (`shen.x.launcher.main`), so the
`eval` / `script` / `--version` flags behave the same as on `shen-go`,
`shen-rust`, and `ShenScript`.

From Julia directly:

```julia
using ShenJulia
boot!(false)
run_kl_string("(define square X -> (* X X))")
run_kl_string("(square 12)")   # => 144
```

---

## Choosing the kernel

`SHEN_KERNEL` selects the release: `43.7` (the default) or `43.4`. Anything else
is an error that lists the supported versions.

```bash
./bin/shen eval -e "(version)"                    # => 43.7
SHEN_KERNEL=43.4 ./bin/shen eval -e "(version)"   # => 43.4
```

The kernel is compiled into the Julia package, so the variable is a build
selection that the launcher applies for you: each release gets its own package
cache, compiled once (the first start of a release is slow) and reused after
that. Switching back and forth does not recompile.

From your own Julia code, include the selector *before* loading the package:

```julia
include("/path/to/shen-julia/bin/select_kernel.jl")   # applies $SHEN_KERNEL
using ShenJulia
boot!(false)
```

`boot!` refuses to start if `SHEN_KERNEL` names a different release from the one
compiled in (for example a sysimage built for another kernel). All the test and
build scripts in `bin/`, and `run-tests.jl`, honour the variable.

---

## Startup time & sysimages

This is the one thing to understand about a Julia-hosted language.

| Path | Boot | First `eval`/`script` | When it's used |
|------|-----:|----------------------:|----------------|
| **From source** (no sysimage) | ~10 s | + one-time JIT of reader/evaluator | `SHEN_JULIA_NO_SYSIMAGE=1`, or no `.sys` present |
| **With sysimage** | ~0.5–1.5 s | negligible | default when `ShenJulia.sys` exists |

Why: the kernel’s ~1130 functions are **baked ahead of time** into the package
(`kernels/<version>/baked/kernel_generated.jl`) so Julia’s precompilation turns them into real native
methods — there is no per-startup `Core.eval` of the kernel. What a plain start
*can’t* avoid is Julia loading the package image and JIT-compiling the
reader/printer/evaluator on their first call. A **sysimage** captures all of that
as a native snapshot, so startup is dominated by process spin-up.

`bin/shen` automatically uses `./ShenJulia.sys` if it is present, or
`./ShenJulia-43.4.sys` under `SHEN_KERNEL=43.4`. A sysimage holds one kernel, so
**rebuild or delete an image made before a kernel change**: an old `ShenJulia.sys`
still runs the kernel it was built with. Controls:

```bash
SHEN_JULIA_SYSIMAGE=/path/to/ShenJulia.sys ./bin/shen ...   # explicit image
SHEN_JULIA_NO_SYSIMAGE=1 ./bin/shen ...                      # force the slow source path
```

### Get a sysimage

**Option A — download a prebuilt one** (recommended). Release assets are named
`ShenJulia-<os>-<arch>-julia<ver>.sys` for the default kernel and
`ShenJulia-kernel43.4-<os>-<arch>-julia<ver>.sys` for 43.4. Download the one
matching your platform **and Julia version**, then drop it in the repo root as
`ShenJulia.sys` (or `ShenJulia-43.4.sys`):

```bash
# example for macOS arm64 on Julia 1.12
curl -L -o ShenJulia.sys \
  https://github.com/pyrex41/shen-julia/releases/latest/download/ShenJulia-macos-aarch64-julia1.12.sys
./bin/shen --version    # now boots in ~1s
```

> A sysimage is tied to the **OS, CPU architecture, and Julia minor version** it
> was built for. If the download doesn’t match yours, build locally (Option B).
> A mismatched image fails to load (or, for a too-aggressive CPU target, can
> crash with an illegal-instruction error) — that’s the cue to rebuild.

**Option B — build locally** (a few minutes, significant RAM, one-time):

```bash
julia --project=. bin/build_sysimage.jl
# writes ./ShenJulia.sys, tuned natively for THIS machine
SHEN_KERNEL=43.4 julia --project=. bin/build_sysimage.jl
# writes ./ShenJulia-43.4.sys
```

PackageCompiler needs a C compiler. If it reports that `gcc`/`g++` is missing
(as in the macOS Nix shell), set `JULIA_CC=clang`.

---

## Baking *your* program into a fast-start sysimage

If you have a Shen program you run often and want it to start in ~1 s with its
own functions already native-compiled, bake a program-specific sysimage:

```bash
julia --project=. bin/build_app_sysimage.jl myprog.shen myprog.sys
```

This loads `myprog.shen` at build time, exercises it, and snapshots the result.
Run your program against it:

```bash
SHEN_JULIA_SYSIMAGE=myprog.sys ./bin/shen script myprog.shen
# or call a specific entry point:
SHEN_JULIA_SYSIMAGE=myprog.sys ./bin/shen eval -l myprog.shen -e "(main)"
```

For most programs the **base** `ShenJulia.sys` is already enough: boot is ~1 s and
loading your `.shen` on top is fast. Reach for a program-specific image only when
you want the program’s *own* functions precompiled too (tightest startup, e.g. a
CLI tool invoked repeatedly).

For an even more self-contained artifact (a tree-shaken kernel slice + your
program, optionally as its own sysimage), see the Yggdrasil builder
`bin/yggdrasil-build.jl`.

---

## Status

- **Kernels:** ShenOSKernel **43.7** (default) and **43.4**, each with its
  precompiled standard library (`kernels/<version>/klambda/stlib.kl`) loaded.
- **Tests:** each release's own `kerneltests.shen`, regressions and extension
  suite pass on that release; see [kernel qualification](#437--434-qualification).
- **Performance** (vs `shen-cl`/SBCL, the reference; per-trial median):

  | benchmark | shen-julia | shen-cl |
  |-----------|-----------:|--------:|
  | tak / fib / ack (compute) | 2.2 / 2.4 / 8.2 ms | 33 / 39 / 53 ms |
  | iota 100k | ~16 ms | 16.5 ms |
  | map / sum (allocation-heavy) | 1.25–1.78× cl | — |

  Compute-bound code is several times faster than SBCL; the only place SBCL still
  wins is allocation-heavy list code, because SBCL tags fixnums as immediates
  while Julia heap-boxes integers stored in `Any`.

## Building from source / for developers

The kernels are **baked ahead of time** — after changing any
`kernels/<version>/klambda/*.kl` file or the compiler's codegen you must
regenerate each release's `baked/` directory, then rebuild any sysimage:

```bash
julia --project=. bin/gen_kernel.jl
SHEN_KERNEL=43.4 julia --project=. bin/gen_kernel.jl
```

`hash` and `shen.hashkey` are host-native (`Compiler.NATIVE_OVERRIDES`), so that
numbers which are `=` share a dictionary key; the generator skips the KL defuns.

The **standard library** is the kernel's precompiled `stlib.kl`; it is baked
together with the kernel by `bin/gen_kernel.jl` and initialised at boot by
`stlib.initialise` (`kernels/<version>/lib/stlib/` holds the matching sources,
for reference).

### Adding the next kernel

1. Add one `"<version>" => "<archive sha256>"` entry to `KERNELS` in
   `src/Kernels.jl` (and change `DEFAULT_KERNEL` if it becomes the default).
2. `julia bin/sync-kernel.jl <version>` downloads the archive, checks its hash and
   writes `kernels/<version>/` (the default also owns `doc/` and `assets/`).
3. `SHEN_KERNEL=<version> julia --project=. bin/gen_kernel.jl` writes its `baked/`.
4. Diff the new `klambda/` against the previous release and check every changed
   defun against `NATIVE_OVERRIDES`, `WORLD_AGE_SENSITIVE`, `Boot.REPL_EOF_KL`
   and the dictionary test.
5. Add the release's test files and counts to `bin/test_expectations.jl`; the
   runners fail on a missing file or any other count.
6. Add the version to the CI matrices in `.github/workflows/` and run the
   acceptance commands below. Record the archive in `kernels/PROVENANCE.md`.

`julia bin/sync-kernel.jl --check` verifies every vendored tree against its archive.

### Acceptance (once per kernel)

```bash
export SHEN_KERNEL=43.7                           # then 43.4
julia --project=. bin/test_dict.jl                # kernel and host dictionaries agree
julia --project=. run-tests.jl                    # program tests
julia --project=. bin/run_canonical.jl            # kerneltests + regressions
julia --project=. bin/run_extensions.jl           # extension suite
bin/test_repl_eof.sh
```

The package also runs a small **precompile workload** (end of `src/ShenJulia.jl`):
it boots the kernel once while Julia precompiles the package, so the native code
for `shen.initialise`, `stlib.initialise` and the common eval/print paths is
cached in the package image, then restores every runtime table. Without it a
from-source start spends ~40 s JIT-compiling the kernel initialisation code; with
it a start without a sysimage takes ~5 s. Set `SHEN_JULIA_NO_WORKLOAD=1` before
the package is compiled to skip it.

Repository layout:

| Path | Role |
|------|------|
| `src/ShenJulia.jl` | Main module, `boot!`, `run_kl_string`, REPL |
| `src/Kernels.jl` | Supported kernel releases and selection |
| `src/Runtime.jl` | Symbols, `NIL`/`Cons`/`AbsVector`, streams, KL reader |
| `src/Compiler.jl` | KL → Julia codegen; `INLINE_PRIM` hot-path inlines |
| `src/Prims.jl` | Host primitives, `APP`/`PARTIAL`, `eval_kl`, baked-kernel include |
| `src/Boot.jl` | Kernel load (baked fast path + source fallback), `shen.initialise` + `stlib.initialise` |
| `kernels/<version>/` | Vendored release: `klambda/`, `tests/`, `extensions/`, `sources/`, `lib/` |
| `kernels/<version>/baked/` | **auto-generated** baked kernel + StLib (do not edit) |
| `bin/shen`, `bin/shen.jl` | CLI launcher |
| `bin/select_kernel.jl` | Applies `SHEN_KERNEL` to Julia scripts |
| `bin/sync-kernel.jl` | Vendor or verify a release archive by hash |
| `bin/gen_kernel.jl` | Ahead-of-time kernel generator |
| `bin/build_sysimage.jl` | Base sysimage builder (honours `SHEN_KERNEL`, `SHEN_SYSIMAGE_CPU_TARGET`) |
| `bin/build_app_sysimage.jl` | Bake a user `.shen` into its own sysimage |
| `bin/yggdrasil-build.jl` | Yggdrasil stage-2 standalone-artifact builder (certified for 43.4 and 43.7) |
| `bin/run_canonical.jl` | Run the official kerneltests harness and regressions |

---

## About Shen

Shen is [Mark Tarver’s](http://www.marktarver.com/) functional programming
language. This repository is a **port of its kernel**, intended for developers
working on Shen itself and for running Shen programs on the Julia runtime. For a
general-purpose environment, beginners should start at the
[main website](https://shenlanguage.org) and the
[mailing list](https://groups.google.com/forum/#!forum/qilang); other complete
implementations include the SBCL port and
[Shen/Scheme](https://github.com/tizoc/shen-scheme).

Language documentation: [shendoc](http://shenlanguage.org/shendoc.htm).

神
## Optional Nix environment

Nix is optional; the normal shen-julia build and launcher commands continue to work
with tools installed by any method. For a pinned development toolchain:

```sh
nix develop
```

The flake also exports `packages.toolchain` for composition by
[Bifrost](https://github.com/pyrex41/bifrost):

```sh
nix shell .#toolchain
```

If direnv is installed, `direnv allow` opts this checkout into the same dev
shell automatically. Nothing activates until that explicit authorization, and
Nix is never required at runtime.

## 43.7 + 43.4 qualification

Julia 1.12.7, aarch64-darwin, without a base sysimage.

| check | 43.7 | 43.4 |
|---|---|---|
| `bin/run_canonical.jl` | 157 passed, 0 failed; factoriser and long-forms regressions OK | 154 passed, 0 failed; factoriser regression OK |
| `bin/run_extensions.jl` | 239 passed, 0 failed | 178 passed, 0 failed |
| `run-tests.jl` | 19 / 19 | 19 / 19 |
| `bin/test_dict.jl` | 4224 / 4224 | 3382 / 3382 |
| `bin/test_repl_eof.sh` | 5 / 5 | 5 / 5 |

## 43.4 qualification (v0.4.0)

A fresh boot of `bin/run_canonical.jl` (`SHEN_JULIA_NO_SYSIMAGE=1`, Julia 1.12.7) passes all
154 canonical assertions with 0 failures, plus the 43.4 `regressions/factoriser-cond.shen`
checks. `run-tests.jl` passes its 19 program checks. `(version)` prints `43.4`.

## 43.2 qualification

A fresh boot of `bin/run_canonical.jl` (`SHEN_JULIA_NO_SYSIMAGE=1`, Julia 1.12.7) passes
all 154 canonical assertions with 0 failures. `(version)` prints `43.2`. No sysimage was
rebuilt for this move. The 43.1 record below is retained for history.

## 43.1 qualification

A fresh boot of `bin/run_canonical.jl` passes all 154 canonical assertions
(40 reports) on Julia 1.12.1. Set `SHEN_JULIA_NO_SYSIMAGE=1` after changing
kernels until rebuilding any sysimage. All 23 release KL files and 73 test
files match the verified community 43.1 release.

The separate `run-tests.jl` driver passes its 19 program checks. Its subsequent
informational harness has two failures, in typed-structure diagnostics and
Montague invalid parsing; both reproduce on the old 42.2 baseline. This
combined runner is a separate result from the fresh canonical run. See the
[portable receipt](doc/evidence/43.1/receipt.json) and retained logs.

## Reviewing a kernel with Bifrost

Run these optional maintainer commands from the repository root with the
standard Bifrost CLI, shen-compose 0.4.0, and two verified upstream source
trees. Set PREVIOUS to the baseline (for example 43.7) and CANDIDATE
to the new release. No kernel version is encoded in the profile.

```sh
bifrost kernel review --previous "$PREVIOUS" --kernel "$CANDIDATE" .
out=$(mktemp -d)
bifrost kernel compose --kernel "$CANDIDATE" --out "$out" .
bifrost kernel check --kernel "$CANDIDATE" --out "$out" .
```

The [upgrade layer](port/bifrost/upgrade.shen)
anchors checks to **hash**, **hashkey**.
These two definitions correspond to the native hash functions in Compiler.NATIVE_OVERRIDES. Review flagged definitions before accepting an upgrade.
The generated `$out/shen-julia/sys.shen` contains only the added checks.
Load it in a fresh session of the rebuilt port and require a successful exit and
`BIFROST-PASS shen-julia` followed by the expected runtime version.
To enforce both checks automatically, add `--runner ./shen --runner-arg script`
before the final dot in the check command for a launcher using `shen script FILE`.
Adjust the executable and arguments to match your launcher.
Composition alone does not switch the bundled kernel or certify the port.

## Bifrost upgrade adapter

Use a clean committed checkout and a Bifrost CLI with `kernel upgrade`.
The [adapter](bifrost-upgrade.json) runs in a separate clone.
Use the Julia environment from the flake. Supply SHEN_SUITE_COUNTS. The build generates the baked kernel and runs both canonical and extension tests. Changed regression files require review.

Set VERSION and SHA256 from the trusted upstream release. Commit values are
full upstream Git IDs. Suite counts are reviewed totals for the selected
release. SHEN_SUITE_COUNTS is a quoted pair of kernel and extension counts.

```sh
bifrost kernel upgrade "$VERSION" --sha256 "$SHA256" --execute \
  --out "$(mktemp -d)/candidate" .
```

Inspect the staged diff under the reported clone path. Only add `--pr`
when the local Git and gh accounts should publish the passing change.
