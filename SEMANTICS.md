# Semantic Requirements and Traceability

This document maps Hsm.jl's executable subset of UML state-machine semantics
to implementation and verification evidence. Semantic authority is
[UML 2.5.1, Clause 14.2](https://www.omg.org/spec/UML/2.5.1/PDF) and
[PSSM 1.0](https://www.omg.org/spec/PSSM/1.0/PDF). Hsm.jl uses one active leaf
in one implicit Region and keeps States and events public as `Symbol`s. A
completed composite can remain active without an active child; `current` then
returns that composite State until a later Transition leaves or reactivates it.

## Requirements

| ID | Requirement | Source | Implementation | Verification | Status |
|---|---|---|---|---|---|
| HSM-RTC-001 | An accepted event completes its exit/effect/entry processing before another event is dispatched; reentrant dispatch and transitions are rejected. | UML 14.2.3.9; PSSM 8.5.2 | transition-phase guards, `dispatch!`, `_begin_transition!` | `test_handler_rules.jl` | Implemented |
| HSM-STATE-001 | Initial activation follows the declared initial path and rejects targets outside its owner before running effects. A Transition exits active States from innermost to outermost, executes its effect, then enters target States from outermost to innermost. Exit and entry Behaviors see their own State in `current(sm)`. The effect sees the deepest retained ancestor or `:Root`. Transition kind is topology-derived: a composite source targeting its descendant is local and preserves the source State; a source-to-itself Transition is external and exits/re-enters the source; an event handler that performs its effect and returns `EventHandled` without selecting a Transition represents an internal Transition. Targeting an active containing State completes the source Region without reentry or default activation. | UML 14.2.3.8 and 14.2.3.9; PSSM 8.5.3 | `_transition_core!`, static state paths, `on_initial!`, handled event paths | `test_state_machine.jl`, `test_static_transitions.jl`, `test_active_state_visibility.jl`, `test_tracing.jl`, `test_type_stability.jl`, `test_runtime_regressions.jl` | Implemented |
| HSM-EVENT-001 | Event dispatch searches from the active leaf toward its ancestors. A genuine `EventNotHandled` allows the next ancestor to handle the event. A fired edge consumes the event, including a self-transition. A handler that reports a miss after firing or returns another value raises `HsmEventError`. Applicable named DSL handlers take precedence over catchalls at the same State. | UML 14.2.3.9; PSSM 8.5.2 | `dispatch!`, transition phase, per-state event switch | `test_handler_rules.jl`, `test_state_machine.jl`, `test_default_handlers.jl`, `test_type_stability.jl` | Implemented |
| HSM-EDGE-001 | A handler Transition has a static literal target while the public state/event representation remains `Symbol`. | Project performance contract | handler AST rewrite, `_StatePath`, ValSplit boundaries | `test_static_transitions.jl`, `test_type_stability.jl` | Implemented |
| HSM-HANDLER-001 | Entry and exit Behaviors execute only within an already selected Transition and cannot initiate another Transition. Choice guards and Transition effects likewise cannot start reentrant transition processing or recursive dispatch. | UML 14.2.3.4.3 and 14.2.3.9; PSSM 8.5.3 | handler macro validation and transition-phase guards | `test_handler_rules.jl`, `test_choice.jl` | Implemented |
| HSM-HIST-001 | Deep history restores the former active path, including a completed composite endpoint, without replaying defaults; shallow history restores the former direct child and follows its normal initial entry. | PSSM 8.5.7.4 | `transition_history!`, `_history_target`, static history target split | `test_history.jl`, `test_runtime_regressions.jl` | Implemented |
| HSM-HIST-002 | History is recorded independently per owning composite State. A nested FinalState clears only its directly owning Region history; enclosing Regions remember the completed composite. Completion by an ancestor target retains the last nonfinal child history. With no stored history, an explicit default-history Transition is used when declared; otherwise normal initial entry is used. Incoming and default-edge effects execute in that order before target entry. | PSSM 8.5.7.4 | `@historydef`, `@on_history_default`, `_HistoryDefaultAction` | `test_history.jl`, `test_runtime_regressions.jl`, including independent-owner, nested-completion, and default-history cases | Implemented |
| HSM-CHOICE-001 | Choice exits the source, runs its incoming effect, enters the containing State path if needed while preserving an already active owner, then evaluates all outgoing guards with the owner visible in `current(sm)`. | PSSM 8.5.7.3 | `@choice`, `_execute_static_choice_body!` | `test_choice.jl`, `test_active_state_visibility.jl`, `test_runtime_regressions.jl` ordering and guard tests | Implemented |
| HSM-CHOICE-002 | Choice always has an `else` edge and never becomes a stable active vertex. Only the selected outgoing effect and target entry execute. | UML 14.2; PSSM 8.5.7.3 | choice macro validation, `_choice_target_switch!` | `test_choice.jl` | Implemented |
| HSM-CHOICE-003 | After all guards are evaluated, Hsm.jl selects the first enabled guarded edge in source order. | Project-defined deterministic ChoiceStrategy | generated selector in `_rewrite_choice_macro` | `test_choice.jl` | Implemented deviation |
| HSM-FINAL-001 | A FinalState has no child States or State Behaviors. Entering it clears its Region's history. | UML 14.2; PSSM 8.5.3 and 8.5.5 | `@finaldef`, hierarchy validation, `_enter_final!` | `test_completion.jl` | Implemented |
| HSM-FINAL-002 | A nested FinalState completes its owning composite State; a top-level FinalState completes the machine. A FinalState does not accept events. | PSSM 8.5.5 | `_enter_final!`, lifecycle state, final-aware `dispatch!` | `test_completion.jl` | Implemented |
| HSM-COMP-001 | A simple State completes after synchronous entry, and a completed composite State generates a completion event scoped to that exact State. | PSSM 8.5.5 and 8.5.9 | `_schedule_simple_completion!`, `_schedule_completion!`, `@on_completion` | `test_completion.jl` | Implemented subset |
| HSM-COMP-002 | Pending completion events run before a later external event, including when an event handler fails after firing an edge. An unhandled completion event is discarded. | PSSM 8.4 and 8.5.9 | `_drain_completion_events!` | `test_completion.jl`, `test_handler_rules.jl` | Implemented |
| HSM-TERM-001 | A terminate target enters any required containing State path, terminates the entire machine without cleanup exits, and permits no later execution. | PSSM 8.5.7.1 | `@terminatedef`, `_enter_terminate!`, lifecycle guards | `test_terminate.jl` | Implemented adaptation |
| HSM-ABSTRACT-001 | States, handlers, and Pseudostate registrations declared for an abstract machine family are inherited by each concrete subtype. Concrete handlers may specialize shared behavior, including for parametric families. | Project API contract | abstract-family registries and generated handler methods | `test_abstract_type.jl`, `test_abstract_features.jl`, `test_super_macro.jl` | Implemented |
| HSM-MACRO-001 | Public macros preserve supported struct, `const` user-field, `where`, `@kwdef`, docstring, qualified-import, and lexical-scope forms and reject unsupported or unsafe syntax without partial transformation. | Project API and hygiene contract | macro parsers and scope-aware AST transformations | `test_macros.jl`, `test_macro_expansion.jl`, `test_hsmdef_edge_cases.jl`, `test_handler_rules.jl`, `test_docstrings.jl`, `test_macro_regressions.jl` | Implemented |
| HSM-TRACE-001 | Tracing observes initialization, dispatch, unhandled events, actions, and exit/effect/entry order without changing machine semantics. | Project observability contract | tracing callbacks around dispatch and transition phases | `test_tracing.jl` | Implemented |
| HSM-DIAGRAM-001 | Diagram tooling builds a format-neutral description from the statically registered machine hierarchy and possible Transition edges without constructing or executing the machine. The model represents terminate as a UML Pseudostate distinct from FinalState. The model is a registration inventory that retains inherited edges from overridden handlers, rather than an exact effective dispatch graph. PlantUML and Mermaid output retain every registered edge, use collision-free generated vertex identifiers, and document notation adaptations where a renderer lacks a native UML vertex. Diagram generation has no non-stdlib runtime dependency and is outside dispatch and Transition hot paths. Arbitrary handler bodies and manually implemented unregistered edges are not inferred. | Project tooling contract | `_diagram_transition_edge`, `diagram_model`, dependency-free PlantUML and Mermaid serializers | `test_diagrams.jl`, `test_diagram_regressions.jl` model, inheritance, semantic-edge, identity, adaptation, deterministic-output, IO, rejection, and container-render tests | Implemented |
| HSM-PERF-001 | Warmed library-owned handled, ancestor-handled, unhandled, external-self, action, nested-initial, abstract-family, choice, history, completion, and terminate paths infer concrete returns and allocate zero heap bytes when callbacks do not allocate. | Project performance contract | finite value splits and generated static kernels | `test_type_stability.jl`, `test_allocation_tests_alloccheck.jl`, `test_runtime_regressions.jl`, and feature-specific allocation assertions | Implemented |

## Review disposition — 2026-10-26

The review of source commit `bb00ed8` and the repairs on
`repair/main-review-findings` are recorded in [docs/REVIEW.md](docs/REVIEW.md).
MAIN-002 through MAIN-011 and MAIN-013 are repaired with dedicated semantic and
macro regression tests. MAIN-014's README block is executed directly by a test,
and MAIN-015's exported bindings now have attached documentation. MAIN-012 is
resolved by explicitly documenting and testing the existing registration
inventory contract; an effective dispatch graph is not claimed.

At that revision MAIN-001 remained open. The ValSplit event wrapper allocated
on Julia 1.10.12 with the freshly resolved dependency. The tested Julia 1.13.3
paths measured zero bytes.

## Event consumption and visibility

`@hsmdef` records when a handler fires an edge. A hand-written legacy machine
without execution-phase storage can detect a declined transition only when
the endpoint changes. The generated machines detect a fired self-transition
as well.

During traversal, each exit sees its own State until the Behavior returns.
The effect sees the common ancestor, and each entry sees the State being
entered. A choice guard and its outgoing effect see the choice owner. A
callback failure during exit, effect, guard evaluation, or entry before
target activation restores the previous `current` symbol. Callback side
effects already performed are retained. Once target activation starts,
failures during default initialization retain the endpoint reached.

If both a dispatched handler and its pending completion throw, Julia reports
the completion exception with the original exception in its exception stack.
A throwing end-trace callback on a standalone `transition!` can still leave
completion pending. The regression for a handler that throws after firing an
edge covers `dispatch!`.

The full Hsm suite passed in each of four runs on x86-64
Linux with one Julia thread and the standard system image. Julia 1.10.14 and
1.13.4 each ran with registered ValSplit 0.1.2 and with patch `feeee09`.
In the registered-dependency HSM-PERF-001 checks, a warmed Julia 1.10.14
leaf event previously allocated 64 bytes in two objects. With the positional
event switch, the leaf and typed catchall each measured zero bytes and zero
allocations on Julia 1.10.14 and 1.13.4. The visibility fixture warms the
exact static ancestor, direct Symbol, and choice calls, reserves its trace
buffer before each call, and checks the observed States. Each measured zero
bytes and zero allocations on both versions. The suite checks inference and
runs AllocCheck separately on concrete dispatch and history signatures.

A separate `dispatch!(::Probe, ::Symbol, ::Int)` measurement alternated a
declined leaf event handled by an ancestor's choice and an event returning
to the starting leaf. Entry, exit, and effect callbacks checked `current(sm)`.
After 1,500 warmup cycles, each of three batches of 100,000 dispatches had
zero bytes and zero allocations. Batch means were 65–67 ns/event on 1.10.14
and 19–21 ns/event on 1.13.4. These are single-machine timings.

Each concrete `@hsmdef` type owns its event switch. When Hsm supplies the
forwarding method for a State and payload, the switch selects the State and
event in one method and calls the handler directly. This avoids boxing when
a handler dispatches to another instance of its own type. A downstream
`on_event!(sm, ::Val, ::Symbol, arg)` override retains its normal dispatch
precedence, including when it is added after the switch has compiled.
Dispatch back into an instance already processing an event raises
`HsmEventError`.

The original three-event cycle used `dispatch!(::Peer, ::Symbol, ::Receipt)`
to forward work to a peer, complete the parent, and reset it. On `9742bb8`,
the call between the two switches boxed three `Receipt` payloads and three
`EventReturn` results on Julia 1.10.14 (96 bytes). On 1.13.4 it boxed
three `EventReturn` results (48 bytes). With the combined switch, five batches
of 30,000 cycles each allocated zero bytes and zero objects on both versions after
1,000 warmup cycles. Batch means ranged from 862–1,264 ns/cycle on 1.10.14
and 143–417 ns/cycle on 1.13.4 on a shared host. The regression in
`test_nested_dispatch_allocations.jl` checks both leaf and ancestor
forwarding, the states and effects on both instances, and reentrancy rejection.
It checks that a late override takes effect, that ambiguous downstream methods
raise `MethodError`, and that a more specific method resolves the ambiguity on
the same instance. It also covers dispatch between two concrete types in the
same abstract family.

An isolated comparison against Hsm 0.3.3 ran the RTC MediaSession and HSM
allocation tests at RTC commit `9e23f865`, on Julia 1.13.4 with ValSplit
`feeee09`. Both versions passed all 8,148 assertions. The replay matched
6,485 state observations and 587 delivered replies byte for byte. All 22
payload scenarios and eight Stop/Quit cases measured zero bytes and zero
allocations from warmed owner-side submission through reply delivery. The
Stop/Quit cases cover Ready and Running on both startup paths.

With the combined switch, the same RTC suite passed all 8,148 assertions
and all eight Stop/Quit paths again measured zero allocations through reply
delivery. The RTC native package image grew from 102,203,408 to 105,311,448
bytes (+3.0%) against the runtime source at `9742bb8`, with Julia 1.13.4,
the standard system image, and ValSplit `feeee09`.

On Julia 1.13.4, importing a downstream handler package updated dispatch on
existing instances with both registered ValSplit 0.1.2 and patched
`feeee09`. The patch also passed the two checks for cached native dispatch
specializations before the import. Registered 0.1.2 passed the behavior
checks but did not pass those native-cache checks.

Stable Julia CI runs `julia --startup-file=no test/package_images/run.jl`
on Linux. It builds the machine image before installing the handler package.
A fresh process loads both native images with cache creation disabled and
checks the same machine instances before and after the handler import. The
checks cover inherited and concrete handlers, typed payloads, catchalls, and
a downstream `on_event!(sm, ::Val, ::Symbol, arg)` override. Hsm ships the
patched ValSplit source at `feeee09` as `Hsm.ValSplit`. CI requires cached
native dispatch code for `Int`, `Float64`, and `String` before the first
event when loading an ordinary Hsm installation.

## Verification matrix

The test suite uses focused feature tests plus representative integration
configurations. It intentionally does not repeat the full Cartesian product of
every feature, inheritance form, and macro spelling.

| Capability | Standalone semantics | Integrated configurations | Performance evidence |
|---|---|---|---|
| Initialization, dispatch, propagation, and Transition ordering | `test_state_machine.jl`, `test_static_transitions.jl`, `test_tracing.jl` | abstract and parametric families in `test_abstract_type.jl` and `test_abstract_features.jl` | `test_type_stability.jl`, `test_allocation_tests_alloccheck.jl` |
| Shallow, deep, default, and independently owned history | `test_history.jl` | abstract-family history in `test_abstract_features.jl` | `test_history.jl`, `test_allocation_tests_alloccheck.jl` |
| Choice strategy, effects, ordering, and reentrancy rejection | `test_choice.jl`, `test_handler_rules.jl` | abstract-family choice in `test_abstract_features.jl` | `test_choice.jl` |
| Final States and completion events | `test_completion.jl` | abstract-family lifecycle in `test_abstract_features.jl` | `test_completion.jl` |
| Terminate Pseudostates | `test_terminate.jl` | abstract-family lifecycle in `test_abstract_features.jl` | `test_terminate.jl` |
| Macro forms, inheritance, hygiene, and diagnostics | `test_macros.jl`, `test_macro_expansion.jl`, `test_handler_rules.jl` | `@kwdef`, docstrings, qualified imports, abstract and parametric families | compile-time behavior; runtime paths are covered above |
| Tracing and runnable examples | `test_tracing.jl`, `test_examples.jl` | examples execute in fresh Julia processes | tracing callbacks are outside the library allocation contract |
| Static diagram model and PlantUML/Mermaid serialization | `test_diagrams.jl`; independent PlantUML 1.2026.6 and Mermaid CLI 11.16.0 container-render jobs in `ci.yml` | abstract-family registrations and the full supported control-vertex subset | tooling runs outside dispatch and Transition hot paths |

## Deliberate adaptations

- Hsm.jl derives Transition kind from handler outcome and source/target
  topology instead of exposing an explicit kind selector. Consequently, the
  same composite-source/descendant-target edge cannot currently be requested
  as external instead of local.
- PSSM delegates selection among multiple enabled choice edges to a
  `ChoiceStrategy`. Hsm.jl evaluates every guard, then uses the first enabled
  guarded edge in source order for deterministic embedded behavior.
- PSSM has an event pool. With one active Region and no asynchronous
  `doActivity`, Hsm.jl stores one pending completion source and drains it
  synchronously before returning control for another external event. It omits
  creation of completion events that have no registered completion Transition;
  this is observationally equivalent within the supported subset.
- PSSM terminate destroys the execution context Object. Hsm.jl must retain the
  Julia object, so it clears pending completion, stores `current == :Root`,
  marks the lifecycle terminated, and rejects later execution.
- Entry and exit connection-point Pseudostates are distinct from `on_entry!`
  and `on_exit!` State Behaviors. Only the Behaviors are implemented.

## Known gaps and out-of-scope semantics

The [release review](docs/review/UML_DESIGN.md#observable-gaps) records the
original reproductions. UML-01 and UML-02 are covered by the event and
visibility tests above. UML-03 remains open for early return from a declared
initial edge. An invalid choice target outside its owner now raises
`HsmStateError`, but validation still occurs after effects can run (UML-04).

| Gap | Disposition |
|---|---|
| Junction Pseudostates | Not implemented; use ordinary handler control flow or `@choice` when guards must be evaluated on arrival. |
| Entry/exit connection-point Pseudostates | Not implemented; direct static paths and entry/exit Behaviors cover the current single-Region use cases. |
| Fork, join, and orthogonal Regions | Out of scope because Hsm.jl has one active leaf and one implicit Region. |
| `doActivity` completion | Not implemented; completion support covers synchronous entry and completed implicit Regions. |
| Deferred event pools | Not implemented. Callers own any external event queue. |
| PSSM conformance suite | The local tests are requirement-derived but do not claim full PSSM conformance. |

When semantics change, update the requirement row, implementation link,
verification evidence, and gap disposition in the same change.
