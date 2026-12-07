using Pkg

# Reproduce the runtime source of feeee09 in a temporary copy of its base release.
function patched_valsplit(project)
    Pkg.add(PackageSpec(name="ValSplit", version=v"0.1.3"))
    valsplit = only(p for p in values(Pkg.dependencies()) if p.name == "ValSplit")
    checkout = joinpath(project, "ValSplit")
    cp(valsplit.source, checkout)
    patch = joinpath(@__DIR__, "valsplit-feeee09.patch")
    run(Cmd(`git apply $patch`; dir=checkout))
    blob = readchomp(`git -C $checkout hash-object src/ValSplit.jl`)
    @assert blob == "70e79b1982b6afd96d1a1e36edf2f8997b771d15" "ValSplit source differs from feeee09"
    return PackageSpec(path=checkout)
end

ENV["JULIA_PKG_PRECOMPILE_AUTO"] = "0"
for variant in ("registered", "patched")
    mktempdir() do project
        Pkg.activate(project)
        packages = [
            PackageSpec(path=dirname(dirname(@__DIR__))),
            PackageSpec(path=joinpath(@__DIR__, "DispatchMachine")),
        ]
        variant == "patched" && push!(packages, patched_valsplit(project))
        Pkg.develop(packages)
        Pkg.precompile(["DispatchMachine"]; strict=true)

        # Install the handler package only after the machine image has been built.
        Pkg.develop(PackageSpec(path=joinpath(@__DIR__, "DispatchHandlers")))
        Pkg.precompile(["DispatchHandlers"]; strict=true)

        julia = Base.julia_cmd()
        verify = joinpath(@__DIR__, "verify.jl")
        println("Verifying downstream dispatch on Julia ", VERSION, " with ", variant, " ValSplit")
        run(`$julia --startup-file=no --project=$project --compiled-modules=strict --pkgimages=existing $verify $variant`)
    end
end
