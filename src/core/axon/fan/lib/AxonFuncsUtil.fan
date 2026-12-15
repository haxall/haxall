//
// Copyright (c) 2016, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//    3 Sep 2013  Brian Frank  Creation
//   22 Apr 2016  Brian Frank  Initial 3.0 port from GridUtil
//

using xeto
using haystack

**
** Utilities for AxonFuncs
**
@NoDoc @Js
const class AxonFuncsUtil
{
  ** Eval checked arg
  static Bool evalArgChecked(AxonContext cx, Expr x) 
  { 
    val := x.eval(cx)
    return val as Bool ?: throw evalArgErr(cx, x, "checked", Bool#, val)
  }

  ** Eval opts arg; null expr or value is empty dict
  static Dict evalArgOpts(AxonContext cx, Expr? x)
  {
    val := x?.eval(cx)
    if (val == null) return Etc.dict0
    return val as Dict ?: throw evalArgErr(cx, x, "opts", Dict#, val)
  }

  ** Eval arg and check it fits type; param is used in the error
  static Obj? evalArg(AxonContext cx, Expr x, Type type, Str param)
  {
    val := x.eval(cx)
    if (val == null ? type.isNullable : val.typeof.fits(type)) return val
    throw evalArgErr(cx, x, param, type, val)
  }
  
  private static Err evalArgErr(AxonContext cx, Expr x, Str param, Type type, Obj? val)
  {
    x.err(FantomFn.argMsg(cx.curFunc?.name ?: "?", param, type.toNonNullable.name, val), cx)
  }

  static Obj? sort(Obj val, Obj? sorter, Bool ascending)
  {
    Func? func := null
    fn := sorter as Callable
    if (fn != null)
    {
      cx := AxonContext.cur
      args := [null, null]
      func = |Obj? a,Obj? b->Int|
      {
        r := fn.call(cx, args.set(0, a).set(1, b))
        return (r as Number ?: throw AxonFuncs.fnReturnErr("sort", "Number", r)).toInt
      }
    }

    if (val is List)
    {
      list := ((List)val).dup
      if (sorter == null) return ascending ? list.sort : list.sortr
      if (func != null)   return ascending ? list.sort(func) : list.sortr(func)
    }

    if (val is Grid)
    {
      grid := (Grid)val
      if (sorter is Str) return ascending ? grid.sortCol(sorter) : grid.sortColr(sorter)
      if (func != null)  return ascending ? grid.sort(func) : grid.sortr(func)
    }

    throw AxonFuncs.argTypeErr("sort", "val", "List or Grid", val)
  }

  static Grid gridColKinds(Grid g)
  {
    gb := GridBuilder().addCol("name").addCol("kind").addCol("count")
    g.cols.each |col|
    {
      usage := TagNameUsage()
      g.each |row| { usage.add(row.val(col)) }
      gb.addRow([col.name, usage.toKind, Number(usage.count)])
    }
    return gb.toGrid
  }

//////////////////////////////////////////////////////////////////////////
// Func Reflection
//////////////////////////////////////////////////////////////////////////

  ** Find all the top-levels functions in the current project
  static Grid funcs(AxonContext cx, Expr filterExpr := Literal.nullVal)
  {
    Filter? filter := null
    if (filterExpr !== Literal.nullVal)
      filter = filterExpr.evalToFilter(cx)

    // iterate the namespace: skip nodoc and filter mismatches
    acc := Dict[,]
    eachFunc(cx, filter) |meta| { acc.add(meta) }

    // strip src for security
    names := Etc.dictsNames(acc)
    names.remove("axon")
    names.moveTo("qname", 0)
    names.moveTo("name", 0)
    return GridBuilder().addColNames(names).addDictRows(acc).toGrid
  }

  ** Iterate all the top-levels functions in the current project
  static Void eachFunc(AxonContext cx, Filter? filter, |Dict,Spec| f)
  {
    cx.ns.funcs.each |spec|
    {
      meta := AxonThunkFactory.specToFnMeta(spec)
      if (meta.has("nodoc")) return
      if (filter != null && !filter.matches(meta, cx)) return
      f(meta, spec)
    }
  }

  ** Find a top-level function by name and return its tags.
  static Dict? func(AxonContext cx, Obj name, Bool checked)
  {
    fn := coerceToFn(cx, name, checked)
    if (fn == null) return null
    return fnToDict(cx, fn)
  }

  ** Get the current top-level function's tags.
  static Dict curFunc(AxonContext cx)
  {
    def := coerceToFn(cx, cx.curFunc, false)
    if (def == null) throw Err("No top-level func active")
    return fnToDict(cx, def)
  }

  ** Reflect parameters for given function
  static Grid params(AxonContext cx, FnParam[] params)
  {
    rows := Obj[,]
    params.each |p|
    {
      def :=  p.def?.eval(cx)
      rows.add([p.name, def])
    }
    return Etc.makeListsGrid(null, ["name", "def"], null, rows)
  }

  ** Coerce object to Fn instance
  private static TopFn? coerceToFn(AxonContext cx, Obj x, Bool checked)
  {
    if (x is Str) return cx.resolveTopFn(x, checked)
    name := x is Callable ? ((Callable)x).name : (x as Fn)?.name
    if (name != null)
    {
      // if closure then its named {top}.{closure}
      dot := name.index(".")
      if (dot != null) name = name[0..<dot]
      return cx.resolveTopFn(name, checked)
    }
    if (x is Dict && ((Dict)x).has("id")) x = x->id
    /* old 3.1 behavior
    if (x is Ref)
    {
      rec := cx.deref(x)
      if (rec == null)
      {
        if (checked) throw UnknownFuncErr(x.toStr)
        return null
      }
      name := rec["name"] as Str ?: ((Symbol)rec->def).name
      return cx.findTop(name)
    }
    */
    throw AxonFuncs.argTypeErr("func", "name", "Str or Func", x)
  }

  ** We create appropiate meta for TopFn when we parse as thunk
  private static Dict fnToDict(AxonContext cx, TopFn fn)
  {
    fn.meta
  }

//////////////////////////////////////////////////////////////////////////
// Axon Fn -> Fantom Func
//////////////////////////////////////////////////////////////////////////

  ** Coerce axon to
  static Func toFantomFunc(Callable fn, AxonContext cx)
  {
    switch (fn.arity)
    {
      case 0: return |->Obj?| { fn.call(cx, Obj#.emptyList) }
      case 1: return |a->Obj?| { fn.call(cx, [a]) }
      case 2: return |a, b->Obj?| { fn.call(cx, [a, b]) }
      case 3: return |a, b, c->Obj?| { fn.call(cx, [a, b, c]) }
      case 4: return |a, b, c, d->Obj?| { fn.call(cx, [a, b, c, d]) }
      case 5: return |a, b, c, d, e->Obj?| { fn.call(cx, [a, b, c, d, e]) }
      case 6: return |a, b, c, d, e, f->Obj?| { fn.call(cx, [a, b, c, d, e, f]) }
      default: throw UnsupportedErr("toFantomFunc arity: $fn.arity")
    }
  }
}

**************************************************************************
** TagNameUsage
**************************************************************************

** Helper class used by count occurances and kinds of tags
@NoDoc @Js class TagNameUsage
{
  Str toKind()
  {
    s := StrBuf()
    if (marker)   s.join("Marker",   "|")
    if (str)      s.join("Str",      "|")
    if (ref)      s.join("Ref",      "|")
    if (number)   s.join("Number",   "|")
    if (bool)     s.join("Bool",     "|")
    if (bin)      s.join("Bin",      "|")
    if (uri)      s.join("Uri",      "|")
    if (dateTime) s.join("DateTime", "|")
    if (date)     s.join("Date",     "|")
    if (time)     s.join("Time",     "|")
    if (coord)    s.join("Coord",    "|")
    if (list)     s.join("List",     "|")
    if (dict)     s.join("Dict",     "|")
    if (grid)     s.join("Grid",     "|")
    if (symbol)   s.join("Symbol",   "|")
    return s.toStr
  }

  Void add(Obj? val)
  {
    if (val == null) return
    count++
    kind := Kind.fromVal(val, false)
    if (kind === Kind.marker)   { marker   = true; return }
    if (kind === Kind.str)      { str      = true; return }
    if (kind === Kind.ref)      { ref      = true; return }
    if (kind === Kind.number)   { number   = true; return }
    if (kind === Kind.bool)     { bool     = true; return }
    if (kind === Kind.bin)      { bin      = true; return }
    if (kind === Kind.uri)      { uri      = true; return }
    if (kind === Kind.dateTime) { dateTime = true; return }
    if (kind === Kind.date)     { date     = true; return }
    if (kind === Kind.time)     { time     = true; return }
    if (kind === Kind.coord)    { coord    = true; return }
    if (kind === Kind.dict)     { dict     = true; return }
    if (kind === Kind.grid)     { grid     = true; return }
    if (kind === Kind.symbol)   { symbol   = true; return }
    if (kind.isList)            { list     = true; return }
  }

  Int count
  Bool marker
  Bool str
  Bool ref
  Bool number
  Bool bool
  Bool bin
  Bool uri
  Bool dateTime
  Bool date
  Bool time
  Bool coord
  Bool list
  Bool dict
  Bool grid
  Bool symbol
}

