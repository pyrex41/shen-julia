# Apply $SHEN_KERNEL. Include this BEFORE `using ShenJulia`.
#
# The default release needs nothing. For any other, kernels/<version>/baked/Project.toml
# (which carries the preference `kernel = "<version>"`) joins the load path, and Julia
# loads, or compiles once, the package cache built for that release.

module ShenKernelSelect

include(joinpath(dirname(@__DIR__), "src", "Kernels.jl"))

function select!()
    v = try
        Kernels.requested()
    catch e
        println(stderr, "shen-julia: ", e.msg)
        exit(2)
    end
    if v != Kernels.DEFAULT_KERNEL
        env = joinpath(Kernels.kernel_dir(v), "baked")
        env in LOAD_PATH || insert!(LOAD_PATH, min(2, length(LOAD_PATH) + 1), env)
    end
    return v
end

end # module ShenKernelSelect

ShenKernelSelect.select!()
