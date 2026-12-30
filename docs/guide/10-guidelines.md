# 10. Design guidelines and open questions

## Choose the smallest workable interface

1. **Locate the authoritative state.** Draw the allocation site and every route
   that reaches it. Demonstrate a write through one path and a read through a
   different path. An interpreter constraint alone cannot answer this question.
2. **Reuse a safe operation.** If the host already validates an edit, call it.
   When every reply is text, try a dispatcher first. Keep privileged commands
   separate from the ordinary user interface.
3. **Choose a scheduler.** For a small transactional update, use the host's
   concurrency primitive. For a state-owning thread, queue work for its next
   safe point. If the UI is the owner, evaluate a short operation directly.
   Reify a program when its continuations actually need to be inspected.
4. **Choose a result type.** Carry the indexed request through a queue if a
   caller needs a typed result. Preserve distinctions the caller can act on,
   including rejection, lost contact and cancellation. Define what is known
   about effects when a reply never arrives.
5. **Design the exit path before adding load.** Decide whether EOF ends the
   service, who closes admission, what happens to queued work, how shutdown
   is requested, and how callers learn that cleanup finished. Test a blocked
   command with a barrier. Measure the slowest operation that can delay exit.

For a counter behind a TVar, the first implementation might be a command
parser and two STM actions. For a simulator with a window on another thread,
a typed mailbox is justified by both ownership and the need to inspect
structured state. [Chapter 9](09-comparison.md) records the actual differences.

## Before using this outside a study

The examples assume trusted local operators. A remote console would need
authentication, authorization per operation, transport protection, an audit
trail and a policy for sensitive output. A restricted GADT by itself cannot
supply those. Bound input, outputs and queued work. Normalize untrusted text
before showing it in a terminal. Establish timeouts at cancellable boundaries
and isolate work that must be forcibly stopped. Document retention and
recovery of persistent state. Treat a lost acknowledgement as an unknown
outcome until the application can reconcile it.

## Questions with testable next steps

* **Can we specify a useful progress law?** Start with a bound on service time
  per command and a maximum number admitted per frame. Measure deadline misses
  and worst-case queue latency under bursts. Compare draining a snapshot to a
  fixed budget. A useful result must also specify what happens to excess work.
* **When are two interpreters observationally equivalent?** Generate finite
  World scripts including incomplete input and compare normalized response
  traces. Then add a cancellation event and identify which observations require
  an explicit account of effects or time.
* **Can two regions cooperate without leaking a runner?** Specify a scoped
  combinator for two independent servers and test whether either can address
  the other, whether an action can escape and whether cyclic waits are
  possible. A linear handle might track consumption. Proving progress or
  correct cleanup would require more than a use count.
* **What is the right model of a stateful frontend?** Add history, bindings or
  a state-sensitive prompt. Compare a machine producing a free client of raw
  reads with a polynomial description of the same interaction. Specify the
  observable dialogue before claiming a correspondence.
* **Which retries are sound?** Add a persistent request identifier to the job
  database. Interrupt execution between database commit and reply publication.
  Check how a second submission learns the old result. Repeat with an
  external effect that cannot participate in the same transaction.

The central result of this study is a small reusable loop with explicit
assumptions. The most instructive differences between examples appear at
the boundary where that loop hands ownership back to the application.

[Return to the gallery](../../README.md#example-gallery).
