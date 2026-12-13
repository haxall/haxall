//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//    27 Feb 2026  Brian Frank  Creation
//

using util
using xeto
using xetom::XetoUtil
using haystack

**
** Support to marshall an Axon expression to serialize over a network
** for remote execution.
**
@NoDoc @Js
class AxonRpc
{

//////////////////////////////////////////////////////////////////////////
// Client Side
//////////////////////////////////////////////////////////////////////////

  ** Marshall an expression into a dict that can be serialized.  Free
  ** vars are read from given scope or the current scope if null.
  static Dict marshal(AxonContext cx, Expr expr, AxonScope? scope := null)
  {
    vars := scope?.effective ?: cx.varsInScope
    acc := Str:Obj[:]
    acc.ordered = true
    out := Printer()
    out.rpcGets = Str:Expr[:]
    acc["_expr"] = expr.print(out).toStr
    out.rpcGets.each |x, name| { marshalVar(acc, name, evalThisGet(cx, scope, vars, x)) }
    expr.visit |x| { marshalVisit(vars, acc, x) }
    return Etc.dictFromMap(acc)
  }

  ** Evaluate a getter path of `this` on the client side.  With an
  ** FFI it is an ordinary dot call; without one a dot would call a
  ** top-level func, so each getter is read as a comp slot
  private static Obj? evalThisGet(AxonContext cx, AxonScope? scope, Str:Obj? vars, Expr expr)
  {
    if (cx.ffi != null) return scope == null ? expr.eval(cx) : cx.evalExpr(expr, scope)
    if (expr.type === ExprType.var) return vars["this"] ?: throw Err("'this' not bound")
    dot := (DotCall)expr
    target := evalThisGet(cx, scope, vars, dot.args[0])
    if (target == null && dot.nullSafe) return null
    comp := target as Comp ?: throw Err("Not a Comp: this.$dot.funcName")
    return comp.get(dot.funcName)
  }

  ** Walk tree looking for Var nodes that are varaiables context (vs top funcs)
  private static Void marshalVisit(Str:Obj? scope, Str:Obj acc, Expr expr)
  {
    // check for free variable, skip "this"
    if (expr.type === ExprType.var)
    {
      // get variable
      var  := (Var)expr
      name := var.name

      // this is handled specially
      if (name == "this") return

      // check if variable in scope (and special handling for null)
      val := scope[name]
      if (val == null && !scope.containsKey(name)) return

      // marshal the value
      marshalVar(acc, name, val)
    }
  }

  ** Marshal variable to our rpc dict, use None as sentinel for null
  private static Void marshalVar(Str:Obj acc, Str name, Obj? val)
  {
    if (val == null) val = None.val
    acc[name] = XetoUtil.toHaystack(val)
  }

  ** If the expr is a path of bare getters on `this` such as
  ** "this.foo.bar" then flatten to "this_foo_bar", else null
  internal static Str? toThisGetVar(Expr expr)
  {
    if (expr.type === ExprType.var) return ((Var)expr).name == "this" ? "this" : null
    if (expr.type !== ExprType.dotCall) return null
    dot := (DotCall)expr
    if (!dot.bareName) return null
    base := toThisGetVar(dot.args[0])
    return base == null ? null : base + "_" + dot.funcName
  }

//////////////////////////////////////////////////////////////////////////
// Server Side
//////////////////////////////////////////////////////////////////////////

  ** Evaluate the given `rpc` dict that was constructed from [marshal] method.
  static Obj? eval(AxonContext cx, Dict rpc)
  {
    Str? expr := null
    scope := AxonScope()
    rpc.each |Obj? v, Str n|
    {
      if (n == "_expr") { expr = v; return }
      scope.set(n, v === None.val ? null : v)
    }
    if (expr == null) throw Err("Missing _expr in rpc dict")
    return cx.evalExpr(cx.parse(expr), scope)
  }

}

