# The selected release's extension suite (tests/extensions/runme.shen), run from
# the release directory as upstream runs it from the kernel root.
#
# Exits 1 if the runner is missing, loading it raises, any assertion failed, or the
# passed count differs from bin/test_expectations.jl.
include(joinpath(@__DIR__, "select_kernel.jl"))
include(joinpath(@__DIR__, "test_expectations.jl"))
using ShenJulia
using ShenJulia: Prims, Kernels
const F = Prims.F
boot!(false)
const VER = Base.invokelatest(F["version"])
println("kernel ", VER)
const WANT = expected_for(VER)
const ROOT = Kernels.kernel_dir(VER)
const RUNNER = "tests/extensions/runme.shen"
require_files(ROOT, [RUNNER, "tests/extensions/harness.shen"])

const PROBLEMS = String[]
cd(ROOT) do
    Prims.with_shen_stack() do
        try
            Prims.force(Base.invokelatest(F["load"], RUNNER))
        catch e
            e isa InterruptException && rethrow()
            push!(PROBLEMS, "$RUNNER raised: " *
                  (e isa ShenJulia.Runtime.ShenExcn ? e.msg : sprint(showerror, e)))
        end
    end
end
const PASSED = get(Prims.GLOBALS, "extension-tests.*passed*", nothing)
const FAILED = get(Prims.GLOBALS, "extension-tests.*failed*", nothing)
PASSED == WANT.extensions && FAILED == 0 || push!(PROBLEMS,
    "expected $(WANT.extensions) passed and 0 failed, got " *
    "passed=$(something(PASSED, "none")) failed=$(something(FAILED, "none"))")
foreach(p -> println("\nFAIL: ", p), PROBLEMS)
println("\nrun_extensions: kernel $VER, ", isempty(PROBLEMS) ? "PASS" : "FAIL",
        " (passed=$(something(PASSED, "none")) failed=$(something(FAILED, "none")))")
exit(isempty(PROBLEMS) ? 0 : 1)
