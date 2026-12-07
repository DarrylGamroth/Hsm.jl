using Test
using Hsm

@testset "Default Event Handlers" begin
    # Define a simple state machine for testing default handlers
    @hsmdef mutable struct DefaultHandlerTestSm
        log::Vector{String}
        handled::Bool
    end

    # Define state hierarchy
    @statedef DefaultHandlerTestSm :StateA
    @statedef DefaultHandlerTestSm :StateB :StateA
    @statedef DefaultHandlerTestSm :StateC :StateA

    # Initialize to StateB
    @on_initial function (sm::DefaultHandlerTestSm, ::Root)
        return Hsm.transition!(sm, :StateB) do
            push!(sm.log, "Initial transition to StateB")
        end
    end

    # Add on_initial handler for StateA (non-leaf state)
    @on_initial function (sm::DefaultHandlerTestSm, ::StateA)
        return Hsm.transition!(sm, :StateB) do
            push!(sm.log, "StateA initial handler transitions to StateB")
        end
    end

    # Default handler for StateB - should handle any event
    @on_event function (sm::DefaultHandlerTestSm, ::StateB, event::Any, arg)
        push!(sm.log, "Default handler for StateB received: $(event)")
        sm.handled = true
        return Hsm.EventHandled
    end

    # Regular handler for specific event in StateB
    @on_event function (sm::DefaultHandlerTestSm, ::StateB, ::SpecificEvent, arg)
        push!(sm.log, "Specific handler for SpecificEvent in StateB")
        return Hsm.EventHandled
    end

    # Default handler for StateA - should only be called if child states don't handle
    @on_event function (sm::DefaultHandlerTestSm, ::StateA, event::Any, arg)
        push!(sm.log, "Default handler for StateA received: $(event)")
        sm.handled = true
        return Hsm.EventHandled
    end

    # StateC has no handlers, so events should propagate to StateA

    # Test 1: Basic default handler in current state
    @testset "Default handler in current state" begin
        sm = DefaultHandlerTestSm(String[], false)

        # Clear log after initialization
        sm.log = String[]
        sm.handled = false

        # Send an arbitrary event that has no specific handler
        result = Hsm.dispatch!(sm, :UnknownEvent)

        @test result == Hsm.EventHandled
        @test sm.handled == true
        @test length(sm.log) == 1
        @test sm.log[1] == "Default handler for StateB received: UnknownEvent"
    end

    # Test 2: Specific handler should take precedence over default
    @testset "Specific handler precedence" begin
        sm = DefaultHandlerTestSm(String[], false)

        # Clear log after initialization
        sm.log = String[]
        sm.handled = false

        # Send event that has a specific handler
        result = Hsm.dispatch!(sm, :SpecificEvent)

        @test result == Hsm.EventHandled
        @test sm.handled == false # Specific handler doesn't set this flag
        @test length(sm.log) == 1
        @test sm.log[1] == "Specific handler for SpecificEvent in StateB"
    end

    # Test 3: Default handler in parent state
    @testset "Default handler in parent state" begin
        sm = DefaultHandlerTestSm(String[], false)

        # Transition to StateC which has no handlers
        Hsm.transition!(sm, :StateC)

        # Clear log after transition
        sm.log = String[]
        sm.handled = false

        # Send event - should be handled by StateA's default handler
        result = Hsm.dispatch!(sm, :AnotherEvent)

        @test result == Hsm.EventHandled
        @test sm.handled == true
        @test length(sm.log) == 1
        @test sm.log[1] == "Default handler for StateA received: AnotherEvent"
    end

end

@testset "Any-state named event on an ancestor with handlers" begin
    @hsmdef mutable struct GenericAncestorSm
        handled_at::Symbol
    end
    @statedef GenericAncestorSm :Parent
    @statedef GenericAncestorSm :Leaf :Parent
    @on_initial function (sm::GenericAncestorSm, ::Root)
        Hsm.transition!(sm, :Leaf)
    end
    @on_event function (sm::GenericAncestorSm, ::Parent, ::Other)
        Hsm.EventHandled
    end
    @on_event function (sm::GenericAncestorSm, state::Any, ::Observe)
        sm.handled_at = Hsm.source(sm)
        Hsm.EventHandled
    end

    sm = GenericAncestorSm(:none)
    @test Hsm.dispatch!(sm, :Observe) === Hsm.EventHandled
    @test sm.handled_at === :Parent
    @test Hsm.source(sm) === Hsm.current(sm) === :Leaf
end

@testset "Inherited state selection and mixed Symbol overrides" begin
    @abstracthsmdef HandlerFamily
    @hsmdef mutable struct HandlerA <: HandlerFamily
        observed::Symbol
    end
    @hsmdef mutable struct HandlerB <: HandlerFamily
        observed::Symbol
    end
    # Hand-written subtypes inherit the family's Symbol interface without
    # the concrete switch methods or lifecycle storage supplied by @hsmdef.
    mutable struct ManualHandler <: HandlerFamily
        current::Symbol
        source::Symbol
        observed::Symbol
    end
    Hsm.current(sm::ManualHandler) = sm.current
    Hsm.current!(sm::ManualHandler, state::Symbol) = (sm.current = state)
    Hsm.source(sm::ManualHandler) = sm.source
    Hsm.source!(sm::ManualHandler, state::Symbol) = (sm.source = state)

    @statedef HandlerFamily :Outer
    @statedef HandlerFamily :Leaf :Outer
    @statedef HandlerFamily :Other :Outer
    @statedef HandlerFamily :TypedLeaf :Outer
    @statedef HandlerFamily :PayloadLeaf :Outer
    @statedef HandlerFamily :ConcreteCatchall :Outer
    @statedef HandlerFamily :InheritedCatchall :Outer
    @on_event function (sm::HandlerFamily, ::TypedLeaf, ::OnlyFloat, payload::Type{Float64})
        Hsm.EventHandled
    end
    @on_event function (sm::HandlerA, ::Leaf, ::OnlyA)
        Hsm.EventHandled
    end
    @on_event function (sm::HandlerFamily, ::Outer, ::OnlyOuter)
        Hsm.EventHandled
    end
    @on_event function (sm::HandlerFamily, state::Any, ::Observe)
        sm.observed = Hsm.source(sm)
        Hsm.EventHandled
    end
    @on_event function (sm::HandlerFamily, ::PayloadLeaf, event::Any, payload::Number)
        sm.observed = event
        return Hsm.EventHandled
    end
    @on_event function (sm::HandlerA, ::PayloadLeaf, ::Update, payload::Int)
        sm.observed = :TypedUpdate
        return Hsm.EventHandled
    end
    Hsm.on_event!(sm::HandlerFamily, ::Val{:Other}, event::Symbol, payload) =
        (sm.observed = :mixed; Hsm.EventHandled)
    Hsm.on_event!(sm::HandlerFamily, ::Val{:ConcreteCatchall}, event::Symbol, payload::Number) =
        (sm.observed = :inherited_mixed; Hsm.EventHandled)
    @on_event function (sm::HandlerA, ::ConcreteCatchall, event::Any, ::N) where {N<:Number}
        sm.observed = event
        return Hsm.EventHandled
    end
    @on_event function (
        sm::HandlerFamily, ::InheritedCatchall, event::Any, payload::N,
    ) where {N<:Number}
        sm.observed = event
        return Hsm.EventHandled
    end
    Hsm.on_event!(sm::HandlerA, ::Val{:InheritedCatchall}, event::Symbol, payload::Number) =
        (sm.observed = :concrete_mixed; Hsm.EventHandled)

    for sm in (HandlerA(:none), HandlerB(:none), ManualHandler(:Root, :Root, :none))
        Hsm.transition!(sm, :Leaf)
        @test Hsm.dispatch!(sm, :Observe) === Hsm.EventHandled
        @test sm.observed === :Leaf
        Hsm.transition!(sm, :Other)
        @test Hsm.dispatch!(sm, :Observe) === Hsm.EventHandled
        @test sm.observed === :Outer
        @test Hsm.on_event!(sm, Val(:Other), :Observe, nothing) === Hsm.EventHandled
        @test sm.observed === :mixed
        Hsm.transition!(sm, :TypedLeaf)
        @test Hsm.dispatch!(sm, :Observe, Int) === Hsm.EventHandled
        @test sm.observed === :TypedLeaf
        Hsm.transition!(sm, :PayloadLeaf)
        @test Hsm.dispatch!(sm, :Update, 1) === Hsm.EventHandled
        @test sm.observed === (sm isa HandlerA ? :TypedUpdate : :Update)
        @test Hsm.dispatch!(sm, :Update, 1.5) === Hsm.EventHandled
        @test sm.observed === :Update
        @test Hsm.dispatch!(sm, :Unknown, 1) === Hsm.EventHandled
        @test sm.observed === :Unknown
        @test Hsm.dispatch!(sm, :Unknown, "inapplicable") === Hsm.EventNotHandled
        for (state, expected) in (
            (:ConcreteCatchall, sm isa HandlerA ? :Unknown : :inherited_mixed),
            (:InheritedCatchall, sm isa HandlerA ? :concrete_mixed : :Unknown),
        )
            Hsm.transition!(sm, state)
            @test Hsm.dispatch!(sm, :Unknown, 1) === Hsm.EventHandled
            @test sm.observed === expected
            sm.observed = :none
            @test Hsm.on_event!(sm, Val(state), :Unknown, 1) === Hsm.EventHandled
            @test sm.observed === expected
        end
    end

    @finaldef ManualHandler :Done
    @statedef ManualHandler :AwaitCompletion
    @on_completion function (sm::ManualHandler, ::AwaitCompletion)
        return Hsm.EventHandled
    end
    for target in (:Done, :AwaitCompletion)
        sm = ManualHandler(:Root, :Root, :none)
        @test_throws Hsm.HsmStateError Hsm.transition!(sm, target)
        @test Hsm.current(sm) === Hsm.source(sm) === target
    end
end
