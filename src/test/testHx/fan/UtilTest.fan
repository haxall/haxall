//
// Copyright (c) 2024, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   16 Jul 2025  Brian Frank  Creation
//

using xeto
using xetom
using haystack
using hx

**
** WatchTest
**
class UtilTest : HxTest
{

  Void testProjName()
  {
    badTag := "Project name not valid tag name"
    tooShort := "Project name too short"
    tooLong  := "Project name too long"

    verifyProjName("",        tooShort)
    verifyProjName("a",       tooShort)
    verifyProjName("ab",      tooShort)
    verifyProjName("abc",     null)
    verifyProjName("sys",     null)
    verifyProjName("abcd",    null)
    verifyProjName("fooBar4", null)
    verifyProjName("x"*62,    null)
    verifyProjName("x"*63,    tooLong)

    verifyProjName("abCd", null)
    verifyProjName("-acd", badTag)
    verifyProjName("acd-", badTag)
    verifyProjName("3bcd", badTag)
    verifyProjName("Abcd", badTag)
    verifyProjName("abcD", null)
    verifyProjName("a3b4", null)
    verifyProjName("ab d", badTag)
    verifyProjName("ab:d", badTag)
  }

  Void verifyProjName(Str n, Str? expect)
  {
    msg := HxUtil.checkProjNameErr(n)
    // echo("-- $n | $msg")
    verifyEq(msg, expect)
    if (expect == null) HxUtil.checkProjName(n)
    else verifyErr(ArgErr#) { HxUtil.checkProjName(n) }
  }

//////////////////////////////////////////////////////////////////////////
// Pods Cache Key
//////////////////////////////////////////////////////////////////////////

  Void testPodsCacheKey()
  {
    pods := [Pod.find("hx"), Pod.find("haystack"), Pod.find("axon")]
    key := XetoCrypto.podsCacheKey(pods)

    // key is the bare base64uri SHA-256, no prefix
    verifyEq(key.size, 43)
    verifyEq(key.contains(":"), false)

    // deterministic and order independent; caller's list is not resorted
    verifyEq(XetoCrypto.podsCacheKey(pods.dup.reverse), key)
    verifyEq(pods.first.name, "hx")

    // a different pod set yields a different key
    verifyNotEq(XetoCrypto.podsCacheKey(pods[0..1]), key)
    verifyNotEq(XetoCrypto.podsCacheKey(pods.dup.add(Pod.find("folio"))), key)
  }

//////////////////////////////////////////////////////////////////////////
// Settings
//////////////////////////////////////////////////////////////////////////

  Void testSettingsClamp()
  {
    verifyClamp("int", n(0),         1)
    verifyClamp("int", n(1),         1)
    verifyClamp("int", n(77),        77)
    verifyClamp("int", n(500),       500)
    verifyClamp("int", n(501),       500)
    verifyClamp("dur", n(5, "ms"),   1sec)
    verifyClamp("dur", n(5, "min"),  5min)
    verifyClamp("dur", n(2, "day"),  1hr)
    verifyClamp("num", n(-3),        n(0))
    verifyClamp("num", n(3, "kW"),   n(3, "kW"))
    verifyClamp("num", n(30, "kW"),  n(9, "kW"))
    verifyClamp("kw",  n(1, "kW"),   n(2, "kW"))
    verifyClamp("kw",  n(1, "°C"),   n(1, "°C"))
    verifyClamp("kw",  n(1),         n(1))
  }

  private Void verifyClamp(Str name, Obj val, Obj expect)
  {
    x := TestClampSettings(Etc.dict1(name, val))
    verifyEq(Settings.getField(x, name), expect)
    verifyEq(x[name], val)
  }

  Void testSettings()
  {
    x := TestSettings(Etc.dict0)
    verifyEq(x.int, 99)
    verifyEq(x.num, n(99))
    verifyEq(x.dur, 99sec)
    verifyEq(x.bool, false)
    verifyEq(x.isEmpty, true)
    verifyEq(x.has("int"), false)
    verifyEq(x.missing("int"), true)
    verifyEq(x["int"], null)
    verifyErr(UnknownNameErr#) { x->int }

    x = TestSettings(Etc.dict4("int", n(3), "num", n(4, "kW"), "dur", n(5, "hr"), "bool", m))
    verifyEq(x.int, 3)
    verifyEq(x.num, n(4, "kW"))
    verifyEq(x.dur, 5hr)
    verifyEq(x.bool, true)
    verifyEq(x.isEmpty, false)
    verifyEq(x.has("int"), true)
    verifyEq(x.missing("int"), false)
    verifyEq(x["int"], n(3))
    verifyEq(x->int, n(3))
    verifyEq(Etc.dictToMap(x), Str:Obj?["int":n(3), "num":n(4, "kW"), "dur":n(5, "hr"), "bool":m])
    verifyEq(Settings.getField(x, "int"),  3)
    verifyEq(Settings.getField(x, "dur"),  5hr)
    verifyEq(Settings.getField(x, "bool"), true)
    verifyErr(ArgErr#) { Settings.getField(Etc.dict1("int", n(12)), "int") }
    verifyErr(ArgErr#) { Settings.getField(x, "invalidField") }
    verifyErr(ArgErr#) { Settings.getField(x, "secret") }

    errs := Str[,]
    onErr := |Str e| { errs.add(e) }
    x = TestSettings(Etc.dict4("int", "bad", "num", "bad", "dur", n(5), "bool", true), onErr)
    // echo(errs.join("\n"))
    verifyEq(errs.size, 3)
    verifyEq(x.int, 99)
    verifyEq(x.num, n(99))
    verifyEq(x.dur, 99sec)
    verifyEq(x.bool, true)
    verifyEq(x.isEmpty, false)
    verifyEq(x.has("int"), true)
    verifyEq(x.missing("int"), false)
    verifyEq(x["int"], "bad")
    verifyEq(x->int, "bad")
  }
}

@Js
internal const class TestClampSettings : Settings
{
  static new wrap(Dict d) { create(TestClampSettings#, d) |e| { throw Err(e) } }
  new make(Dict d, |This| f) : super(d) { f(this) }
  @Setting { meta = "minVal: 1\nmaxVal: 500" } const Int int := 50
  @Setting { meta = "minVal: 1sec\nmaxVal: 1hr" } const Duration dur := 1min
  @Setting { meta = "minVal: 0\nmaxVal: 9" } const Number num := Number(5)
  @Setting { meta = "minVal: 2kW" } const Number kw := Number(5)
}

internal const class TestSettings : Settings
{
  static new wrap(Dict d, |Str|? onErr := null) { create(TestSettings#, d, onErr) }
  new make(Dict d, |This| f) : super(d) { f(this) }
  @Setting const Int int := 99
  @Setting const Number num := Number(99)
  @Setting const Duration dur := 99sec
  @Setting const Bool bool
  const Str secret := "shhh"
}

