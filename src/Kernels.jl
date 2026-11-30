# The ShenOSKernel releases this port supports, and how one is selected.
#
# Each release has one directory, kernels/<version>/: its vendored KLambda, tests,
# sources and libraries, plus baked/ (written by bin/gen_kernel.jl). To add a
# release, add one entry to KERNELS and populate the directory (see README.md).
#
# The kernel is compiled into the package, so SHEN_KERNEL selects it at build time.
# bin/select_kernel.jl turns the variable into a Julia compile-time preference,
# which gives each release its own package cache. This file has no dependencies so
# that scripts can include it before `using ShenJulia`.

module Kernels

# version => SHA-256 of ShenOSKernel-<version>.tar.gz (tag shen-<version>)
const KERNELS = [
    "43.4" => "15e7972e6bf0cd65d37c2eba85750b8839d2dbadda41027eae0c88e5017a2756",
    "43.7" => "55911dd95b719aa0eaeff8fbd926fcbbb9cfafab04dc01f6e283750b9461e487",
]
const DEFAULT_KERNEL = "43.7"
const SUPPORTED_KERNELS = first.(KERNELS)

const PACKAGE_UUID = Base.UUID("a1b2c3d4-e5f6-7890-abcd-ef1234567890")

kernel_dir(v::AbstractString) = joinpath(dirname(@__DIR__), "kernels", v)

function check_supported(v::AbstractString)
    v in SUPPORTED_KERNELS || error(
        "unsupported SHEN_KERNEL \"$v\" (supported: $(join(SUPPORTED_KERNELS, ", ")))")
    return String(v)
end

# The release named by $SHEN_KERNEL, or the default when it is unset or empty.
function requested()
    v = get(ENV, "SHEN_KERNEL", "")
    return isempty(v) ? DEFAULT_KERNEL : check_supported(v)
end

# The release to compile into the package. Only meaningful while precompiling.
function preferred()
    Base.record_compiletime_preference(PACKAGE_UUID, "kernel")
    prefs = Base.get_preferences(PACKAGE_UUID)
    return check_supported(get(prefs, "kernel", DEFAULT_KERNEL))
end

end # module Kernels
