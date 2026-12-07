module NestedDispatchAllocationTests

using Hsm
using Test

struct Receipt
    value::Int
end

@abstracthsmdef Family

@hsmdef mutable struct Inner <: Family
    total::Int
end

@on_event function (sm::Inner, ::Root, ::Work, receipt::Receipt)
    sm.total += receipt.value
    return Hsm.EventHandled
end

@hsmdef mutable struct Outer <: Family
    inner::Inner
    total::Int
end
@statedef Outer :Ready
@statedef Outer :Waiting

@on_initial function (sm::Outer, ::Root)
    return Hsm.transition!(sm, :Waiting)
end

@on_event function (sm::Outer, ::Root, ::Work, receipt::Receipt)
    return Hsm.dispatch!(sm.inner, :Work, receipt)
end

@on_event function (sm::Outer, ::Root, ::Complete, receipt::Receipt)
    sm.total += receipt.value
    return Hsm.transition!(sm, :Ready)
end

@on_event function (sm::Outer, ::Ready, ::Reset, arg)
    return Hsm.transition!(sm, :Waiting)
end

@hsmdef mutable struct Peer
    inner::Union{Nothing,Peer}
    total::Int
end
@statedef Peer :Ready
@statedef Peer :Waiting

@on_initial function (sm::Peer, ::Root)
    return Hsm.transition!(sm, :Waiting)
end

function forward!(sm::Peer, event, receipt)
    child = sm.inner
    if child === nothing
        sm.total += receipt.value
        return Hsm.EventHandled
    end
    return Hsm.dispatch!(child, event, receipt)
end

@on_event function (sm::Peer, ::Root, event::Work, receipt::Receipt)
    return forward!(sm, event, receipt)
end

@on_event function (sm::Peer, ::Waiting, event::LeafWork, receipt::Receipt)
    return forward!(sm, event, receipt)
end

@on_event function (sm::Peer, ::Waiting, event::Any, arg)
    return Hsm.EventNotHandled
end

@on_event function (sm::Peer, ::Root, ::Complete, receipt::Receipt)
    sm.total += receipt.value
    return Hsm.transition!(sm, :Ready)
end

@on_event function (sm::Peer, ::Ready, ::Reset, arg)
    return Hsm.transition!(sm, :Waiting)
end

function dispatch_cycle!(sm, event, receipt, work=:Work)
    @assert Hsm.dispatch!(sm, work, receipt) === Hsm.EventHandled
    @assert Hsm.dispatch!(sm, event, receipt) === Hsm.EventHandled
    @assert Hsm.current(sm) === :Ready
    @assert Hsm.dispatch!(sm, :Reset) === Hsm.EventHandled
    return nothing
end

function measure_cycle!(sm, event, receipt, work=:Work)
    measurement = @timed dispatch_cycle!(sm, event, receipt, work)
    return measurement.bytes, Base.gc_alloc_count(measurement.gcstats)
end

@testset "Nested dispatch allocation contract" begin
    sm = Outer(Inner(0), 0)
    receipt = Receipt(3)

    # Work and Complete share a payload type and propagate to Root. Work
    # also dispatches to a distinct machine within the same measured cycle.
    dispatch_cycle!(sm, :Complete, receipt)
    @test measure_cycle!(sm, :Complete, receipt) == (0, 0)
    @test Hsm.current(sm) === :Waiting
    @test sm.inner.total == sm.total == 6
end

@testset "Dispatch to a peer of the same concrete type" begin
    child = Peer(nothing, 0)
    parent = Peer(child, 0)
    receipt = Receipt(3)

    for work in (:Work, :LeafWork)
        before = child.total
        dispatch_cycle!(parent, :Complete, receipt, work)
        @test measure_cycle!(parent, :Complete, receipt, work) == (0, 0)
        @test Hsm.current(parent) === Hsm.source(parent) === :Waiting
        @test Hsm.current(child) === Hsm.source(child) === :Waiting
        @test child.total == parent.total == before + 2 * receipt.value
    end

    child.inner = parent
    @test_throws Hsm.HsmEventError Hsm.dispatch!(parent, :Work, receipt)
    child.inner = nothing
    @test Hsm.dispatch!(parent, :Work, receipt) === Hsm.EventHandled
    @test child.total == 15 && parent.total == 12

    # A later mixed method takes precedence over the named LeafWork handler.
    # Keep the child and parent alive so cached dispatch must be invalidated.
    old_world = Base.get_world_counter()
    @eval function Hsm.on_event!(sm::Peer, ::Val{:Waiting}, event::Symbol, arg::Receipt)
        sm.total += arg.value
        return Hsm.EventHandled
    end
    @test Base.invokelatest(Hsm.dispatch!, parent, :LeafWork, receipt) === Hsm.EventHandled
    @test parent.total == 15 && child.total == 15
    @test Base.invoke_in_world(old_world, Hsm.dispatch!, parent, :LeafWork, receipt) === Hsm.EventHandled
    @test parent.total == 15 && child.total == 18
end

@testset "Ambiguous downstream handler and its resolution" begin
    peer = Peer(nothing, 0)
    # The Waiting catchall specializes the state. This override specializes
    # the payload, so neither mixed method is more specific than the other.
    @eval Hsm.on_event!(::Peer, ::Val, ::Symbol, ::Int) = Hsm.EventNotHandled
    @test_throws MethodError Base.invokelatest(Hsm.dispatch!, peer, :LeafWork, 3)
    @test Hsm.source(peer) === Hsm.current(peer) === :Waiting

    @eval @generated function Hsm.on_event!(sm::Peer, ::Val{:Waiting}, ::Symbol, n::Int)
        return :(sm.total += n; Hsm.EventHandled)
    end
    @test Base.invokelatest(Hsm.dispatch!, peer, :LeafWork, 3) === Hsm.EventHandled
    @test peer.total == 3
end

end
