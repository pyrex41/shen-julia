# For the sysimage builders; include after select_kernel.jl.
#
# PackageCompiler compiles in child processes whose load path is the project alone,
# so the load-path preference from select_kernel.jl does not reach them. Run `f`
# with the selection written to the project's LocalPreferences.toml, then restore
# that file.

using TOML

function with_project_preference(f)
    path = joinpath(dirname(@__DIR__), "LocalPreferences.toml")
    old = isfile(path) ? read(path, String) : nothing
    prefs = old === nothing ? Dict{String,Any}() : TOML.parse(old)
    get!(prefs, "ShenJulia", Dict{String,Any}())["kernel"] =
        ShenKernelSelect.Kernels.requested()
    try
        open(io -> TOML.print(io, prefs), path, "w")
        return f()
    finally
        old === nothing ? rm(path; force = true) : write(path, old)
    end
end
