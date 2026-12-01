//
// Copyright (c) 2024, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   25 Nov 2024  Brian Frank  Creation
//

using util
using xeto
using xetom
using xetoc
using haystack
using hx

**
** FidelityTest
**
class FidelityTest : AbstractAxonTest
{
  @HxTestProj
  Void test()
  {
    ns := initNamespace(["ph", "ph.points", "ph.attrs", "ph.protocols", "hx.test.xeto"])

    verifyFidelity(ns, "bool",  true, true)
    verifyFidelity(ns, "int",   123, n(123), 123f)
    verifyFidelity(ns, "float", 72f, n(72f), 72f)
    verifyFidelity(ns, "number", n(90, "kW"), n(90, "kW"), "90kW")
    verifyFidelity(ns, "str", "hello", "hello", "hello")
    verifyFidelity(ns, "uri", `file.txt`, `file.txt`, "file.txt")
    verifyFidelity(ns, "date", Date("2024-11-25"), Date("2024-11-25"), "2024-11-25")
    verifyFidelity(ns, "time", Time("14:30:00"), Time("14:30:00"), "14:30:00")
    verifyFidelity(ns, "dateTime", DateTime("2024-11-25T10:24:35-05:00 New_York"), DateTime("2024-11-25T10:24:35-05:00 New_York"), "2024-11-25T10:24:35-05:00 New_York")
    verifyFidelity(ns, "span", Span("2024-11-25"), Span("2024-11-25"), "2024-11-25")

    verifyFidelity(ns, "tz", TimeZone("Chicago"), "Chicago")
    verifyFidelity(ns, "unit", Unit("ft"), "ft")
    verifyFidelity(ns, "unitQuantity", UnitQuantity.electricCurrentDensity, "electricCurrentDensity")
    verifyFidelity(ns, "spanMode", SpanMode.yesterday, "yesterday")
    verifyFidelity(ns, "version", Version("4.0.9"), "4.0.9")

    verifyFidelity(ns, "scalarA", Scalar("hx.test.xeto::ScalarA", "alpha"), "alpha")
    verifyFidelity(ns, "scalarB", Scalar("hx.test.xeto::ScalarB", "bravo"), "bravo")

    verifyFidelity(ns, "numbers", Obj[2, 3f, n(4)], Obj[n(2), n(3), n(4)])
  }

  Void verifyFidelity(Namespace ns, Str slot, Obj full, Obj hay, Obj json := hay) // not using json now
  {
    spec := ns.spec("hx.test.xeto::Fidelity")
    a    := ns.instance("hx.test.xeto::fidelityA")
    b    := ns.instance("hx.test.xeto::fidelityB")

    // spec def val
    v := spec.slot(slot).meta["val"]
    if (debug) echo(">>>> $slot")
    if (debug) echo("   > sd = $v [$v.typeof]")
    verifyValEq(v, full)

    // instantiate spec
    v = ((Dict)ns.instantiate(spec)).get(slot)
    if (debug) echo("   > if = $v [$v.typeof]")
    verifyValEq(v, full)

    // instance A
    v = a.get(slot)
    if (debug) echo("   > af = $v [$v.typeof]")
    verifyValEq(v, full)

    // instance B
    v = b.get(slot)
    if (debug) echo("   > bf = $v [$v.typeof]")
    verifyValEq(v, full)

    // instantiate spec via haystack fidelity
    v = ((Dict)ns.instantiate(spec, Etc.dict1("haystack", m))).get(slot)
    if (debug) echo("   > ih = $v [$v.typeof]")
    verifyValEq(v, hay)

    // instance A piped to toHaystack
    v = XetoUtil.toHaystack(a).trap(slot)
    if (debug) echo("   > ah = $v [$v.typeof]")
    verifyValEq(v, hay)

    // haystack scalar piped to fromHaystack
    if (full isnot List)
    {
      v = XetoUtil.fromHaystack(spec.slot(slot), hay)
      if (debug) echo("   > fh = $v [$v.typeof]")
      verifyValEq(v, full)
      verifySame(XetoUtil.fromHaystack(spec.slot(slot), full), full)
    }

    // Axon spec (does not normalize to Haystack)
    Spec axonS := eval("""spec("hx.test.xeto::Fidelity.${slot}")""")
    v = axonS.get("val")
    if (debug) echo("   > xs = $v [$v.typeof]")
    verifyValEq(v, full)

    // Axon specMeta (haystack fidelity)
    Dict axonM := eval("""spec("hx.test.xeto::Fidelity.${slot}").specMeta""")
    v = axonM.get("val")
    if (debug) echo("   > xd = $v [$v.typeof]")
    verifyValEq(v, hay)

    // Axon specMeta (haystack fidelity)
    axonM = eval("""spec("hx.test.xeto::Fidelity.${slot}").specMetaOwn""")
    v = axonM.get("val")
    if (debug) echo("   > xd = $v [$v.typeof]")
    verifyValEq(v, hay)

    // Axon instantiate (haystack fidelity)
    Dict axonI := eval("""spec("hx.test.xeto::Fidelity").instantiate""")
    v = axonI[slot]
    if (debug) echo("   > xi = $v [$v.typeof]")
    verifyValEq(v, hay)

    // Axon instance (haystack fidelity)
    Dict axonA := eval("""instance("hx.test.xeto::fidelityA")""")
    v = axonA[slot]
    if (debug) echo("   > xa = $v [$v.typeof]")
    verifyValEq(v, hay)

    // Axon instances (haystack fidelity)
    Dict axonB := eval("""instances().find(x => x->id.toStr == "hx.test.xeto::fidelityB")""")
    v = axonB[slot]
    if (debug) echo("   > xb = $v [$v.typeof]")
    verifyValEq(v, hay)
  }

  @HxTestProj
  Void testFlag()
  {
    ns := initNamespace(["ph", "ph.points", "ph.attrs", "ph.protocols", "hx.test.xeto"])

    // known kinds
    haystacks := Str:Spec[:]
    Kind.listing.each |kind|
    {
      // these are special we do not consider haystack types
      qname := "sys::" + kind.name
      if (kind === Kind.obj) return
      if (kind === Kind.bin) return
      if (kind === Kind.span) return
      if (kind === Kind.xstr) return

      if (kind === Kind.none)   qname = "sys::None"
      if (kind === Kind.coord)  qname = "ph::Coord"
      if (kind === Kind.symbol) qname = "ph::Symbol"


      spec := ns.spec(qname)
      haystacks[spec.qname] = spec

      verifyFlag(ns, spec, true)
    }

    // now everything that is not a kind
    ns.eachType |spec|
    {
      // check flag
      verifyFlag(ns, spec, haystacks[spec.qname] != null)

      // slots always return false, only types have flag
      spec.slots.each |slot|
      {
        verifyFlag(ns, slot, false)
        verifyFlag(ns, slot.type, haystacks[slot.type.qname] != null)
      }
    }
  }

  Void verifyFlag(Namespace ns, Spec spec,  Bool expect)
  {
    // echo("-- $spec: $spec.type | isHaystack=$spec.isHaystack ?= $expect")
    verifyEq(spec.isHaystack, expect)
  }

  const Bool debug := false
}

