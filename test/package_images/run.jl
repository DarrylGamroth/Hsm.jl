using Pkg

ENV["JULIA_PKG_PRECOMPILE_AUTO"] = "0"
mktempdir() do project
    Pkg.activate(project)
    Pkg.develop([
        PackageSpec(path=dirname(dirname(@__DIR__))),
        PackageSpec(path=joinpath(@__DIR__, "DispatchMachine")),
    ])
    Pkg.precompile(["DispatchMachine"]; strict=true)

    # Install the handler package only after the machine image has been built.
    Pkg.develop(PackageSpec(path=joinpath(@__DIR__, "DispatchHandlers")))
    Pkg.precompile(["DispatchHandlers"]; strict=true)

    verify = joinpath(@__DIR__, "verify.jl")
    run(`$(Base.julia_cmd()) --startup-file=no --project=$project --compiled-modules=strict --pkgimages=existing $verify`)
end
