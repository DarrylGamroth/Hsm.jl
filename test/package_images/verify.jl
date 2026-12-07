import Hsm
using DispatchMachine: DispatchMachine, Machine, dispatch_event!
using Libdl: dllist
using Test: @test, @testset

const VALSPLIT_VARIANT = only(ARGS)
VALSPLIT_VARIANT in ("registered", "patched") || error("Unknown ValSplit variant: $VALSPLIT_VARIANT")

function assert_package_image(mod)
    image = Base.pkgorigins[Base.PkgId(mod)].cachepath
    @test image isa String
    native_image = Base.ocachefile_from_cachefile(image)
    @test native_image in dllist()
    println(nameof(mod), " native image ", native_image)
end

function has_cached_native_code(f, types)
    world = Base.get_world_counter()
    for instance in Base.method_instances(f, types, world)
        isdefined(instance, :cache) || continue
        code = instance.cache
        while code !== nothing
            if code.min_world <= world <= code.max_world && code.invoke !== C_NULL
                return true
            end
            isdefined(code, :next) || break
            code = code.next
        end
    end
    return false
end

function check_event!(machine, event, payload, expected, observed)
    machine.observed = :none
    @test dispatch_event!(machine, event, payload) === expected
    @test machine.observed === observed
end

@testset "Load the machine image" begin
    @test !any(pkg -> pkg.name == "DispatchHandlers", keys(Base.loaded_modules))
    assert_package_image(DispatchMachine)
    if VALSPLIT_VARIANT == "patched"
        # Inspect the cache before constructing a machine or dispatching an event.
        for payload in (Int, Float64, String)
            @test has_cached_native_code(dispatch_event!, Tuple{Machine,Symbol,payload})
        end
    end
end

const LEAF = Machine(:none)
const CATCHLEAF = Machine(:none)
Hsm.transition!(LEAF, :Leaf)
Hsm.transition!(CATCHLEAF, :CatchLeaf)

@testset "Before loading downstream handlers" begin
    check_event!(LEAF, :Extend, 1, Hsm.EventHandled, :ancestor)
    check_event!(LEAF, :Extend, 1.0, Hsm.EventHandled, :ancestor)
    check_event!(LEAF, :Install, 1, Hsm.EventNotHandled, :none)
    check_event!(CATCHLEAF, :Catch, 1, Hsm.EventHandled, :Catch)
    check_event!(CATCHLEAF, :Catch, 1.0, Hsm.EventHandled, :Catch)
    check_event!(CATCHLEAF, :Catch, "payload", Hsm.EventHandled, :Catch)
end

# A top-level load gives later calls the new world while preserving both instances.
import DispatchHandlers

@testset "After loading downstream handlers" begin
    assert_package_image(DispatchHandlers)
    check_event!(LEAF, :Extend, 1, Hsm.EventHandled, :extension)
    check_event!(LEAF, :Extend, 1.0, Hsm.EventHandled, :ancestor)
    check_event!(LEAF, :Install, 1, Hsm.EventHandled, :installed)
    check_event!(LEAF, :Install, 1.0, Hsm.EventNotHandled, :none)
    check_event!(LEAF, :Missing, 1, Hsm.EventNotHandled, :none)
    check_event!(CATCHLEAF, :Catch, 1, Hsm.EventHandled, :specific)
    check_event!(CATCHLEAF, :Catch, 1.0, Hsm.EventHandled, :specific)
    check_event!(CATCHLEAF, :Other, 1, Hsm.EventHandled, :Other)
    check_event!(CATCHLEAF, :Catch, "payload", Hsm.EventHandled, :mixed_override)
    check_event!(CATCHLEAF, :Other, "payload", Hsm.EventHandled, :mixed_override)
end

@testset "Typed event handler and State catch-all" begin
    check_event!(CATCHLEAF, :TypedCatch, 1, Hsm.EventHandled, :typed)
    check_event!(CATCHLEAF, :TypedCatch, 1.0, Hsm.EventHandled, :TypedCatch)
end
