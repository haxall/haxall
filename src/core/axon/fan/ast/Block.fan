//
// Copyright (c) 2009, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   04 Sep 2009  Brian Frank  Creation
//

using concurrent
using util

**
** Block is a sequence of expressions.  The entire block
** evaluates to the last expression unless there is a return.
**
@Js
internal const class Block : Expr
{
  new make(Expr[] exprs)
  {
    if (exprs.isEmpty) throw ArgErr("exprs cannot be empty")
    this.exprs = exprs
  }

  override ExprType type() { ExprType.block }

  override FileLoc loc() { exprs.first.loc }

  const Expr[] exprs

  override Obj? eval(AxonContext cx)
  {
    Obj? result := null
    for (i:=0; i<exprs.size; ++i) result = exprs[i].eval(cx)
    return result
  }

  override Void walk(|Str key, Obj? val| f)
  {
    f("exprs", exprs)
  }

  override Printer print(Printer out)
  {
    out.w("do").nl
    out.indent
    exprs.each |expr| { expr.print(out).eos.nl }
    out.unindent
    out.w("end").nl
    return out
  }
}

**************************************************************************
** AsyncBlock
**************************************************************************

**
** AsyncBlock is the root block of an expression that has an await.
** It evaluates its statements up to an await, then passes the rest
** to `AxonContext.onAwait` as the callbacks.
**
@Js
internal const class AsyncBlock : Block
{
  new make(Expr[] exprs) : super(exprs) {}

  ** Await of a statement or null: the statement, the value of
  ** its def or assign, or the body of the try of either
  static Await? awaitOf(Expr stmt)
  {
    x := valOf(stmt)
    if (x.type === ExprType.tryExpr) x = ((TryCatch)x).tryExpr
    return x as Await
  }

  ** Value of a def or assign, else the statement
  private static Expr valOf(Expr stmt)
  {
    if (stmt.type === ExprType.def) return ((DefineVar)stmt).val
    if (stmt.type === ExprType.assign) return ((Assign)stmt).rhs
    return stmt
  }

  override Obj? eval(AxonContext cx) { step(cx, 0, null) }

  ** Evaluate the statements from the index up to the next await
  private Obj? step(AxonContext cx, Int start, Obj? res)
  {
    for (i := start; i<exprs.size; ++i)
    {
      await := awaitOf(exprs[i])
      if (await != null) return suspend(cx, i, await)
      res = exprs[i].eval(cx)
    }
    return res
  }

  ** Evaluate the operand of an await and pass the rest to onAwait
  private Obj? suspend(AxonContext cx, Int index, Await await)
  {
    // an error before there is a future goes to the catch
    Obj? val
    try
      val = await.operand.eval(cx)
    catch (ReturnErr e)
      throw e
    catch (Err e)
      return next(cx, index, null, e)

    scope := cx.curScope
    return cx.onAwait(val,
      |Obj? v->Obj?| { resume(scope, index, v, null) },
      |Err e->Obj?| { resume(scope, index, null, e) })
  }

  ** Callback of an await
  private Obj? resume(AxonScope scope, Int index, Obj? val, Err? err)
  {
    AxonContext.cur.runAsync(scope) |cx| { next(cx, index, val, err) }
  }

  ** Bind the result of the await at the index and run the rest
  private Obj? next(AxonContext cx, Int index, Obj? val, Err? err)
  {
    stmt := exprs[index]
    return step(cx, index+1, bind(cx, stmt, err == null ? val : onErr(cx, stmt, err)))
  }

  ** Value of the catch if the await is in a try, else raise the error
  private Obj? onErr(AxonContext cx, Expr stmt, Err err)
  {
    tryCatch := valOf(stmt) as TryCatch ?: throw err
    return tryCatch.onCatch(cx, err)
  }

  ** Define or assign the result of an await
  private Obj? bind(AxonContext cx, Expr stmt, Obj? val)
  {
    if (stmt.type === ExprType.def) return cx.define(((DefineVar)stmt).name, val, stmt.loc)
    if (stmt.type === ExprType.assign) return Assign(((Assign)stmt).lhs, Literal.wrap(val)).eval(cx)
    return val
  }

  override Printer print(Printer out)
  {
    exprs.size == 1 ? exprs.first.print(out) : super.print(out)
  }
}

