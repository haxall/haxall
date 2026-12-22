<!--
author:     Brian Frank
created:    6 Nov 2026
copyright:  Copyright (c) 2026, SkyFoundry LLC, All Rights Reserved
-->

# axon Design

The axon pod implements the Axon language: parser, AST, evaluation
context, and the core library of Axon funcs implemented in Fantom.

## Organization

- `fan/parser/`: tokenizer and parser producing the AST
- `fan/ast/`: AST nodes; every node is a const `Expr` with `eval`
- `fan/lib/`: Fantom funcs (`FantomFn`), thunks, FFI, RPC
- `fan/stream/`: lazy stream pipelines (`MStream`)
- `fan/xeto/`: xeto bindings and validation of axon source
- `AxonContext`: frame stack, variable resolution, top-level lookup
- `AxonFrame`: `EvalFrame` and `CallFrame`
- `AxonScope`: lexical variable scope
- `Callable`: function values

## Functions

`Fn` is the AST definition of a function.  `Callable` is the type of
a function value at runtime; Fantom funcs that take an Axon func use
`Callable`.

- `TopFn`: top-level func in the namespace; it is both an `Fn` and a
  `Callable`.  `FantomFn`, `LazyFantomFn`, and `CompFn` subclass it.
- `Lambda`: anonymous func expression.  It is never a value itself:
  evaluating it returns a `Closure` over the current scope.
- `Closure`: a lambda paired with the `AxonScope` it was evaluated
  in.  It is mutable because the scope is.
- `ConstClosure`: a lambda paired with an immutable snapshot of its
  scope, created by `toConst`.
- `FilterCallable`, `FantomCallable`: adapt a filter or Fantom func.

`Fn.callNested` is the only way a function body runs.  `TopFn.call`
checks security and calls it with no parent scope; closures call it
with their captured scope as parent.  `Fn` itself has no `call`, so a
lambda cannot run outside its closure.

## Scopes and Frames

`AxonContext` keeps a stack of frames for calls, traces, and
`curFunc`.  Each frame has an `AxonScope` for its variables:

- `EvalFrame`: root expression eval or a switch case body
- `CallFrame`: a func call; its constructor sets its params in its
  scope.  `Fn.callNested` is kept small since it is the hot path of
  every closure call and must stay inlined by the JIT

Variable scope is lexical, not dynamic: a scope's parent is the scope
the func was defined in, never the caller's.  A `TopFn` call has no
parent, so it cannot see the caller's locals.  `FantomFn` runs in the
caller's scope since natives have no locals of their own.

`AxonScope` is a single class.  Different kinds of scope are handled
with private markers in its vars map rather than subclasses, which
keeps every lookup a plain monomorphic call on the hot path:

- `nullVal`: stored for a null value so a lookup is one hash lookup
  that tells "bound to null" apart from "not bound"
- `notFound`: returned by `lookup` if the name is not in the chain
- `notConst`: stored by `toConstVars` for a captured value that could
  not be made immutable

The markers never escape `AxonScope` except `notFound` and `notConst`
returned from `lookup` to `AxonContext.resolve`.  `get`, `has`, and
`effective` treat a `notConst` var as undefined.  Fantom callers
create scopes with `AxonScope()` and fill them with `set`, and nest
them with `AxonScope.makeNested` to bind names for a block such as a
template loop body.
`AxonContext.callIn` runs a func with a caller supplied scope for
component calls that seed `this` and read back the call's variables.

## Switch

Each case is a `SwitchCase` of a `Pattern`, an optional guard, and a
body.  `SwitchCase.matchScope` is the one place a case is matched: it nests a
scope in the given parent, matches the pattern which sets its bindings
in that scope, and evaluates the guard in it.  It returns
the scope for the body, or null to try the next case.  The parent is
passed in so a host such as sketch matches against its own scope; the
switch passes `curScope` and runs the body in an `EvalFrame`.

Patterns are AST nodes which never evaluate; `match` tests a subject
and sets the names bound with `as` in the scope.  A scope that fails to
match is discarded with any names a pattern set before it failed.
`default` runs in its own nested scope like a case body.  Dict patterns
do not nest and nothing in a pattern reads from the database: a guard
is the place for tests a pattern cannot express.

## Await

`Await` is a unary operator on a future.  It binds tighter than `+`
and looser than a dot or call, as in C# and TypeScript.  The parser
only allows it in the root expr of `Parser.parse`, in three positions:

- a top-level statement
- the value of a top-level def or assign
- the body of a top-level `try`

"Top-level" is the root expr or a statement of the root `do` block.
The parser keeps each await it parses and `checkAwaits` matches them
to the legal positions; any other await is a syntax error, including
one in a lambda or a top-level func.  Every limit is a compile error
so lifting one later changes no legal code.

A root with an await is an `AsyncBlock`, so a body with no await is
still a plain `Block`.  `AsyncBlock.eval` runs the statements up to an
await, evaluates its operand, and passes the rest of the body to
`AxonContext.onAwait` as the ok and err callbacks:

- `onAwait` is the one hook for a host.  The default returns
  `onOk(val)` for a value that is not a future, and `Future.then` for
  a `concurrent::Future`; that blocks in the Java VM.  So the result
  of an async root is a value, or a future of its last statement
- the callbacks run the rest in an `AsyncFrame` with the scope the
  root started in, under `AxonContext.cur`.  A host that completes a
  future outside an evaluation must install a context first
- the catch of a `try await` is run by the err callback.  It also
  gets an error raised before there is a future
- `Await.eval` itself raises an error; only `AsyncBlock` runs one
- the error var of a `catch` is a dict.  For a `XetoErr` it starts
  with the meta of the error, so the tags a server sent with a remote
  error are there
- `throw` of a Fantom `Err`, which only an FFI can make, raises it as
  it is.  A client throws `CancelledErr()` to stop with nothing shown

## RPC

`AxonRpc.marshal` turns an expr into a dict a client sends to a
server, and `AxonRpc.eval` runs it there.  The expr is sent as text
with each value it needs as a tag:

- a local var in scope is sent by value under its name.  A lambda
  param is not in scope, so it stays in the expr
- a path of bare getters on `this`, such as `this.foo.bar`, is
  evaluated by the client and sent as the var `this_foo_bar`.  The
  FFI reads each getter if the context has one, else `Comp.get`

## Actor Local Context

Fantom funcs find their context with `AxonContext.cur`, which
reads the actor local.  `AxonContext.run` installs the context as the
actor local when it pushes the outermost frame of an evaluation, and
restores the previous context when that frame pops.  So:

- a context's Axon code always runs with that context installed, so
  natives see the right context, user, and project
- switching to a different context is only allowed by a fresh entry
  (`eval`, `evalExpr`, `callIn`, or a closure called on an empty
  stack); nested evaluation of other contexts forms a strict stack
- `FantomFn.call` verifies the actor local is its calling context and
  raises `ContextMismatchErr` rather than patching it, since a native
  running under the wrong context could run as the wrong user.  This
  catches Fantom code that changes the actor local inside an
  evaluation without restoring it, or re-enters a context that is
  mid-eval while another is installed.  `FantomFn.checkCx` turns the
  check off once it has proven itself in the field (about 23ns per
  native call)

## Const Closures

Closures capture a live mutable scope, so they cannot be stored in
dicts, lists, or grids.  `Callable.toConst` returns a const func:
`TopFn` and other const callables return themselves; `Closure`
snapshots its scope chain with `AxonScope.toConstVars` into a
`ConstClosure`; `FantomCallable` raises `NotImmutableErr`.

The snapshot keeps immutable values, converts lists and maps with
`toImmutable`, and stores `notConst` for anything else, typically
other local lambdas.  It snapshots the whole chain rather than only
the names the lambda uses, so there is no free variable analysis.

Each `ConstClosure` call wraps the readonly snapshot map with
`AxonScope.makeConst` (no copy) as the parent of the call scope:

- reading a `notConst` var raises "is not immutable" from `resolve`
- assigning a captured var raises "cannot assign" since the map is
  readonly; the func may still define its own locals
- a skipped local that shadows a top-level func raises an error
  rather than silently calling the global

A dict literal that fails because a value is a closure, directly or
nested in a list, reports a hint to use `toConst`.

## Hosting Axon

A language that embeds Axon, such as sketch markup with `{expr}`
holes, shares Axon's tokenizer and parser rather than finding where
the Axon ends itself:

- the host subclasses `Tokenizer` and overrides `next`: in its own
  modes it reads chars with `cur`, `peek`, and `consume`, counts
  newlines in `line`, and returns `Token.foreign` with its token as
  `val`; inside Axon it calls super
- the host owns the switch between modes, such as counting braces to
  find the `}` that ends a hole, since the tokenizer must know which
  mode it is in before the parser's lookahead reads past the end
- the host subclasses `Parser` with `makeTokenizer`, passes its own
  tokens thru, and calls the protected productions such as `expr` and
  `caseArm` for the Axon in between
- one char stream and one line count serve both, so locations need no
  translation

## Fantom FFI

`AxonFFI` binds Axon to Fantom: a static call, a dot call and a field
set, installed on the context as `AxonContext.ffi`.  `FantomAxonFFI`
is the one implementation.

- **a private slot is for Fantom only**: a call, get, set or trap of
  one is an error.  Axon has no caller class, so `internal` and
  `protected` are not checked.  A set of a field with a private setter
  is an error too, but only on the JVM: JS has no setter reflection,
  and there the set does nothing
- **`toAxon` and `toFantom` are the only coercion rules**, and every
  value which crosses goes thru them: the result of a call or field,
  an argument, a field set, and a host such as sketch handing a
  Fantom value to Axon.  So all Axon which scripts Fantom behaves the
  same
- **a number is a `Number`**: `Int`, `Float` and `Duration` out, and
  back to the type of the param or field
- **an enum is its `Str` key**: the `KeyedEnum.key` or else the name
  out, and the key back to the enum when the param or field is typed
  as one.  So `Weekday.tue == "tue"`, and a `switch` case
  `CurStatus.fault` matches it as it does any key.  A case that names
  no spec, such as `Weekday.tue`, is a Fantom enum: the FFI gives the
  key by `enumKey`
- **a func becomes a Fantom `Func`** going in
- coercion is by the declared type and not deep: an `Obj` param takes
  the value as is, and the items of a list are not converted

## Errors

Scope methods never throw.  `define` and `assign` return null on
success or an error message, and `lookup` returns a marker.
`AxonContext.resolve`, `define`, and `assign` turn these into
`EvalErr` with the Axon location of the expression.

An unknown symbol error appends a hint from `AxonHints` for names
that come from other languages, such as `typeof` or `keys`.  It is a
curated table rather than near names by edit distance, which were
wrong far more often than right.  `testXeto::AxonTest` checks each
func a hint names still resolves.

Bad args to a native func are diagnosed only after the call fails, so
a call that succeeds costs nothing.  `FantomFn.call` checks the args
against the Fantom method params: a missing required arg, a null for a
non-null param, or a value that does not fit the param type becomes
`"trim arg 'val' must be Str, not null"`.  A fold func called without
an acc says to use `fold`.  The Fantom signature is the contract, so
never make a param nullable just to throw a nicer error.

What the params cannot say is checked in the func: an `Obj` param
dispatched by type ends in `AxonFuncs.argTypeErr`, and a callback
result is checked with `as` (`toBool`, `toFold`) instead of a cast.
Lazy args use `AxonFuncsUtil.evalArg`.  All use the one wording from
`FantomFn.argMsg` and `FantomFn.fnReturnMsg`, with kind names from
`Etc.kindName`.  An `ArgErr` that starts with the func name passes
through `FantomFn` as is, with no "Func failed" header; any other err
gets the header with the sig and args.

`->` on a dict without the tag says "Missing tag"; for `dis` it hints
`x.dis()`.
