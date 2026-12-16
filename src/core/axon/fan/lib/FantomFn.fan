//
// Copyright (c) 2016, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   1 Jan 2016  Brian Frank  Creation
//

using util
using xeto
using haystack
using concurrent

**
** FantomFn is an Axon function backed by a Fantom method
**
@Js @NoDoc
const class FantomFn : TopFn
{

//////////////////////////////////////////////////////////////////////////
// Reflect
//////////////////////////////////////////////////////////////////////////

  ** Reflect all the methods from a given type annotated with Axon facet
  static Str:FantomFn reflectType(Type type)
  {
    acc := Str:FantomFn[:]
    type.methods.each |m|
    {
      if (!m.isPublic) return
      if (m.parent !== type) return
      facet := m.facet(Axon#, false)
      if (facet == null) return
      name := FantomFn.toName(m)
      meta := Etc.dict0
      fn := reflectMethod(m, name, meta)
      acc[fn.name] = fn
    }
    return acc
  }

  ** Reflect the given method
  static FantomFn? reflectFuncFromType(Type type, Str name, Dict meta)
  {
    // lookup method by name or _name
    m := type.method("_" + name, false)
    if (m == null) m = type.method(name, false)
    if (m == null) return null

    // route to method
    return reflectMethod(m, name, meta)
  }

  ** Reflect the given method
  static FantomFn reflectMethod(Method m, Str name, Dict meta)
  {
    // map Param[] to FnParam[] name, and check if arg
    // requires an un-evaluated Expr (lazy func)
    lazy := false
    params := m.params.map |Param p->FnParam|
    {
      if (!Etc.isTagName(p.name)) throw Err("Invalid func param name: $p")
      if (p.type === Expr#) lazy = true
      if (p.type.fits(Func#)) echo("WARNING AXON FUNC ARG: $m")
      return FnParam.makeFantom(p)
    }

    if (lazy)
      return LazyFantomFn(name, meta, params, m)
    else
      return FantomFn(name, meta, params, m)
  }

  ** Method to name
  static Str toName(Method m)
  {
    name := m.name
    if (name[0] == '_') name = name[1..-1]
    return name
  }

  protected new make(Str name, Dict meta, FnParam[] params, Method method)
    : super(FileLoc(name), name, meta, params, Literal.nullVal)
  {
    if (!method.isStatic) throw Err("Method not static: $method")
    this.method = method
  }

  internal new makeComp(Spec spec, Dict meta, FnParam[] params, Method method)
    : super.make(FileLoc(spec.name), spec.name, meta, params, Literal.nullVal)
  {
    this.method = method
  }

//////////////////////////////////////////////////////////////////////////
// Identity
//////////////////////////////////////////////////////////////////////////

  ** Verify the calling context is the actor local context before each
  ** native call.  On while AxonContext.run installing the context is
  ** new (Nov 2026); turn off once it has never failed in the field.
  @NoDoc static const Bool checkCx := true

  ** Fantom method which backs the function
  const Method method

//////////////////////////////////////////////////////////////////////////
// Fn
//////////////////////////////////////////////////////////////////////////

  override Bool isNative() { true }

  override Obj? callComp(Comp self, Obj? arg)
  {
    method.call(self, arg)
  }

  override Obj? call(AxonContext cx, Obj?[] args, FileLoc callLoc := FileLoc.unknown)
  {
    // security check
    cx.checkCall(this)

    // AxonContext.run installs the context as the actor local on its
    // outermost frame, so if the context is already running a mismatch
    // means a native would see the wrong context (and user); fail loudly
    // rather than silently fix it.  An outermost native call such as
    // from Fantom code is installed by run itself
    if (checkCx && cx.curFrame(false) != null)
    {
      actorCx := ActorContext.cur(false)
      if (actorCx !== cx) throw ContextMismatchErr("Calling '$name' with $cx.typeof but actor local is ${actorCx?.typeof}", cx, callLoc)
    }

    try
      return cx.run(CallFrame(cx.curScope(false) ?: AxonScope(), this, args, callLoc))
    catch (EvalErr e)
      throw e
    catch (Err e)
      throw argErr(cx, args, callLoc, e) ?: EvalErr("Func failed: $sig; args: ${argsToStr(args)}\n  $e", cx, callLoc, e)
  }

  ** On failure only: err for first arg that does not fit its param or null;
  ** an ArgErr that starts with the func name is used as is
  private EvalErr? argErr(AxonContext cx, Obj?[] args, FileLoc callLoc, Err e)
  {
    if (e is ArgErr && e.msg.startsWith("$name ")) return EvalErr(e.msg, cx, callLoc, e)
    if (!method.isStatic) return null
    ps := method.params
    for (i := 0; i<ps.size; ++i)
    {
      p := ps[i]
      if (i >= args.size)
      {
        if (p.hasDefault) break
        if (meta.has("foldOn")) return argErrMake(cx, callLoc, "$name is a fold func; use list.fold($name)")
        return argErrMake(cx, callLoc, "$name missing arg '$p.name'")
      }
      arg := args[i]
      if (arg == null ? p.type.isNullable : argFits(arg, p.type)) continue
      if (arg == null && p.type.toNonNullable == Obj#) return argErrMake(cx, callLoc, "$name arg '$p.name' must not be null")
      of := listOf(p.type)
      if (of != null && arg is List) return argErrMake(cx, callLoc, "$name arg '$p.name' must be ${of.name}[], not Obj[]")
      return argErrMake(cx, callLoc, argMsg(name, p.name, of == null ? p.type.toNonNullable.name : "${of.name}[]", arg))
    }
    return null
  }

  ** An Axon list is Obj?[], so check its items against a typed list param
  private static Bool argFits(Obj arg, Type type)
  {
    if (arg.typeof.fits(type)) return true
    of := listOf(type)
    return of != null && arg is List && ((List)arg).all |x| { x == null ? of.isNullable : x.typeof.fits(of) }
  }

  ** Item type of a typed list or null
  private static Type? listOf(Type type)
  {
    of := type.fits(List#) ? type.params["V"] : null
    return of == null || of.toNonNullable == Obj# ? null : of
  }

  private static EvalErr argErrMake(AxonContext cx, FileLoc callLoc, Str msg)
  {
    EvalErr(msg, cx, callLoc, ArgErr(msg))
  }

  ** Standard message for an arg that does not fit what a func expects
  @NoDoc static Str argMsg(Str func, Str param, Str expect, Obj? arg)
  {
    "$func arg '$param' must be $expect, not " + Etc.kindName(arg)
  }

  ** Standard message for a callback that returns the wrong type
  @NoDoc static Str fnReturnMsg(Str func, Str expect, Obj? val)
  {
    "$func fn must return $expect, not " + Etc.kindName(val)
  }

  override Obj? doCall(AxonContext cx, Obj?[] args)
  {
    return method.callList(args)
  }

  override Obj? evalParamDef(AxonContext cx, FnParam param)
  {
    p := method.params.find |x| { x.name == param.name } ?: throw Err("Invalid param: $param.name")
    return method.paramDef(p, null)
  }

  override Str sig()
  {
    name + "(" + method.params.join(",") |p| { "$p.type.name $p.name" } + ")"
  }

  Str argsToStr(Obj?[] args)
  {
    "(" + args.join(",") |arg| { arg == null ? "null" : arg.typeof.name } + ")"
  }

}

**************************************************************************
** LazyFantomFn
**************************************************************************

**
** LazyFantomFn calls the method with the expr before it is evaluated.
**
@Js @NoDoc
internal const class LazyFantomFn : FantomFn
{
  new make(Str n, Dict d, FnParam[] p, Method m) : super(n, d, p, m) {}

  override Bool isLazy() { true }
}

