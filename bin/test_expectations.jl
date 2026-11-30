# What a complete test run looks like on each release. The runners fail when a file
# is missing or a count differs, so a suite that silently runs nothing, or less
# than it should, cannot pass. Update an entry only with the new release's own
# counts.
const EXPECTED = Dict(
    "43.4" => (
        kerneltests = 154,
        regressions = ["factoriser-cond.shen" => 9],
        extensions = 178,
    ),
    "43.7" => (
        kerneltests = 157,
        regressions = ["factoriser-cond.shen" => 9, "long-forms.shen" => 6],
        extensions = 239,
    ),
)

function expected_for(version)
    haskey(EXPECTED, version) && return EXPECTED[version]
    println(stderr, "no entry for kernel $version in bin/test_expectations.jl")
    exit(1)
end

function require_files(root, files)
    missing_files = [f for f in files if !isfile(joinpath(root, f))]
    isempty(missing_files) && return nothing
    println(stderr, "FAIL: missing test file(s) under $root: ", join(missing_files, ", "))
    exit(1)
end
