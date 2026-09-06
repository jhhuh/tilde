# 6. Further directions

None of these are implemented; each is a paragraph on what the present design
would gain.

## Servers as state-threading coalgebras

The ambient server (`Interp cmd m`) gave us identity for free and cost us the
server as a value. The abstract picture has `Server cmd m = ∀r. cmd r → m (r, Server cmd m)`:
state threaded explicitly, so a server can be stepped, snapshotted, replayed and
handed two different ones to two clients when independence is wanted.
`Endpoint` is this object in *running* form — the state lives behind the handle
instead of in the type — which is why endpoints could be first-class without
giving up the ambient interpreter for the DSL itself.

## Composition: `+`, `⊗`, layers, `[P, Q]`

Polynomial functors give four composition operators where transformer stacks
give one. `+` lets a client speak several vocabularies; `⊗` puts independent
servers side by side (two X displays) as opposed to one server for a sum
(one display handling drawing and input, whose halves may share state);
a lens `Q → P` or a stateful `[P, Q]`-coalgebra layers a server on another —
the transformer case, seen from the interface side, with `lift` as the
inclusion lens. `Repl.Read` is one such layer (server of `Read`, client of `Raw`).

## Lifetimes × wiring

| discipline | lifetimes | wiring | analogue |
|---|---|---|---|
| ambient `Interp` (transformers) | one stack | path (`lift`) | transformer stack |
| region-tagged endpoints (this project) | tree: nested scopes | any, within a scope | `ST`, `withFile`, regions |
| linear endpoints | any partial order the dataflow realises | any | Poly wiring diagrams |

Regions constrain *when* an interpretation is in force, not *who* may talk to it:
within a scope any client may hold any in-scope endpoint. Linear types decouple
lifetime from lexical scope: an endpoint lives as long as the value flows —
created here, moved to another component, closed there — so servers may be born
and die in any order the program's dataflow allows. That is the wiring-diagram
picture with lifetimes attached: client/server as a means of monad composition
whose connection topology is a graph rather than a stack. The natural next rung
is **session types**, where a linear endpoint also carries a protocol and the
client/server duality becomes literal type duality. Not adopted here because
`-XLinearTypes` interacts poorly with ordinary `IO`/`StateT` code and would pull
in `linear-base`, and the Quake example has exactly one nested lifetime.

## Stateful REPLs

The REPL here is stateless: parse and render are pure functions of one line's
history. A REPL with `let` bindings, command history, or a prompt that reflects
state is a *stateful translator* between the outer and inner alphabets — a
coalgebra on `[Cmd, Text]` in Spivak's terms — and would become a fourth
`Interp` instance carrying its own state, still invisible to `repl`.
