//
// Copyright (c) 2025, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   18 Feb 2025  Brian Frank  Creation
//

using concurrent
using util
using xeto
using xetom
using haystack
using axon

**
** FantomTest
**
@Js
class FantomTest : HaystackTest
{
  CompSpace? cs
  Comp? comp

  override Void setup()
  {
    super.setup
    ns := XetoEnv.cur.resolveNamespace(["sys.comp"])
    cs = CompSpace(ns).install
    comp = TestComp()
  }

  override Void teardown()
  {
    CompSpace.uninstall
    super.teardown
  }

  Void test()
  {
    // global axon functions
    verifyEval(Str<|today()|>, Date.today)
    verifyEval(Str<|format(Date.today, "D-MMM-YY")|>, Date.today.toLocale("D-MMM-YY"))

    // static Fantom methods
    verifyEval(Str<|Date.today|>, Date.today)
    verifyEval(Str<|sys::Date.today|>, Date.today)
    verifyEval(Str<|Date.fromStr("2024-04-21")|>, Date("2024-04-21"))
    verifyEval(Str<|sys::Date.fromStr("2024-04-21")|>, Date("2024-04-21"))

    // static Fantom fields
    verifyEval(Str<|FantomEx.sx|>, "static field")
    verifyEval(Str<|testAxon::FantomEx.sx|>, "static field")

    // trap operator calls trap on a Fantom object
    verifyEval(Str<|FantomEx("hi")->ctor|>, "make2 hi")
    verifyEval(Str<|Date.fromStr("2024-04-21")->year|>, n(2024))

    // constructor overloading
    verifyEval(Str<|FantomEx().ctor|>, "make" )
    verifyEval(Str<|FantomEx("hi").ctor|>, "make2 hi")
    verifyEval(Str<|FantomEx("hi2").ctor|>, "make2 hi2") // cached
    verifyEval(Str<|FantomEx(123).ctor|>, "make3 123")
    verifyEval(Str<|FantomEx(123)?.ctor|>, "make3 123")
    verifyEval(Str<|null?.ctor|>, null)
    verifyEval(Str<|FantomEx(2026-04-01, 2026-04-02).ctor|>, "make5 2026-04-01 2026-04-02 null")
    verifyEval(Str<|FantomEx(2026-04-01, 2026-04-02, "x").ctor|>, "make5 2026-04-01 2026-04-02 x")
    verifyEval(Str<|FantomEx(6, 7min).ctor|>, "make4 6 7min 99")
    verifyEval(Str<|FantomEx(6, 7min, 88).ctor|>, "make4 6 7min 88")

    // instance Fantom method
    verifyEval(Str<|FantomEx.make.bar|>, "bar!")
    verifyEval(Str<|FantomEx.make.add1(4, 5)|>, n(9))
    verifyEval(Str<|FantomEx().bar|>, "bar!")

    // instance fields
    verifyEval(Str<|FantomEx.make.foo|>, "foo!")
    verifyEval(Str<|do x: FantomEx(); x.foo = "set!"; x.foo; end|>, "set!")

    // coercion out of Fantom
    verifyEval(Str<|Float.posInf|>, Number.posInf)
    verifyEval(Str<|Int.fromStr("3")|>, n(3))
    verifyEval(Str<|Float.fromStr("3")|>, n(3))
    verifyEval(Str<|Duration.fromStr("3min")|>, n(3, "min"))

    // coercion into Fantom
    verifyEval(Str<|Int.fromStr("abc", 16)|>, n(0xabc))
    verifyEval(Str<|FantomEx.add2(3, 5)|>, n(8))
    verifyEval(Str<|FantomEx.add3(3sec, 5sec)|>, n(8, "sec"))
    verifyEval(Str<|FantomEx.filter1(Point)|>, Filter("Point"))
    verifyEval(Str<|FantomEx.filter1(foo==3)|>, Filter("foo==3"))
    verifyEval(Str<|FantomEx.filter1(FooBar and mark and foo==3)|>, Filter("FooBar and mark and foo==3"))

    // enums are their key: out of a field or call, into a param or field
    verifyEval(Str<|Weekday.tue|>, "tue")
    verifyEval(Str<|Weekday.tue == "tue"|>, true)
    verifyEval(Str<|FantomEx.day("wed")|>, "wed")
    verifyEval(Str<|FantomEx.day(Weekday.thu)|>, "thu")
    verifyEval(Str<|FantomExEnum.iconXs|>, "icon-xs")
    verifyEval(Str<|FantomEx.keyed("icon-xs")|>, "icon-xs")
    verifyEval(Str<|FantomEx.keyed(FantomExEnum.def)|>, "default")
    verifyEval(Str<|do x: FantomEx(); x.weekday = "fri"; x.weekday; end|>, "fri")

    // switch pattern on a Fantom enum with no spec
    verifyEval(Str<|switch (Weekday.tue) case Weekday.mon => 1 case Weekday.tue => 2 end|>, n(2))
    verifyEval(Str<|switch ("wed") case Weekday.mon or Weekday.wed => 1 default => 0 end|>, n(1))
    verifyEval(Str<|switch ("bogus") case Weekday.mon => 1 default => 0 end|>, n(0))
    verifyEval(Str<|switch (3) case Weekday.mon => 1 default => 0 end|>, n(0))
    verifyEval(Str<|switch (FantomExEnum.def) case FantomExEnum.sm => 1 case FantomExEnum.def => 2 end|>, n(2))
    verifyEval(Str<|switch ("def") case FantomExEnum.def => 1 default => 0 end|>, n(0))
    verifyEval(Str<|switch (FantomEx().weekday) case testAxon::FantomExEnum.sm => 1 case sys::Weekday.mon => 2 end|>, n(2))
    verifyErr(UnknownSlotErr#) { eval(Str<|switch ("mon") case Weekday.bogus => 1 end|>) }
    verifyErrMsg(Err#, "Not enum type: testAxon::FantomEx") { eval(Str<|switch ("mon") case FantomEx.sx => 1 end|>) }
    verifyErr(UnknownTypeErr#) { eval(Str<|switch ("mon") case Bogus.mon => 1 end|>) }
    verifyEval(Str<|do x: FantomEx(); x.key = "icon-xs"; x.key; end|>, "icon-xs")
    verifyErr(ParseErr#) { eval(Str<|FantomEx.day("bad")|>) }
    verifyErr(ParseErr#) { eval(Str<|FantomEx.keyed("iconXs")|>) }

    // a private slot is for Fantom only
    verifyEval(Str<|FantomEx().internalField|>, "internal field")
    verifyEval(Str<|FantomEx().internalMethod|>, "internal method")
    verifyEval(Str<|FantomEx().protectedMethod|>, "protected method")
    verifyEval(Str<|do x: FantomEx(); x.internalField = "set"; x.internalField; end|>, "set")
    verifyPrivate(Str<|FantomEx().privField|>, "privField")
    verifyPrivate(Str<|FantomEx().privMethod|>, "privMethod")
    verifyPrivate(Str<|FantomEx.privStatic|>, "privStatic")
    verifyPrivate(Str<|FantomEx()->privField|>, "privField")
    verifyErr(EvalErr#) { eval(Str<|do x: FantomEx(); x.privField = "set"; end|>) }
    verifyEval(Str<|FantomEx().privSetter|>, "priv setter")
    verifyEval(Str<|do x: FantomEx(); x.internalSetter = "set"; x.internalSetter; end|>, "set")
    verifyErrMsg(EvalErr#, "sys::Err: Field setter is private: testAxon::FantomEx.privSetter") { eval(Str<|do x: FantomEx(); x.privSetter = "set"; end|>) }

    // functions
    verifyEval(Str<|FantomEx.fn0(()=>123)|>, n(123))
    verifyEval(Str<|FantomEx.fn1([1, 2, 3]) x => x + 100|>, Obj?[n(101), n(102), n(103)])
    verifyEval(Str<|FantomEx.fn2((a,b)=>[a, b])|>, Obj?["a", "b"])
    verifyEval(Str<|FantomEx.fn3((a,b,c)=>[a, b, c])|>, Obj?["a", "b", "c"])
    verifyEval(Str<|FantomEx.fn4((a,b,c,d)=>[a, b, c, d])|>, Obj?["a", "b", "c", "d"])
    verifyEval(Str<|FantomEx.fn5((a,b,c,d,e)=>[a, b, c, d, e])|>, Obj?["a", "b", "c", "d", "e"])
    verifyEval(Str<|FantomEx.fn6((a,b,c,d,e,f)=>[a, b, c, d, e, f])|>, Obj?["a", "b", "c", "d", "e", "f"])

    // components
    verifyEval(Str<|comp.spec|>, cs.ns.spec("sys.comp::Comp"))
    verifyEval(Str<|comp.a|>, null)
    verifyEval(Str<|comp.a = "1st"|>, "1st")
    verifyEval(Str<|comp.dump|>, null)
    verifyEval(Str<|comp.a|>, "1st")
    verifyEval(Str<|comp.x|>, null)
    verifyEval(Str<|comp.x = "2nd"|>, "2nd")
    verifyEval(Str<|comp.x|>, "2nd")

    // errors
    verifyErrMsg(UnknownTypeErr#, "Bad") { eval("Bad.foo") }
    verifyErrMsg(UnknownTypeErr#, "sys::Bad") { eval("sys::Bad.foo") }
    verifyErrMsg(UnknownTypeErr#, "util::Console") { eval("util::Console.cur") }
    verifyErrMsg(UnknownSlotErr#, "Unknown slot: testAxon::FantomEx.bad") { eval("FantomEx.make.bad") }
  }

  ** A bare type name which two pods have is an error, unless one of
  ** them is preferred; a qualified name always says which
  Void testPrefer()
  {
    sys := Pod.find("sys")
    me  := typeof.pod
    eval := |AxonFFI ffi, Str src->Obj?|
    {
      cx := FantomTestContext(this)
      cx.ffi = ffi
      return cx.evalExpr(cx.parse(src))
    }
    msgOf := |AxonFFI ffi, Str src->Str|
    {
      try { eval(ffi, src); return "no err" }
      catch (Err e) { return e.toStr + " " + (e.cause?.toStr ?: "") }
    }

    // sys and this pod both have a Zip
    verifyEq(msgOf(FantomAxonFFI([sys, me]), "Zip.which").contains("Ambiguous type name"), true)

    // the preferred pod wins, and the first of them
    verifyEq(eval(FantomAxonFFI([sys, me], [me]), "Zip.which"), "testAxon")
    verifyEq(eval(FantomAxonFFI([sys, me], [me, sys]), "Zip.which"), "testAxon")
    verifyEq(msgOf(FantomAxonFFI([sys, me], [sys, me]), "Zip.which").contains("which"), true)

    // a preferred pod need not be listed twice
    verifyEq(eval(FantomAxonFFI([sys], [me]), "Zip.which"), "testAxon")

    // the type which lost is named with its pod
    verifyEq(eval(FantomAxonFFI([sys, me], [sys]), "testAxon::Zip.which"), "testAxon")

    // a name the preferred pods do not have is found in the rest
    verifyEq(eval(FantomAxonFFI([sys, me], [me]), "Date.fromStr(\"2024-04-21\")"), Date("2024-04-21"))
  }

  Void testLazyCallList()
  {
    cx := FantomTestContext(this)
    Actor.locals.set(AxonContext.actorLocalsKey, cx)
    try
    {
      f := FantomFn.reflectType(LazyThunkFuncs#)["lazyEcho"]
      verifyEq(f.isLazy, true)

      // Thunk.callList wraps values as literal exprs
      verifyEq(f.callList(["site", n(3)]), "site | 3")

      // exprs pass through to evaluate lazily in the func
      verifyEq(f.callList([cx.parse("1 + 2"), null]), "3 | omitted")

      // null is an omitted optional arg, distinct from a null literal
      verifyEq(f.callList(["site", null]), "site | omitted")
      verifyEq(f.callList(["site", Literal.nullVal]), "site | null")
    }
    finally Actor.locals.remove(AxonContext.actorLocalsKey)
  }

//////////////////////////////////////////////////////////////////////////
// Errs
//////////////////////////////////////////////////////////////////////////

  Void testErrs()
  {
    // throw of a Fantom err raises it as it is
    verifyErrMsg(CancelledErr#, "stop") { eval(Str<|throw CancelledErr("stop")|>) }
    verifyErrMsg(CancelledErr#, "stop") { eval(Str<|do x: CancelledErr("stop"); throw x; end|>) }
    verifyErrMsg(FantomExErr#, "boom")  { eval(Str<|throw FantomExErr("boom", {foo})|>) }

    // throw of anything else is still a ThrowErr
    verifyErr(ThrowErr#) { eval(Str<|throw "stop"|>) }
    verifyErr(ThrowErr#) { eval(Str<|throw FantomEx()|>) }

    // catch var of a plain err
    //          expr                                           expect
    verifyCatch(Str<|throw CancelledErr("stop")|>,             ["dis":"sys::CancelledErr: stop", "type":"sys::CancelledErr"])
    verifyCatch(Str<|FantomEx.fail("boom")|>,                  ["dis":"sys::ArgErr: boom", "type":"sys::ArgErr"])

    // catch var of a XetoErr has its meta
    verifyCatch(Str<|throw FantomExErr("boom", {})|>,          ["dis":"testAxon::FantomExErr: boom", "type":"testAxon::FantomExErr"])
    verifyCatch(Str<|throw FantomExErr("boom", {foo, n:3})|>,  ["dis":"testAxon::FantomExErr: boom", "type":"testAxon::FantomExErr", "foo":m, "n":n(3)])

    // dis and errTrace of the meta win; err and type do not
    verifyCatch(Str<|throw FantomExErr("boom", {dis:"remote", errTrace:"trace", errType:"x::Y", type:"x", err:"x"})|>,
      ["dis":"remote", "errTrace":"trace", "errType":"x::Y", "type":"testAxon::FantomExErr"])

    // EvalErr has the meta of its cause
    verifyCatch(Str<|throw FantomEx.wrap(FantomExErr("boom", {foo, dis:"remote"}))|>, ["dis":"remote", "type":"axon::EvalErr", "foo":m])
    verifyCatch(Str<|throw FantomEx.wrap(CancelledErr("stop"))|>,                    ["dis":"axon::EvalErr: failed", "type":"axon::EvalErr"])

    // ThrowErr is its own meta
    verifyCatch(Str<|throw {dis:"bad", foo}|>, ["dis":"bad", "foo":m])
  }

  ** Verify the tags of the error var of a catch; `err` and `errTrace`
  ** are always there
  Void verifyCatch(Str expr, Str:Obj expect)
  {
    Dict e := eval("try $expr catch (e) e")
    verifyEq(e["err"], m, expr)
    verifyEq(e["errTrace"] is Str, true, expr)
    expect.each |v, n| { verifyEq(e[n], v, "$expr $n") }
    verifyEq(Etc.dictNames(e).sort, expect.keys.addAll(["err", "errTrace"]).unique.sort, expr)
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  Void verifyPrivate(Str expr, Str slot)
  {
    verifyErrMsg(Err#, "Slot is private: testAxon::FantomEx.$slot") { eval(expr) }
  }

  Void verifyEval(Str expr, Obj? expect)
  {
    actual := eval(expr)
    //echo("-- $expr | $actual ?= $expect")
    verifyEq(actual, expect)
  }

  Obj? eval(Str expr)
  {
    cx := FantomTestContext(this)
    return cx.evalExpr(cx.parse(expr), AxonScope().set("comp", comp))
  }

}

**************************************************************************
** FantomEx
**************************************************************************

@Js
class FantomEx
{
  new make() { ctor = "make" }
  new make2(Str s) { ctor = "make2 $s" }
  new make3(Number n) { ctor = "make3 $n" }
  new make4(Int x, Duration y, Int z := 99) { ctor = "make4 $x $y $z" }
  new make5(Date x, Date y, Str? z := null) { ctor = "make5 $x $y $z" }

  // only public constructors are matched
  private new makePrivate(Str s) { ctor = "private $s" }
  internal new makeInternal(Number n) { ctor = "internal $n" }

  const Str ctor
  Str foo  := "foo!"
  Str bar() { "bar!" }
  Number add1(Number a, Number b) { a + b }
  static Float add2(Int a, Float b) { b + a }
  static Duration add3(Duration a, Duration b) { b + a }
  static const Str sx := "static field"
  Weekday weekday := Weekday.mon
  FantomExEnum key := FantomExEnum.def
  static Weekday day(Weekday x) { x }
  static FantomExEnum keyed(FantomExEnum x) { x }

  // a private slot is not called from Axon; internal and protected are
  private Str privField := "private field"
  private Str privMethod() { "private method" }
  private static Str privStatic() { "private static" }
  Str privSetter := "priv setter" { private set }
  Str internalSetter := "internal setter" { internal set }
  internal Str internalField := "internal field"
  internal Str internalMethod() { "internal method" }
  protected Str protectedMethod() { "protected method" }

  static Filter filter1(Filter x) { x }

  static Obj? fail(Str msg) { throw ArgErr(msg) }
  static Err wrap(Err cause) { EvalErr("failed", AxonContext.cur, FileLoc.unknown, cause) }

  static Obj? fn0(|->Obj?| f) { f() }
  static Number[] fn1(Number[] list, |Number->Number| f) { list.map(f) }
  static Obj[] fn2(|Obj? a, Obj? b->Obj| f) { f("a", "b") }
  static Obj[] fn3(|Obj? a, Obj? b, Obj? c->Obj| f) { f("a", "b", "c") }
  static Obj[] fn4(|Obj? a, Obj? b, Obj? c, Obj? d->Obj| f) { f("a", "b", "c", "d") }
  static Obj[] fn5(|Obj? a, Obj? b, Obj? c, Obj? d, Obj? e->Obj| f) { f("a", "b", "c", "d", "e") }
  static Obj[] fn6(|Obj? a, Obj? b, Obj? c, Obj? d, Obj? e, Obj? f->Obj| f) { f("a", "b", "c", "d", "e", "f") }
}

**************************************************************************
** FantomExErr
**************************************************************************

@Js
const class FantomExErr : XetoErr
{
  new make(Str msg, Dict meta) : super(msg) { this.meta = meta }
  override const Dict meta
}

**************************************************************************
** LazyThunkFuncs
**************************************************************************

@Js
internal class LazyThunkFuncs
{
  @Axon static Str lazyEcho(Expr a, Expr? b := null)
  {
    cx := AxonContext.cur
    return "${a.eval(cx)} | " + (b == null ? "omitted" : "${b.eval(cx)}")
  }
}

**************************************************************************
** Zip
**************************************************************************

** A type with the name of one in sys, for testPrefer
@Js
internal class Zip
{
  static const Str which := "testAxon"
}

**************************************************************************
** FantomTestContext
**************************************************************************

@Js
internal class FantomTestContext : TestContext
{
  new make(HaystackTest test) : super(test)
  {
    pods := "sys,testAxon".split(',').map |p->Pod| { Pod.find(p) }
    this.ffi = FantomAxonFFI(pods)
  }

  override AxonFFI? ffi
}

**************************************************************************
** TestComp
**************************************************************************

@Js
internal class TestComp : CompObj
{
  Str? a
  {
    get { get("a") }
    set { setUnchecked("a", it); echo("set a $it") }
  }
}

**************************************************************************
** FantomExEnum
**************************************************************************

@Js
enum class FantomExEnum : KeyedEnum
{
  def("default"), sm, iconXs("icon-xs")

  private new make(Str? key := null) { this.key = key ?: name }

  override const Str key
}
