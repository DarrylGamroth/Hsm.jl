module DispatchMachine

import Hsm

Hsm.@abstracthsmdef AbstractMachine

Hsm.@hsmdef mutable struct Machine <: AbstractMachine
    observed::Symbol
end

Hsm.@statedef AbstractMachine :Parent
Hsm.@statedef AbstractMachine :Leaf :Parent
Hsm.@statedef AbstractMachine :CatchLeaf

Hsm.@on_event function (sm::AbstractMachine, ::Parent, ::Extend, payload)
    sm.observed = :ancestor
    return Hsm.EventHandled
end

Hsm.@on_event function (sm::AbstractMachine, ::CatchLeaf, event::Any, payload)
    sm.observed = event
    return Hsm.EventHandled
end

Base.@noinline dispatch_event!(sm::Machine, event::Symbol, payload) =
    Hsm.dispatch!(sm, event, payload)

precompile(dispatch_event!, (Machine, Symbol, Int))
precompile(dispatch_event!, (Machine, Symbol, Float64))
precompile(dispatch_event!, (Machine, Symbol, String))

end
