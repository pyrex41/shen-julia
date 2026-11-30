# Canonical kernel suite for the selected release ($SHEN_KERNEL): load harness.shen
# then the REAL kerneltests.shen, exactly as upstream Shen does, then the release's
# regressions. kerneltests.shen self-sets (maxinferences 1e7) on line 1 and manages
# tc. Only non-interactive stub: y-or-n? -> true. The harness asks it
# ("failed; continue?") once per failure.
#
# Exits 1 unless every file in bin/test_expectations.jl exists, the harness's last
# "passed ... N / failed ... M" report shows the expected N and no failure, and
# each regression prints its expected number of [OK] lines. The harness zeroes its
# counters at the end of kerneltests.shen, so the counts are read from the output.
include(joinpath(@__DIR__, "select_kernel.jl"))
include(joinpath(@__DIR__, "test_expectations.jl"))
using ShenJulia
using ShenJulia: Prims, Runtime, Kernels
const F = Prims.F; const G = Prims.GLOBALS
boot!(false)
const FAILURES = Ref(0)
Prims.define_named!("y-or-n?", 1, q -> (occursin("failed", string(q)) && (FAILURES[] += 1); true))
Prims.define_named!("char-stream?", 1, _ -> false)
const VER = Base.invokelatest(F["version"])
println("kernel ", VER)
@assert VER == Prims.BAKED_KERNEL
const WANT = expected_for(VER)
const TESTS = joinpath(Kernels.kernel_dir(VER), "tests")
const REGRESSIONS = [joinpath("regressions", f) => n for (f, n) in WANT.regressions]
require_files(TESTS, ["harness.shen"; "kerneltests.shen"; first.(REGRESSIONS)])

# Standard output, also kept in OUTPUT for the checks.
const OUTPUT = IOBuffer()
G["*stoutput*"] = Prims.mk_out_stream(
    s -> (print(stdout, s); print(OUTPUT, s)), () -> flush(stdout), "stdout")

function load_and_capture(f)
    take!(OUTPUT)
    Prims.force(Base.invokelatest(F["load"], f))
    println("\nloaded ", f)
    return String(take!(OUTPUT))
end

lastcount(text, label) = (m = collect(eachmatch(Regex("$label \\.\\.\\. (\\d+)"), text));
                          isempty(m) ? nothing : parse(Int, m[end][1]))

const PROBLEMS = String[]
cd(TESTS) do
    Prims.with_shen_stack() do
        load_and_capture("harness.shen")
        out = load_and_capture("kerneltests.shen")
        passed, failed = lastcount(out, "passed"), lastcount(out, "failed")
        passed == WANT.kerneltests && failed == 0 || push!(PROBLEMS,
            "kerneltests.shen: expected $(WANT.kerneltests) passed and 0 failed, got " *
            "passed=$(something(passed, "no report")) failed=$(something(failed, "no report"))")
        for (f, n) in REGRESSIONS
            ok = count(startswith("[OK]"), split(load_and_capture(f), '\n'))
            ok == n || push!(PROBLEMS, "$f: expected $n [OK] lines, got $ok")
        end
    end
end
FAILURES[] == 0 || push!(PROBLEMS, "the harness reported $(FAILURES[]) failure(s)")
foreach(p -> println("FAIL: ", p), PROBLEMS)
println("\nrun_canonical: kernel $VER, ", isempty(PROBLEMS) ? "PASS" : "FAIL",
        " (failures=$(FAILURES[]))")
exit(isempty(PROBLEMS) ? 0 : 1)
