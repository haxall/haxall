//
// Copyright (c) 2009, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   3 Oct 2009  Brian Frank  Creation
//   3 Nov 2026  Brian Frank  Split out from CallFrame
//

using util
using xeto
using haystack

**
** AxonFrame manages call stack and pushing new scopes
**
@NoDoc @Js
abstract class AxonFrame
{
  ** Create new frame with given variable scope
  internal new make(AxonScope scope) { this.scope = scope }

  ** Variable scope
  AxonScope scope { private set }

  ** Run the frame
  internal abstract Obj? run(AxonContext cx)

  ** Function is call frame
  internal abstract Fn? func()

  ** Debug string
  override Str toStr() { "$typeof.name $func" }

}

**************************************************************************
** EvalFrame
**************************************************************************

**
** EvalFrame is used to evaluate an expression when run
**
@Js
internal final class EvalFrame : AxonFrame
{
  new make(AxonScope scope, Expr expr) : super(scope)
  {
    this.expr = expr
  }

  override Obj? run(AxonContext cx) { expr.eval(cx) }

  override Fn? func() { null }

  const Expr expr
}

**************************************************************************
** AsyncFrame
**************************************************************************

**
** AsyncFrame is used to run the rest of an async block after an await
**
@Js
internal final class AsyncFrame : AxonFrame
{
  new make(AxonScope scope, |AxonContext->Obj?| f) : super(scope)
  {
    this.f = f
  }

  override Obj? run(AxonContext cx) { f(cx) }

  override Fn? func() { null }

  private |AxonContext->Obj?| f
}

**************************************************************************
** CallFrame
**************************************************************************

**
** CallFrame is used to call a function when run
**
@Js
internal final class CallFrame : AxonFrame
{
  new make(AxonScope scope, Fn func, Obj?[] args, FileLoc callLoc) : super(scope)
  {
    this.func    = func
    this.callLoc = callLoc
    this.args    = args

    // bind params as variables in the call scope; natives have
    // no variables of their own
    if (!func.isNative)
    {
      ps := func.params
      for (i := 0; i<ps.size; ++i) scope.set(ps[i].name, args[i])
    }
  }

  override Obj? run(AxonContext cx) { func.doCall(cx, args)  }

  override const Fn? func

  const FileLoc callLoc
  private Obj?[] args
}

