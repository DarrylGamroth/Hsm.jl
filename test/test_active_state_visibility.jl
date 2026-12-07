module ActiveStateVisibilityTests

using Hsm, Test

@hsmdef mutable struct VisibilitySm
    trace::Vector{Tuple{Symbol,Symbol}}
    fail_entry::Bool
end

@statedef VisibilitySm :Origin
@statedef VisibilitySm :Waiting :Origin
@statedef VisibilitySm :Processing
@statedef VisibilitySm :Work :Processing
@statedef VisibilitySm :Active :Work
@statedef VisibilitySm :Default :Work
@finaldef VisibilitySm :Done :Processing
@terminatedef VisibilitySm :Stop :Processing
@historydef VisibilitySm :Processing

record!(sm::VisibilitySm, step::Symbol) = (push!(sm.trace, (step, current(sm))); nothing)

@on_initial function (sm::VisibilitySm, ::Root)
    return transition!(sm, :Origin)
end

@on_initial function (sm::VisibilitySm, ::Origin)
    return transition!(sm, :Waiting) do
        record!(sm, :initial_origin)
    end
end

@on_initial function (sm::VisibilitySm, ::Work)
    return transition!(sm, :Default) do
        record!(sm, :initial_work)
    end
end

@on_entry function (sm::VisibilitySm, state::Any)
    record!(sm, :entry)
    if sm.fail_entry && state === :Active
        error("entry failed")
    end
end

@on_exit function (sm::VisibilitySm, state::Any)
    record!(sm, :exit)
end

@on_event function (sm::VisibilitySm, ::Origin, ::Advance)
    @assert source(sm) === :Origin
    return transition!(sm, :Active) do
        @assert source(sm) === :Origin
        record!(sm, :effect)
    end
end

@on_event function (sm::VisibilitySm, ::Origin, ::Choose)
    return @choice sm :Processing begin
        record!(sm, :incoming)
        if current(sm) === :Processing
            transition!(sm, :Active) do
                @assert source(sm) === :Origin
                record!(sm, :outgoing)
            end
        else
            transition!(sm, :Default)
        end
    end
end

@on_event function (sm::VisibilitySm, ::Active, ::Repeat)
    return transition!(sm, :Active) do
        record!(sm, :effect)
    end
end

@on_event function (sm::VisibilitySm, ::Origin, ::ChooseOutside)
    return @choice sm :Processing begin
        if current(sm) === :Processing
            transition!(sm, :Origin)
        else
            transition!(sm, :Active)
        end
    end
end

@on_event function (sm::VisibilitySm, ::Processing, ::Finish)
    return transition!(sm, :Done) do
        record!(sm, :effect)
    end
end

@on_completion function (sm::VisibilitySm, ::Processing)
    record!(sm, :completion)
    return EventHandled
end

@on_event function (sm::VisibilitySm, ::Origin, ::Deep)
    return transition_history!(sm, :Processing, DeepHistory()) do
        record!(sm, :effect)
    end
end

function waiting(; fail_entry=false)
    sm = VisibilitySm(Tuple{Symbol,Symbol}[], fail_entry)
    empty!(sm.trace)
    return sm
end

advance!(sm) = dispatch!(sm, :Advance)
choose!(sm) = dispatch!(sm, :Choose)
function advance_dynamic!(sm)
    return transition!(sm, :Active) do
        record!(sm, :effect)
    end
end

function measure_traversal(advance::F) where {F}
    sm = waiting()
    sizehint!(sm.trace, 8)
    measurement = @timed advance(sm)
    @test measurement.value === EventHandled
    @test current(sm) === source(sm) === :Active
    @test sm.trace[1:2] == [(:exit, :Waiting), (:exit, :Origin)]
    @test last(sm.trace) === (:entry, :Active)
    return measurement.bytes, Base.gc_alloc_count(measurement.gcstats)
end

@testset "Active configuration during transition traversal" begin
    sm = VisibilitySm(Tuple{Symbol,Symbol}[], false)
    @test sm.trace == [(:entry, :Origin), (:initial_origin, :Origin), (:entry, :Waiting)]
    @test current(sm) === source(sm) === :Waiting

    for advance in (advance!, advance_dynamic!)
        sm = waiting()
        @test advance(sm) === EventHandled
        @test sm.trace == [
            (:exit, :Waiting), (:exit, :Origin), (:effect, :Root),
            (:entry, :Processing), (:entry, :Work), (:entry, :Active),
        ]
        @test current(sm) === source(sm) === :Active

        sm = waiting(; fail_entry=true)
        @test_throws ErrorException advance(sm)
        @test current(sm) === source(sm) === :Waiting
        sm.fail_entry = false
        @test advance(sm) === EventHandled
        @test current(sm) === :Active
    end

    sm = waiting()
    @test choose!(sm) === EventHandled
    @test sm.trace == [
        (:exit, :Waiting), (:exit, :Origin), (:incoming, :Root),
        (:entry, :Processing), (:outgoing, :Processing),
        (:entry, :Work), (:entry, :Active),
    ]
    @test current(sm) === source(sm) === :Active

    failed_choice = waiting(; fail_entry=true)
    @test_throws ErrorException choose!(failed_choice)
    @test last(failed_choice.trace) === (:entry, :Active)
    @test current(failed_choice) === source(failed_choice) === :Waiting

    invalid_target = waiting()
    @test_throws Hsm.HsmStateError dispatch!(invalid_target, :ChooseOutside)
    @test current(invalid_target) === source(invalid_target) === :Waiting

    empty!(sm.trace)
    @test dispatch!(sm, :Repeat) === EventHandled
    @test sm.trace == [(:exit, :Active), (:effect, :Work), (:entry, :Active)]

    @test transition!(sm, :Origin) === EventHandled
    empty!(sm.trace)
    @test dispatch!(sm, :Deep) === EventHandled
    @test sm.trace == [
        (:exit, :Waiting), (:exit, :Origin), (:effect, :Root),
        (:entry, :Processing), (:entry, :Work), (:entry, :Active),
    ]
    @test transition!(sm, :Origin) === EventHandled
    empty!(sm.trace)
    @test transition_history!(sm, :Processing, ShallowHistory()) === EventHandled
    @test sm.trace == [
        (:exit, :Waiting), (:exit, :Origin), (:entry, :Processing), (:entry, :Work),
        (:initial_work, :Work), (:entry, :Default),
    ]
    @test current(sm) === :Default

    empty!(sm.trace)
    @test dispatch!(sm, :Finish) === EventHandled
    @test sm.trace == [
        (:exit, :Default), (:exit, :Work), (:effect, :Processing), (:completion, :Done),
    ]
    @test current(sm) === source(sm) === :Done
    empty!(sm.trace)
    @test transition!(sm, :Stop) === EventHandled
    @test isempty(sm.trace)
    @test isterminated(sm) && current(sm) === source(sm) === :Root
end

@testset "Warmed transitions with active-state queries" begin
    for traverse in (advance!, advance_dynamic!, choose!)
        measure_traversal(traverse)
        @test measure_traversal(traverse) == (0, 0)
    end
end

end
