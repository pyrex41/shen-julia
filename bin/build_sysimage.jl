#!/usr/bin/env julia
# Sysimage builder for ShenJulia (PackageCompiler) with aggressive kernel precompilation.
# Run: julia --project=. bin/build_sysimage.jl
# Produces ShenJulia.sys in the project root (ShenJulia-<version>.sys when
# SHEN_KERNEL names a non-default kernel).
# Then use: julia --sysimage ShenJulia.sys --project=. -e '
#   using ShenJulia, ShenJulia.Prims, ShenJulia.Runtime: from_vec, cons, NIL;
#   using ShenJulia: F;
#   t0=time(); boot!(false); println("warm boot: ", time()-t0);
#   println("version: ", Prims.force(Base.invokelatest(F["version"])))
# '
#
# This captures as much of kernel load as possible:
# - First, precompile_kernel_to_file!() runs full prescan + bc_compile_top/compile_top (the codegen)
#   for all the kernel .kl files , snapshots pre-gen Julia srcs + bc BytecodeFunc (with Instr arrays + consts)
#   + ARITY/KDATA/PRIMS/BC_F state. Writes precompiled_kernel.jls .
# - The precomp_execution then does boot!(false) which (because .jls present) takes the fast replay path:
#   restore state + register_bc / compile_and_load only (no re-read_all, no re-codegen of cexpr etc).
# - Exercises after boot cover hot paths (APP, lists, prolog CPS via freezes/BIND, MKTREE deep trees,
#   reader, equal, stlib, self-tail, wrappers, etc) so PackageCompiler traces the generated funcs + VM.
# Result: warm boots (and even boots after build without --sysimage if .jls kept) target <5-10s.
# Cold boots unchanged (full path, unless .jls left from prior build).
# Compatible with MKTREE, BIND, _safe_caller, parallel prescan (used at pre-gen), hybrid bc+source, etc.
# Prioritizes precomp wins; bc VM integration is coordinated (pre-gen captures bc forms too).

using Pkg
Pkg.activate(dirname(@__DIR__))

using PackageCompiler

include(joinpath(@__DIR__, "select_kernel.jl"))
include(joinpath(@__DIR__, "project_preference.jl"))
const KERNEL = ShenKernelSelect.Kernels.requested()

proj = dirname(@__DIR__)
sysname = KERNEL == ShenKernelSelect.Kernels.DEFAULT_KERNEL ? "ShenJulia" : "ShenJulia-$KERNEL"
sysout = joinpath(proj, "$sysname.sys")

# The kernel is now baked into the module by bin/gen_kernel.jl (kernels/<version>/baked/),
# so there is NO per-boot codegen to pre-generate here. The job of this build is purely
# to native-compile (trace) the baked kernel methods + eval/reader/printer/launcher path
# into the sysimage, via the precompile_execution_file below.
using ShenJulia
using ShenJulia.Boot
if !(isdefined(ShenJulia.Prims, :HAS_BAKED_KERNEL) && ShenJulia.Prims.HAS_BAKED_KERNEL)
    error("baked kernel missing — run `julia --project=. bin/gen_kernel.jl` first")
end

# Precompile execution: boot (now via fast path) + extensive list/prolog/stlib/metaprog loads
# + direct calls + run_kl to cover as much post-kernel as possible for the sysimage trace.
# (The more exercised, the better the warm boot perf after.)
precomp_script = joinpath(proj, "sysimage_precompile.jl")
open(precomp_script, "w") do io
    write(io, """
    using ShenJulia
    using ShenJulia: F
    using ShenJulia.Prims
    using ShenJulia.Runtime: from_vec, cons, NIL
    boot!(false)
    println("sysimage precomp: kernel booted (fast path), version=", Prims.GLOBALS["*version*"])
    v = Prims.force(Base.invokelatest(F["version"]))
    println("  verified version=", v)

    # Heavy representative workloads to trace lists, prolog (CPS freezes/BIND), deep trees (MKTREE),
    # reader, equal, stlib init side effects, self-tail, APP/PARTIAL, wrappers, load etc.
    cd(joinpath(@__DIR__, "kernels", "$KERNEL", "tests")) do
        for testf in ("powerset.shen", "cartprod.shen", "prolog.shen", "einsteins-riddle.shen",
                      "n queens.shen", "prime.shen", "search.shen")
            try; Prims.force(F["load"](testf)); println("  precomp loaded ", testf); catch e; end
        end
        # Exercise loaded fns (cover map-like, powerset, prolog queries, nqueens etc)
        xs = from_vec(collect(1:6))
        try; res=Prims.force(Base.invokelatest(F["powerset*"], xs)); println("  powerset* len=", length(collect(res))); catch; end
        try; Prims.force(Base.invokelatest(F["cartprod*"], from_vec([1,2]), from_vec([:a,:b]))); catch; end
        try; res=Prims.force(Base.invokelatest(F["prime*"], 30)); println("  primes to 30: ", res); catch; end
        # Some direct prim + run_kl to cover more paths
        try; println("  2+3=", Prims.force(Base.invokelatest(F["+"],2,3))); catch; end
        try; run_kl_string("(define sysimg-square X -> (* X X))"); println("  define via run_kl: ok"); catch; end
        try; println("  square 9=", Prims.force(Base.invokelatest(F["sysimg-square"], 9))); catch; end
        println("sysimage precomp: list/prolog/stlib exercises done")
    end

    # Exercise the standard-launcher / eval / print / script path that the bin/shen
    # CLI drives. This is the bifrost-critical path: without tracing it, a fresh
    # --sysimage process pays ~40s of first-call JIT for the reader + eval + printer +
    # launcher on the very first `eval`/`script` invocation. Run via with_shen_stack so
    # the Task-stack machinery is traced too.
    function _exercise_launcher(args)
        argv = NIL
        for a in Iterators.reverse(args); argv = cons(a, argv); end
        try
            Prims.with_shen_stack() do
                Base.invokelatest(F["shen.x.launcher.main"], argv)
            end
        catch e; end
    end
    _exercise_launcher(["shen", "eval", "-e", "(+ 40 2)"])
    _exercise_launcher(["shen", "eval", "-e", "(cons 1 (cons 2 ()))"])
    _exercise_launcher(["shen", "--version"])
    println("sysimage precomp: launcher/eval/print path exercised")
    """)
end

println("Building ShenJulia sysimage (this will take minutes and significant RAM; one-time cost)...")
# cpu_target controls portability vs peak speed:
#   - unset            -> PackageCompiler default (native): fastest on THIS machine,
#                         but the image may SIGILL on an older/different CPU.
#   - SHEN_SYSIMAGE_CPU_TARGET="generic"  -> portable across CPUs of the same arch
#                         (used by the release CI so a downloaded .sys runs anywhere).
#     A good portable-but-fast value for x86-64 is e.g.
#     "generic;sandybridge,-xsaveopt,clone_all;haswell,-rdrnd,base(1)".
ct = get(ENV, "SHEN_SYSIMAGE_CPU_TARGET", "")
kw = (; sysimage_path = sysout, precompile_execution_file = precomp_script)
isempty(ct) || (kw = (; kw..., cpu_target = ct))
with_project_preference() do
    create_sysimage(["ShenJulia"]; kw...)
end

println("Sysimage written: ", sysout)
println("Size: ", filesize(sysout) / 1024 / 1024, " MiB")
println("Also produced: precompiled_kernel.jls (for fast boots even without sysimage)")
println("To measure warm: julia --sysimage ", sysout, " --project=. -e 'using ShenJulia, ShenJulia.Prims, ShenJulia: F; using ShenJulia.Runtime: from_vec, cons, NIL; t0=time(); boot!(false); println(\"warm boot: \", time()-t0, \"s\"); println(\"ver: \", Prims.force(Base.invokelatest(F[\"version\"])))' ")
println("To measure run-tests micro (SKIP): SKIP_TESTS=1 julia --sysimage ", sysout, " --project=. run-tests.jl")
rm(precomp_script; force=true)
