# Dictionary consistency for the selected release ($SHEN_KERNEL): the kernel's
# dictionary code and the host-native `hash` must agree on where a key lives.
# 43.5 moved the bucket rule into `shen.dict-index`; which rule applies is detected
# from the loaded kernel, not from its version. Writes through the kernel and reads
# through the host, then the reverse.
include(joinpath(@__DIR__, "select_kernel.jl"))
using ShenJulia
using ShenJulia: Prims, Runtime
const F = Prims.F

boot!(false)

const FAILED = Ref(0)
const RAN = Ref(0)
function check(label, ok)
    RAN[] += 1
    ok || (FAILED[] += 1; println("FAIL  ", label))
end

kl(name, args...) = Base.invokelatest(F[name], args...)
sh(src) = run_kl_string(src)
const INDEXED = haskey(F, "shen.dict-index")

# The bucket a key belongs in, computed with the host hash only.
function host_index(d, k)
    cap = kl("shen.dict-capacity", d)
    INDEXED || return Prims.kl_hash(k, cap)
    h = Prims.kl_hash(k, cap + 1)
    return 0 < h <= cap ? h - 1 : 0
end

function bucket_get(d, k)
    b = kl("<-address", d, 3 + host_index(d, k))
    while b isa Runtime.Cons
        Prims.equal(b.h.h, k) && return b.h.t
        b = b.t
    end
    return :absent
end

function main()
    println("kernel ", kl("version"), INDEXED ? " (shen.dict-index)" : " (hash bucket rule)")

    # Both call paths of the compiled kernel must reach one hash function.
    probe = Runtime.intern("probe")
    check("K_hash is the host hash", Prims.K_hash(probe, 20000) == Prims.kl_hash(probe, 20000))
    check("dynamic hash is the host hash", kl("hash", probe, 20000) == Prims.kl_hash(probe, 20000))
    check("evaluated hash is the host hash", sh("(hash probe 20000)") == Prims.kl_hash(probe, 20000))
    check("(fn hash) is the host hash", sh("((fn hash) probe 20000)") == Prims.kl_hash(probe, 20000))

    # No boolean: the host's equality treats `true` as 1 (Julia's Bool <: Number).
    keys = Any[sh(s) for s in ("alpha", "beta", "\"alpha\"", "0", "1", "-7", "2.5",
                               "[]", "[1 two \"three\"]", "[[a] [b c]]")]
    append!(keys, [Runtime.intern("k$i") for i in 1:200])

    # Before shen.dict-index, a size-1 dictionary indexes past its end (fixed in 43.5).
    for cap in (INDEXED ? (1, 2, 7, 64, 20000) : (2, 7, 64, 20000))
        # kernel write -> host read
        d = kl("shen.dict", cap)
        for (i, k) in enumerate(keys)
            kl("shen.dict->", d, k, i)
        end
        for (i, k) in enumerate(keys)
            check("kernel write, host read, cap $cap, key $i", bucket_get(d, k) == i)
        end
        check("count, cap $cap", kl("shen.dict-count", d) == length(keys))
        check("keys, cap $cap", kl("length", kl("shen.dict-keys", d)) == length(keys))

        # host write -> kernel read, replace and remove
        e = kl("shen.dict", cap)
        for (i, k) in enumerate(keys)
            slot = 3 + host_index(e, k)
            b = kl("<-address", e, slot)
            kl("address->", e, slot, Runtime.cons(Runtime.cons(k, i), b))
        end
        for (i, k) in enumerate(keys)
            check("host write, kernel read, cap $cap, key $i", kl("shen.<-dict", e, k) == i)
            kl("shen.dict->", e, k, -i)
            check("kernel replace seen by host, cap $cap, key $i", bucket_get(e, k) == -i)
        end
        for (i, k) in enumerate(keys)
            kl("shen.dict-rm", e, k)
            check("kernel remove seen by host, cap $cap, key $i", bucket_get(e, k) === :absent)
        end
    end

    # Equal numbers are one key; signed zero too, also inside compound keys.
    d = kl("shen.dict", 64)
    kl("shen.dict->", d, 1, "int")
    check("1.0 finds 1", kl("shen.<-dict", d, 1.0) == "int")
    check("1.0 finds 1 (host)", bucket_get(d, 1.0) == "int")
    kl("shen.dict->", d, sh("[1 -0.0]"), "zero")
    check("[1 0.0] finds [1 -0.0]", kl("shen.<-dict", d, sh("[1.0 0.0]")) == "zero")

    # The property vector, through put/get/unput/arity.
    pv = Prims.GLOBALS["*property-vector*"]
    sh("(put shen-julia.subject colour red)")
    check("put visible to host", bucket_get(pv, Runtime.intern("shen-julia.subject")) !== :absent)
    check("get after put", sh("(get shen-julia.subject colour)") == Runtime.intern("red"))
    sh("(unput shen-julia.subject colour)")
    check("unput", sh("(trap-error (get shen-julia.subject colour) (/. E gone))") ==
                   Runtime.intern("gone"))
    check("kernel arity of map", sh("(arity map)") == 2)
    check("map metadata visible to host", bucket_get(pv, Runtime.intern("map")) !== :absent)
    sh("(define shen-julia.dict-probe A B C -> A)")
    check("arity of a new define", sh("(arity shen-julia.dict-probe)") == 3)
    check("define metadata visible to host",
          bucket_get(pv, Runtime.intern("shen-julia.dict-probe")) !== :absent)
end

Prims.with_shen_stack(() -> Base.invokelatest(main))
println("test_dict: $(RAN[] - FAILED[]) passed, $(FAILED[]) failed")
exit(FAILED[] == 0 ? 0 : 1)
