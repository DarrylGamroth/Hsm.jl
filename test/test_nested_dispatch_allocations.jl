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

function dispatch_cycle!(sm, event, receipt)
    @assert Hsm.dispatch!(sm, :Work, receipt) === Hsm.EventHandled
    @assert Hsm.dispatch!(sm, event, receipt) === Hsm.EventHandled
    @assert Hsm.current(sm) === :Ready
    @assert Hsm.dispatch!(sm, :Reset) === Hsm.EventHandled
    return nothing
end

dispatch_bytes(sm, event, receipt) = @allocated dispatch_cycle!(sm, event, receipt)

@testset "Nested dispatch allocation contract" begin
    sm = Outer(Inner(0), 0)
    receipt = Receipt(3)

    # Work and Complete share a payload type and propagate to Root. Work
    # also dispatches to a distinct machine within the same measured cycle.
    dispatch_cycle!(sm, :Complete, receipt)
    @test dispatch_bytes(sm, :Complete, receipt) == 0
    @test Hsm.current(sm) === :Waiting
    @test sm.inner.total == sm.total == 6
end

end
