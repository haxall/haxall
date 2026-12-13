//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   13 Dec 2026  Brian Frank  Creation
//

using concurrent
using xeto
using haystack
using axon

**
** AwaitTest
**
class AwaitTest : AxonTest
{
  Void testPassThru()
  {
    verifyAwait("await 3", n(3))
    verifyAwait("await if (true) 4 else 5", n(4))
    verifyAwait("do x: await 3; x + 1 end", n(4))
    verifyAwait("do x: 1; x = await 3; y: await x; y + 4 end", n(7))
    verifyAwait("do x: await 3; return x + 1; 99 end", n(4))
  }

  Void testFutures()
  {
    verifyAwait("await a", n(10))
    verifyAwait("await f(a)", n(10))
    verifyAwait("do 1; await b end", n(20))
    verifyAwait("do x: await a; x end", n(10))
    verifyAwait("do x: await a; y: await b; z: await 3; x + y + z end", n(33))
    verifyAwait("do x: 1; x = await a; x + 1 end", n(11))
    verifyAwait("do x: await a; return x + 1; 99 end", n(11))

    // future is a value until awaited
    verifyAwait("do x: a; y: await x; y end", n(10))
  }

  Void testErrs()
  {
    // caught
    verifyAwait("try await bad catch 7", n(7))
    verifyAwait("try await bad catch (e) e->dis", "sys::Err: bad one")
    verifyAwait("do x: try await bad catch 7; x + 1 end", n(8))
    verifyAwait("do x: 1; x = try await bad catch (e) 9; x end", n(9))
    verifyAwait("do x: try await a catch 7; x end", n(10))

    // error before there is a future
    verifyAwait("try await f(throw \"sync\") catch (e) e->dis", "sync")
    verifyAwait("do x: try await f(throw \"sync\") catch 5; y: await a; x + y end", n(15))

    // not caught
    verifyErrMsg(Err#, "bad one") { evalAwait("await bad") }
    verifyErrMsg(Err#, "bad one") { evalAwait("do x: await a; await bad; x end") }
    verifyErr(ThrowErr#) { evalAwait("do x: await f(throw \"sync\"); x end") }
  }

  Void testScope()
  {
    // one scope before and after an await
    cx := makeContext
    scope := vars
    cx.evalExpr(cx.parse("do x: 1; y: await a; z: x + y end"), scope)
    verifyEq(scope.get("x"), n(1))
    verifyEq(scope.get("y"), n(10))
    verifyEq(scope.get("z"), n(11))
  }

  Void verifyAwait(Str src, Obj? expected)
  {
    verifyEq(evalAwait(src), expected)

    // toStr parses to the same thing
    verifyEq(evalAwait(makeContext.parse(src).toStr), expected)
  }

  Obj? evalAwait(Str src)
  {
    cx := makeContext
    res := cx.evalExpr(cx.parse(src), vars)
    while (res is Future) res = ((Future)res).get
    return res
  }

  AxonScope vars()
  {
    AxonScope()
      .set("a", Future.makeCompletable.complete(n(10)))
      .set("b", Future.makeCompletable.complete(n(20)))
      .set("bad", Future.makeCompletable.completeErr(Err("bad one")))
      .set("f", makeContext.evalToFunc("x => x"))
  }
}
