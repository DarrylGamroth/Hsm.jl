module DispatchHandlers

import Hsm
using DispatchMachine: AbstractMachine, Machine

Hsm.@on_event function (sm::AbstractMachine, ::Leaf, ::Extend, payload::Int)
    sm.observed = :extension
    return Hsm.EventHandled
end

Hsm.@on_event function (sm::Machine, ::Leaf, ::Install, payload::Int)
    sm.observed = :installed
    return Hsm.EventHandled
end

function Hsm.on_event!(sm::Machine, ::Val{:CatchLeaf}, ::Val{:Catch}, payload)
    sm.observed = :specific
    return Hsm.EventHandled
end

Hsm.@on_event function (sm::Machine, ::CatchLeaf, ::TypedCatch, payload::Int)
    sm.observed = :typed
    return Hsm.EventHandled
end

function Hsm.on_event!(sm::Machine, ::Val{:CatchLeaf}, event::Symbol, payload::String)
    sm.observed = :mixed_override
    return Hsm.EventHandled
end

end
