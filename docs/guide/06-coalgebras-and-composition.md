# 6. Coalgebras, polynomial functors and composition

A typed request has two kinds of choice. The caller chooses a command. The
callee chooses a reply from the set permitted by that command. This chapter
uses a total, set-based model to separate those choices. It then asks how far
the analogy reaches into [Core](../../src/Tilde/Core.hs).

## Established constructions

Take a set `C` of commands, including their parameters. For each `c` choose
a response set `R(c)`. A polynomial endofunctor on sets has the form

```text
P(X) = Σ c ∈ C . (R(c) → X)
```

The positions are commands and the directions at a position are possible
replies. For World, `Look` has string directions. Each `Take item` has one
unit direction in the success-only model. Adding a failure direction would
change that model.

A well-founded client returning a value in `A` has the usual tree description
`μX. A + P(X)`. At a leaf return a value. At a node choose a command and
provide a subtree for each answer. For first-order operations and the usual
free-monad construction, assigning handlers in another monad determines the
fold extending that assignment. The freer encoding puts the continuation in
`Step`, so the command family itself needs no `Functor` instance.
See [Hancock and Setzer](https://csetzer.github.io/articles/iopreprint.pdf),
[Kiselyov and Ishii](https://okmij.org/ftp/Haskell/extensible/more.pdf) and
[Niu and Spivak](https://arxiv.org/abs/2312.00990) for the background on
interaction, freer encodings and polynomial functors respectively.

A deterministic total responder with state `S` can be **modelled here** by a
coalgebra for a different endofunctor.

```text
F(X) = Π c ∈ C . (R(c) × X)
step : S → F(S)
```

Given a state, it must handle every command and produce a reply and next
state. The coalgebra is the map `step` together with its carrier. A final
coalgebra, when available, classifies observable behaviours. Calling every
implementation the final coalgebra would conflate a particular state
representation with its semantics.

## Pairing by hand

Let commands be `Inc` and `Get` with unit and natural-number replies.
A state `n` maps `Inc` to `((),n+1)` and `Get` to `(n,n)`. Starting at zero,
the [counter client](../../test/CoreSpec.hs) chooses `Inc` twice and `Get` once.
Feed each response into the corresponding continuation. The final answer
is two. Running the same fold at a fresh zero again gives two. Reusing the
resulting state would instead give four. This distinction is visible before
introducing any threads.

For Haskell, `Interp cmd (StateT s IO)` corresponds more closely to a family
of functions `cmd r -> s -> IO (r,s)`. Families indexed by reply type need
no functorial action on `cmd`. Calling every such family a natural
transformation would require specifying functors and a naturality condition.
Divergence, exceptions and mutable external state require additional semantics.
The infinite ticker also lies outside the well-founded tree account above.

## What composes?

| Construction | Meaning in the set model | Evidence here |
|---|---|---|
| Coproduct `P + Q` | choose one position from either interface | `(:+:)` and its interpreter |
| Dirichlet tensor `P ⊗ Q` | pair positions and pair their direction sets | no runtime concurrency policy follows |
| Substitution `P ∘ Q` | choose a `P` position and a `Q` position for each possible direction | useful for a fixed second round |
| Polynomial morphism `P → Q` | send positions forward and directions back at each position | `restrict` uses a reply-preserving map, a special case |

For the last row, mapping `CLook` to `Look` sends a position forward. The
backward function is identity on strings. A transformation from a query
returning an entire record to one returning just its name would need a
nontrivial backward map. The current `restrict` cannot express it directly.

## Interpretation and open work

A single `Read` may request an arbitrary number of `Raw` chunks. A single
polynomial morphism with one request per position cannot explain that loop
by itself. One can investigate a translator into a free client of `Raw` or
an explicitly stateful machine. Equating an arbitrary monad transformer with
a polynomial lens or an internal hom would require a precise translation and
a proof. This repository offers examples and no such general theorem.

Similarly, reifying the responder as a value would make transitions inspectable.
It would give replay only if all relevant inputs and state were captured.
Duplicating an immutable transition value that closes over one `TVar` would
still address the same mutable cell.

[Next, challenge the design](07-critical-review.md).
