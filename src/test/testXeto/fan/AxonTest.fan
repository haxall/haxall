//
// Copyright (c) 2023, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   10 Mar 2023  Brian Frank  Creation
//

using util
using xeto
using xetom
using haystack
using axon
using folio
using hx

**
** AxonTest
**
class AxonTest : AbstractAxonTest
{

//////////////////////////////////////////////////////////////////////////
// Bindings
//////////////////////////////////////////////////////////////////////////

  Void testBindings()
  {
    ns := XetoEnv.cur.resolveNamespace(["axon"])

    x := ns.spec("axon::AxonSrc")
    verifyEq(x.isScalar, true)
    verifyEq(x.fantomType, AxonSrc#)
  }

//////////////////////////////////////////////////////////////////////////
// Build Checks
//////////////////////////////////////////////////////////////////////////

  Void testBuildChecks()
  {
    dir := tempDir + `axonsrc/test.axonsrc/`
    dir.delete
    (dir + `lib.xeto`).out.print(
      Str<|pragma: Lib < version: "1.0.0", depends: { { lib: "sys" }, { lib: "axon" } } >

           +Funcs {
             good: Func <axon:"today()"> { returns: Obj? }
             badBody: Func <axon:"foo\nbar"> { returns: Obj? }
             badParam: Func <axon:"a"> { a: Obj? <axon:"1 +">, returns: Obj? }
           }

           TestTask: Dict { expr: AxonSrc }

           @task: TestTask { expr: "readAll(" }
           |>).close

    // normal compile never runs build-only rules
    verifyEq(compileAxonSrcLib(dir, null).errs.size, 0)

    // build reports every bad source at its scalar and writes no zip
    zip := tempDir + `axonsrc/test.axonsrc.xetolib`
    c := compileAxonSrcLib(dir, zip)
    verifyEq(zip.exists, false)
    verifyBuildErr(c.errs[0], 11, "Slot 'expr': Invalid Axon: line 1: Unexpected token eof")
    verifyBuildErr(c.errs[1], 5, "Meta 'axon': Invalid Axon: line 2: Expecting end of file, not identifier 'bar'")
    verifyBuildErr(c.errs[2], 6, "Meta 'axon': Invalid Axon: line 1: Unexpected token eof")
    verifyEq(c.errs.size, 3)
  }

  private XetoCompiler compileAxonSrcLib(File dir, File? zip)
  {
    c := XetoCompiler.init
    {
      it.ns      = XetoEnv.cur.resolveNamespace(["sys", "axon"])
      it.libName = "test.axonsrc"
      it.input   = dir
      it.build   = zip
    }
    try c.compileLib; catch (XetoCompilerErr e) {}
    return c
  }

  private Void verifyBuildErr(XetoCompilerErr e, Int line, Str msg)
  {
    verifyEq(e.loc.line, line)
    verifyEq(e.msg, msg)
  }

//////////////////////////////////////////////////////////////////////////
// Comp
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testComp()
  {
    cs := CompSpace(ns).install
    x := cs.root

    // test out axon methods
    verifyCompAxon(x, Str<|x.has("foo")|>,      false)
    verifyCompAxon(x, Str<|x.missing("foo")|>,  true)
    verifyCompAxon(x, Str<|x.get("foo")|>,      null)
    verifyCompAxon(x, Str<|x.set("foo", "!")|>, x)
    verifyCompAxon(x, Str<|x.has("foo")|>,      true)
    verifyCompAxon(x, Str<|x.missing("foo")|>,  false)
    verifyCompAxon(x, Str<|x.get("foo")|>,      "!")
    verifyCompAxon(x, Str<|x->foo|>,            "!")

    CompSpace.uninstall
  }

  Void verifyCompAxon(Comp x, Str axon, Obj? expect)
  {
    cx := makeContext
    actual := cx.evalExpr(cx.parse(axon), AxonScope().set("x", x))
    // echo("---> $axon | $actual")
    verifyEq(actual, expect)
  }
//////////////////////////////////////////////////////////////////////////
// SpecsExpr
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testSpecExpr()
  {
    // simple
    ns := initNamespace(["ph", "ph.points", "ph.attrs", "ph.protocols", "hx.test.xeto", "hx.test.xeto.deep"])
    verifySpecRef(Str<|Str|>, "sys::Str")
    verifySpecRef(Str<|Dict|>, "sys::Dict")
    verifySpecRef(Str<|Point|>, "ph::Point")

    // qualified
    verifySpecRef(Str<|ph::Point|>, "ph::Point")
    verifySpecRef(Str<|ph.points::AirTempSensor|>, "ph.points::AirTempSensor")
    verifySpecRef(Str<|hx.test.xeto::Alpha|>, "hx.test.xeto::Alpha")
    verifySpecRef(Str<|hx.test.xeto.deep::Beta|>, "hx.test.xeto.deep::Beta")

    // calling a type is an error with conversion hint if to func exists
    verifyEvalErrMsg(Str<|Str(123)|>, "Type Str is not a callable func; use toStr() to convert")
    verifyEvalErrMsg(Str<|Point(123)|>, "Type Point is not a callable func")

    // var hiding a func gives its qname
    verifyEvalErrMsg(Str<|do names: 3; {a}.names() end|>, "Local variable \"names\" is hiding top-level function; rename the var or call axon::names(x)")
    verifyEq(makeContext.eval(Str<|do names: 3; axon::names({a}) end|>), Str["a"])
    verifyErr(SyntaxErr#) { makeContext.eval(Str<|do names: 3; {a}.axon::names() end|>) }
  }

  @HxTestProj
  Void testFoldErr()
  {
    // fold func called without acc uses foldOn meta from its spec
    verifyEvalErrMsg("avg([1, 2])",   "avg is a fold func; use list.fold(avg)")
    verifyEvalErrMsg("count([1, 2])", "count is a fold func; use list.fold(count)")
    verifyEvalErrMsg("trim()",        "trim missing arg 'val'")
  }

  @HxTestProj
  Void testUnknownHints()
  {
    initNamespace(["hx.math"])
    cx := makeContext
    AxonHints.map.each |hint, name|
    {
      // name is still unknown and every func in hint resolves
      verifyNull(cx.resolveTopFn(name, false), name)
      m := Regex<|(\w+)\(|>.matcher(hint)
      while (m.find) verifyNotNull(cx.resolveTopFn(m.group(1), false), "$name: $hint")
    }

    verifyEvalErrMsg(Str<|typeof(3)|>, "Unknown symbol 'typeof'; use specOf(x) or debugType(x)")
    verifyEvalErrMsg(Str<|{a}.keys|>, "Unknown symbol 'keys'; use names(dict)")
    verifyEvalErrMsg(Str<|notAFuncAtAll(3)|>, "Unknown symbol 'notAFuncAtAll'")

    // hints do what they say
    verifyEq(cx.eval(Str<|specQName(specOf(3))|>), "sys::Number")
    verifyEq(cx.eval(Str<|floor(3.7)|>), Number(3))
    verifyEq(cx.eval(Str<|[{a:1}].toGrid.toRecList.size|>), Number(1))
    verifyEq(cx.eval(Str<|[{a:1}, {a:2}].toGrid.findAll(r => r->a > 1).size|>), Number(1))
    verifyEq(cx.eval(Str<|[1, 2, 3, 4][-2..-1]|>), Obj?[Number(3), Number(4)])
    verifyEq(cx.eval(Str<|"hello"[0..2]|>), "hel")
    verifyEq(cx.eval(Str<|[3, 1, 2].sortr|>), Obj?[Number(3), Number(2), Number(1)])
    verifyEq(cx.eval(Str<|debugType(3)|>) is Str, true)
  }

  Void verifyEvalErrMsg(Str expr, Str msg)
  {
    cx := makeContext
    try { cx.eval(expr); fail(expr) }
    catch (EvalErr e) verifyEq(e.msg, msg)
  }

  Spec verifySpecRef(Str expr, Str qname)
  {
    cx := makeContext
    Spec x := cx.eval(expr)
    // echo(":::REF:::: $expr => $x [$x.typeof]")
    verifySame(cx.ns, ns)
    verifySame(x, ns.spec(qname))
    return x
  }

//////////////////////////////////////////////////////////////////////////
// Reflection Funcs
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testReflect()
  {
    ns := initNamespace(["ph", "ph.points", "ph.attrs", "ph.protocols", "hx.test.xeto"])

    // specLib
    verifySame(eval("""specLib("ph.points")"""), ns.lib("ph.points"))
    verifySame(eval("""specLib(@lib:ph.points)"""), ns.lib("ph.points"))
    verifyEq(eval("""specLib("badone", false)"""), null)
    verifyEq(eval("""specLib(@lib:bad.one, false)"""), null)
    verifyEvalErr("specLib(Str)", ArgErr#)

    // specLibs
    verifyDictsEq(eval("""specLibs()"""), ns.libs)
    verifyDictsEq(eval("""specLibs(id==@lib:ph.points)"""), [ns.lib("ph.points")])

    // spec
    verifySame(eval("""spec("sys::Str")"""), ns.spec("sys::Str"))
    verifySame(eval("""spec(@sys::Str)"""), ns.spec("sys::Str"))
    verifySame(eval("""spec("ph::Site.site")"""), ns.spec("ph::Site.site"))
    verifyEq(eval("""spec("ph::Site.badOne", false)"""), null)

    // specs
    allTypes := Spec[,]
    ns.eachType |t| { allTypes.add(t) }
    verifyDictsEq(eval("""specs()"""), allTypes)
    verifyDictsEq(eval("""specs(null)"""), allTypes)
    verifyDictsEq(eval("""specLib("ph").specs"""), ns.lib("ph").types.list)
    verifyDictsEq(eval("""do x: specLib("ph"); specs(x); end"""), ns.lib("ph").types.list)
    verifyDictsEq(eval("""specs(null, abstract)"""), allTypes.findAll |x| { x.has("abstract") })
    verifyDictsEq(eval("""specs(null, abstract)"""),allTypes.findAll |x| { x.has("abstract") })
    verifyDictsEq(eval("""specs(null, base==@sys::Collection)"""), allTypes.findAll |x| { x.base?.qname == "sys::Collection" })
    verifyDictsEq(eval("""specLib("ph").specs(slots->vav)"""), [ns.spec("ph::Vav")])
    verifyDictsEq(eval("""[specLib("ph")].specs(slots->vav)"""), [ns.spec("ph::Vav")])

    // specFoo
    verifyReflect("Obj", ns.type("sys::Obj"))
    verifyReflect("Str", ns.type("sys::Str"))
    verifyReflect("Dict", ns.type("sys::Dict"))
    verifyReflect("LibOrg", ns.type("sys::LibOrg"))
    verifyReflect("Ahu", ns.type("ph::Ahu"))

    // specx
    verifyEq(eval("""spec(TestSite)["foo"]"""), null)
    verifyEq(eval("""specx(TestSite)["foo"]"""), "building")

    // specMember, specSlot, specGlobal
    verifySame(eval("""specMember(Ahu, "area")"""),          ns.spec("ph::PhEntity.area"))
    verifySame(eval("""specMember(Ahu, "equipRef")"""),      ns.spec("ph::Equip.equipRef"))
    verifySame(eval("""specMember(Ahu, "badOne", false)"""), null)
    verifySame(eval("""specSlot(Ahu, "equipRef")"""),        ns.spec("ph::Equip.equipRef"))
    verifySame(eval("""specSlot(Ahu, "area", false)"""),     null)
    verifySame(eval("""specSlot(Ahu, "badOne", false)"""),   null)
    verifySame(eval("""specGlobal(Ahu, "equipRef")"""),      ns.spec("ph::PhEntity.equipRef"))
    verifySame(eval("""specGlobal(Ahu, "area")"""),          ns.spec("ph::PhEntity.area"))
    verifySame(eval("""specGlobal(Ahu, "badOne", false)"""), null)

    // instance
    verifyDictEq(eval("""instance("hx.test.xeto::test-a")"""), ns.instance("hx.test.xeto::test-a"))
    verifyDictEq(eval("""instance(@hx.test.xeto::test-a)"""), ns.instance("hx.test.xeto::test-a"))
    verifyEq(eval("""instance(@bad::one, false)"""), null)

    // instances
    allInstances := Dict[,]
    ns.libs.each |lib|
    {
      lib.instances.each |x|
      {
        allInstances.add(toHay(x))
      }
    }

    verifyDictsEq(eval("""instances()"""), allInstances)
    verifyDictsEq(eval("""do x: specLib("hx.test.xeto"); instances(x); end"""), toHay(ns.lib("hx.test.xeto").instances))
    verifyDictsEq(eval("""specLib("hx.test.xeto").instances"""), toHay(ns.lib("hx.test.xeto").instances))
    verifyDictsEq(eval("""[specLib("hx.test.xeto")].instances(alpha)"""), [ns.instance("hx.test.xeto::test-a")])
  }

  Void verifyReflect(Str expr, Spec spec)
  {
    verifyEval("specParent($expr)", spec.parent)
    verifyEval("specName($expr)", spec.name)
    verifyEval("specQName($expr)", spec.qname)
    verifyEval("specType($expr)", spec.type)
    verifyEval("specBase($expr)", spec.base)
    verifyDictEq(eval("specMetaOwn($expr)"), spec.metaOwn)
    verifyDictEq(eval("specMembers($expr)"), spec.members.toDict)
    verifyDictEq(eval("specMembersOwn($expr)"), spec.membersOwn.toDict)
    verifyDictEq(eval("specSlots($expr)"), spec.slots.toDict)
    verifyDictEq(eval("specSlotsOwn($expr)"), spec.slotsOwn.toDict)
    verifyDictEq(eval("specGlobals($expr)"), spec.globals.toDict)
    verifyDictEq(eval("specGlobalsOwn($expr)"), spec.globalsOwn.toDict)
  }

//////////////////////////////////////////////////////////////////////////
// SpecOf function
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testSpecOf()
  {
    ns := initNamespace(["ph"])

    verifySpec(Str<|specOf(marker())|>, "sys::Marker")
    verifySpec(Str<|specOf("hi")|>, "sys::Str")
    verifySpec(Str<|specOf(@id)|>, "sys::Ref")
    verifySpec(Str<|specOf([])|>, "sys::List")
    verifySpec(Str<|specOf({})|>, "sys::Dict")
    verifySpec(Str<|specOf(Str)|>, "sys::Spec")
    verifySpec(Str<|specOf(toGrid("hi"))|>, "sys::Grid")
    verifySpec(Str<|specOf(toGrid("hi"))|>, "sys::Grid")
    verifySpec(Str<|specOf(Str)|>, "sys::Spec")
  }

//////////////////////////////////////////////////////////////////////////
// SpecIs function
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testSpecIs()
  {
    verifySpecIs(Str<|specIs(Str, Obj)|>,    true)
    verifySpecIs(Str<|specIs(Str, Scalar)|>, true)
    verifySpecIs(Str<|specIs(Str, Str)|>,    true)
    verifySpecIs(Str<|specIs(Str, Marker)|>, false)
    verifySpecIs(Str<|specIs(Str, Dict)|>,   false)

    ns := initNamespace(["ph"])

    verifySpecIs(Str<|specIs(Meter, Obj)|>,    true)
    verifySpecIs(Str<|specIs(Meter, Dict)|>,   true)
    verifySpecIs(Str<|specIs(Meter, Entity)|>, true)
    verifySpecIs(Str<|specIs(Meter, Equip)|>,  true)
    verifySpecIs(Str<|specIs(Meter, Point)|>,  false)
    verifySpecIs(Str<|specIs(Meter, Str)|>,    false)
  }

  Void verifySpecIs(Str expr, Bool expect)
  {
    verifyEval(expr, expect)
  }

//////////////////////////////////////////////////////////////////////////
// SpecFits function
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testSpecFits()
  {
    initNamespace(["ph", "ph.points", "ph.points.x", "hx.test.xeto"])

    verifySpecFits("Meter", "Equip", true, true)
    verifySpecFits("Meter", "Point", false, false)

    // sugar subtype by declared base
    verifySpecFits("DischargeFanRunCmd", "DuctFanRunCmd", true, true)
    verifySpecFits("DuctFanRunCmd", "DischargeFanRunCmd", false, false)
    verifySpecFits("ColdDeckDischargeFanRunCmd", "DischargeFanRunCmd", true, true)

    // computed sugar fits only
    verifySpecFits("MyDischargeFanRunCmd", "DischargeFanRunCmd", false, true)
    verifySpecFits("Stage2DischargeFanRunCmd", "MyDischargeFanRunCmd", false, true)
    verifySpecFits("Stage2DischargeFanRunCmd", "Stage3DischargeFanRunCmd", false, false)
  }

  Void verifySpecFits(Str a, Str b, Bool isa, Bool fits)
  {
    verifyEval("specIs($a, $b)", isa)
    verifyEval("specFits($a, $b)", fits)
  }

//////////////////////////////////////////////////////////////////////////
// Fits function
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testFits()
  {
    initNamespace(["ph", "ph.points", "ph.points.x", "hx.test.xeto"])

    verifyEval(Str<|fits("hi", Str)|>,    true)
    verifyEval(Str<|fits("hi", Marker)|>, false)
    verifyEval(Str<|fits("hi", Dict)|>,   false)

    verifyEval(Str<|fits(marker(), Str)|>,    false)
    verifyEval(Str<|fits(marker(), Marker)|>, true)
    verifyEval(Str<|fits(marker(), Dict)|>,   false)

    verifyEval(Str<|fits({}, Str)|>,        false)
    verifyEval(Str<|fits({}, Marker)|>,     false)
    verifyEval(Str<|fits({}, Dict)|>,       true)
    verifyEval(Str<|fits({equip}, Equip)|>, false)
    verifyEval(Str<|fits(Str, Spec)|>,      true)

    verifyEval(Str<|fits({spec:@ph::Ahu}, Equip)|>, true)
    verifyEval(Str<|fits({spec:@ph::Ahu}, Site)|>, false)
    verifyEval(Str<|fits({spec:@ph.points::DuctFanRunCmd, discharge}, DischargeFanRunCmd)|>, true)
    verifyEval(Str<|fits({spec:@ph.points::DuctFanRunCmd}, DischargeFanRunCmd)|>, false)

    // deprecated alias
    verifyEval(Str<|is({spec:@ph.points::DuctFanRunCmd, discharge}, DischargeFanRunCmd)|>, true)

    // mixins only apply thru specx
    verifyEval(Str<|fits({spec:@ph.points::DuctFanRunCmd, return}, ReturnFanRunCmd)|>, true)
    verifyEval(Str<|fits({spec:@ph.points::DuctFanRunCmd, return}, specx(ReturnFanRunCmd))|>, false)
    verifyEval(Str<|fits({spec:@ph.points::DuctFanRunCmd, return, hotDeck}, specx(ReturnFanRunCmd))|>, true)
  }

//////////////////////////////////////////////////////////////////////////
// Filter Is
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testFilterIs()
  {
    ns := initNamespace(["ph"])

    a := Etc.makeDict(["dis":"A"])
    b := Etc.makeDict(["dis":"B", "spec":Ref("ph::Ahu")])
    c := Etc.makeDict(["dis":"C", "spec":Ref("ph::Rtu")])
    recs := [a, b, c]

    verifyFilterIs(recs, "None", Dict[,])
    verifyFilterIs(recs, "Dict", [a, b, c])
    verifyFilterIs(recs, "Equip", [b, c])
    verifyFilterIs(recs, "Ahu", [b, c])
    verifyFilterIs(recs, "Rtu", [c])
  }

  @HxTestProj
  Void testFilterIsSugar()
  {
    ns := initNamespace(["ph", "ph.points", "ph.points.x", "hx.test.xeto"])

    fan := Ref("ph.points::DuctFanRunCmd")
    a := Etc.makeDict(["dis":"A", "spec":fan, "discharge":m])
    b := Etc.makeDict(["dis":"B", "spec":fan, "return":m])
    c := Etc.makeDict(["dis":"C", "spec":Ref("ph.points.x::DischargeFanRunCmd")])
    d := Etc.makeDict(["dis":"D", "spec":fan, "discharge":m, "stage":n(2)])
    e := Etc.makeDict(["dis":"E", "discharge":m, "fan":m, "run":m, "cmd":m, "point":m])
    recs := [a, b, c, d, e]

    // named sugar matches by assertion or nominal anchor plus tags;
    // filters use the plain spec so mixin constraints do not apply
    verifyFilterIs(recs, "DuctFanRunCmd", [a, b, c, d])
    verifyFilterIs(recs, "DischargeFanRunCmd", [a, c, d])
    verifyFilterIs(recs, "ReturnFanRunCmd", [b])
    verifyFilterIs(recs, "Stage2DischargeFanRunCmd", [d])
  }

  Void verifyFilterIs(Dict[] recs, Str expr, Dict[] expect)
  {
    filter := Filter(expr)
    verifyEq(filter.type, FilterType.fits)
    cx := makeContext
    actual := Dict[,]
    recs.each |r| { if (filter.matches(r, cx)) actual.add(r) }
    verifyEq(actual, expect)
  }

//////////////////////////////////////////////////////////////////////////
// Folio ReadAll
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testFolioReadAll()
  {
    ns := initNamespace(["ph"])

    a := addRec(["dis":"a", "spec":Ref("ph::Ahu")])
    b := addRec(["dis":"b", "spec":Ref("ph::Rtu")])
    c := addRec(["dis":"c", "spec":Ref("ph::ElecMeter")])
    d := addRec(["dis":"d", "spec":Ref("ph::Meter")])

    verifyFolioReadAll("Equip", [a, b, c, d])
    verifyFolioReadAll("ph::Equip", [a, b, c, d])
    verifyFolioReadAll("Ahu", [a, b])
    verifyFolioReadAll("ph::Rtu", [b])
    verifyFolioReadAll("Meter", [c, d])
    verifyFolioReadAll("ElecMeter", [c])
  }

  @HxTestProj
  Void testFolioReadAllSugar()
  {
    ns := initNamespace(["ph", "ph.points", "ph.points.x"])

    fan := Ref("ph.points::DuctFanRunCmd")
    a := addRec(["dis":"a", "spec":fan, "discharge":m])
    b := addRec(["dis":"b", "spec":fan, "return":m])
    c := addRec(["dis":"c", "spec":Ref("ph.points.x::DischargeFanRunCmd")])
    d := addRec(["dis":"d", "discharge":m, "fan":m, "run":m, "cmd":m, "point":m])

    verifyFolioReadAll("DuctFanRunCmd", [a, b, c])
    verifyFolioReadAll("DischargeFanRunCmd", [a, c])
    verifyFolioReadAll("ph.points.x::ReturnFanRunCmd", [b])
    verifyFolioReadAll("DischargeFanRunCmd and not discharge", [c])
  }

  Void verifyFolioReadAll(Str filter, Dict[] expect)
  {
    actual := proj.readAll(filter).sortDis
    a := actual.toRows.join(",") { it.dis }
    e := expect.join(",") { it.dis }
    // echo("-- $filter | $a ?= $e")
    verifyEq(a, e)
  }

//////////////////////////////////////////////////////////////////////////
// Validate function
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testValidate()
  {
    ns := initNamespace(["ph", "hx.test.xeto"])

    // bare values
    verifyValidateFunc(Str<|validate(123, Number)|>, Str[,])
    verifyValidateFunc(Str<|validate("bad", Number)|>, ["null sys::invalidType"])

    // explicit spec; test ns mixes newSlot into ph::Site
    verifyValidateFunc(Str<|validate({id:@x, site, newSlot:"x"}, Site, {ignoreRefs})|>, Str[,])
    verifyValidateFunc(Str<|validate({id:@x}, Site)|>, [
      "site sys::missingSlot",
      "newSlot sys::missingSlot"])

    // spec derived from spec tag; missing tag fails fast
    verifyValidateFunc(Str<|validate({id:@x, spec:@ph::Site, site, newSlot:"x"}, null, {ignoreRefs})|>, Str[,])
    verifyValidateFunc(Str<|validate({foo})|>, ["null sys::missingSpecRef"])

    // batch over committed recs resolves ref targets thru folio
    site := addRec(["spec":Ref("ph::Site"), "site":m, "newSlot":"x"])
    ahu  := addRec(["spec":Ref("ph::Ahu"), "dis":"AHU", "ahu":m, "equip":m, "siteRef":site.id])
    bad  := addRec(["spec":Ref("ph::Ahu"), "dis":"Bad", "equip":m, "siteRef":site.id])
    grid := (Grid)eval("readAll(site or equip).validate")
    verifyEq(grid.meta->numErrs, Number(1))
    verifyEq(grid.size, 1)
    verifyEq(grid[0]->subject, bad.id)
    verifyEq(grid[0]->slot, "ahu")
    verifyEq(grid[0]->rule, Ref("sys::missingSlot"))

    // explicit spec over multiple recs
    grid = (Grid)eval("readAll(equip).validate(Ahu, {ignoreRefs})")
    verifyEq(grid.meta->numErrs, Number(1))
    verifyEq(grid.size, 1)
    verifyEq(grid[0]->subject, bad.id)
    verifyEq(grid[0]->slot, "ahu")
  }

  @HxTestProj
  Void testValidateRules()
  {
    initNamespace(["ph", "hx.test.xeto"])
    grid := (Grid)makeContext.eval("validateRules()")

    // every rule is reported with its on targets resolved
    grid.each |r|
    {
      verify(((List)r->on).size > 0, r->rule.toStr)
      verify(r->level == "err" || r->level == "warn", r->rule.toStr)
    }

    // levels are reported; ph has the first warn level rule
    verifyEq(grid.find |r| { r->rule == Ref("ph::pointMissingTz") }?->level, "warn")

    // a lib rule bound by name reports its impl; one declared without
    // a class reports null so tooling can see it never runs
    verifyEq(grid.find |r| { r->rule == Ref("hx.test.xeto::testCodePrefix") }->impl,
      "testXeto::ValidateTestCodePrefix")

    // a func rule names its func, not the generic wrapper class
    verifyEq(grid.find |r| { r->rule == Ref("hx.test.xeto::testFuncMinMax") }->impl,
      "hx.test.xeto::testValidateMinMax")
    verifyEq(grid.find |r| { r->rule == Ref("hx.test.xeto::testUnbound") }["impl"], null)

    row := grid.find |r| { r->rule == Ref("sys::overMaxVal") }
    verifyEq(row->on, Ref[Ref("sys::Number")])
    verifyEq(row->unless, Ref[Ref("sys::maxValUnit")])
    verifyEq(row->msg, "Number \$val > maxVal \$maxVal")
    verifyEq(row->impl, "xetom::ValidateOverMaxVal")

    // rules span several unrelated types when the check does
    verifyEq(grid.find |r| { r->rule == Ref("sys::unresolvedRef") }->on,
      Ref[Ref("sys::Ref"), Ref("sys::MultiRef")])

    // rows are in engine order: a rule follows every rule its unless names
    grid.each |r, i|
    {
      ((List)r->unless).each |u|
      {
        ui := grid.findIndex |x| { x->rule == u }
        if (ui != null) verify(ui < i, "$u must order before " + r->rule)
      }
    }
  }

  Void verifyValidateFunc(Str expr, Str[] expect)
  {
    grid := (Grid)makeContext.eval(expr)
    // echo; echo("-- $expr"); grid.dump
    actual := Str[,]
    grid.each |r| { actual.add((r["slot"] ?: "null").toStr + " " + r->rule.toStr) }
    verifyEq(actual.sort, expect.dup.sort)
    verifyEq(grid.meta->numErrs, Number(grid.size))
  }

//////////////////////////////////////////////////////////////////////////
// Query
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testQuery()
  {
    ns := initNamespace(["ph"])

    site := addRec(["id":Ref("site"), "spec":Ref("ph::Site"), "site":m])

    ahu       := addRec(["id":Ref("ahu"),   "dis":"AHU", "spec":Ref("ph::Ahu"), "ahu":m, "equip":m, "siteRef":site.id])
      mode    := addRec(["id":Ref("mode"),  "dis":"Mode",             "spec":Ref("ph::Point"), "hvacMode":m, "kind":"Str","point":m, "equipRef":ahu.id, "siteRef":site.id])
      dduct   := addRec(["id":Ref("dduct"), "dis":"Discharge Duct",   "spec":Ref("ph::Equip"), "discharge":m, "duct":m, "equip":m, "equipRef":ahu.id, "siteRef":site.id])
        dtemp := addRec(["id":Ref("dtemp"), "dis":"Discharge Temp",   "spec":Ref("ph::Point"), "discharge":m, "temp":m, "kind":"Number", "point":m, "equipRef":dduct.id, "siteRef":site.id])
        dflow := addRec(["id":Ref("dflow"), "dis":"Discharge Flow",   "spec":Ref("ph::Point"), "discharge":m, "flow":m, "kind":"Number", "point":m, "equipRef":dduct.id, "siteRef":site.id])
        dfan  := addRec(["id":Ref("dfan"),  "dis":"Discharge Fan",    "spec":Ref("ph::Equip"), "discharge":m, "fan":m, "equip":m, "equipRef":dduct.id, "siteRef":site.id])
         drun := addRec(["id":Ref("drun"),  "dis":"Discharge Fan Run","spec":Ref("ph::Point"), "discharge":m, "fan":m, "run":m, "kind":"Bool", "point":m, "equipRef":dfan.id, "siteRef":site.id])

    // Point.equips
    verifyQuery(mode,  "ph::Point.equips", [ahu])
    verifyQuery(dtemp, "ph::Point.equips", [ahu, dduct])
    verifyQuery(drun,  "ph::Point.equips", [ahu, dduct, dfan])

    // Equip.points
    verifyQuery(dfan,  "ph::Equip.points", [drun])
    verifyQuery(dduct, "ph::Equip.points", [dtemp, dflow, drun])
    verifyQuery(ahu,   "ph::Equip.points", [mode, dtemp, dflow, drun])

    // query with no matches
    verifyEq(eval("""query($drun.id.toCode, spec("ph::Equip.points"), false)"""), null)
    verifyEvalErr("""query($drun.id.toCode, spec("ph::Equip.points"))""", UnknownRecErr#)
    verifyEvalErr("""query($drun.id.toCode, spec("ph::Equip.points"), true)""", UnknownRecErr#)

    // compile some types with query constraints
    lib := ns.compileTempLib(
      Str<|pragma: Lib < version: 0.0.0, depends: { { lib:"sys" }, { lib:"ph" } } >
           Ahu1: ph::Equip {
             points: {
               temp: Point {discharge, temp}
               flow: Point {discharge, flow}
               fan:  Point {fan, run}
             }
           }
           |>)
     ahu1 := lib.type("Ahu1")

     // verify queryNamed
     verifyQueryNamed(ahu, ahu1.slot("points"), ["temp":dtemp, "flow":dflow, "fan":drun])
  }

  @HxTestProj
  Void testQueryMultiRef()
  {
    ns := initNamespace(["ph", "hx.test.xeto"])

    site := addRec(["id":Ref("site"), "spec":Ref("ph::Site"), "site":m])

    // systems; sysC refs both sysA and sysB via Ref[] list
    sysA := addRec(["id":Ref("sysA"), "dis":"Sys-A", "spec":Ref("hx.test.xeto::SystemWithEquips"), "system":m, "siteRef":site.id])
    sysB := addRec(["id":Ref("sysB"), "dis":"Sys-B", "spec":Ref("hx.test.xeto::SystemWithEquips"), "system":m, "siteRef":site.id])
    sysC := addRec(["id":Ref("sysC"), "dis":"Sys-C", "spec":Ref("hx.test.xeto::SystemWithEquips"), "system":m, "siteRef":site.id, "systemRef":[sysA.id, sysB.id]])

    // equips with systemRef as single Ref, list of one, list of two, and multi-hop thru sysC
    eqA  := addRec(["id":Ref("eqA"),  "dis":"Eq-A",  "spec":Ref("hx.test.xeto::EquipWithSystems"), "equip":m, "siteRef":site.id, "systemRef":sysA.id])
    eqB  := addRec(["id":Ref("eqB"),  "dis":"Eq-B",  "spec":Ref("hx.test.xeto::EquipWithSystems"), "equip":m, "siteRef":site.id, "systemRef":[sysB.id]])
    eqAB := addRec(["id":Ref("eqAB"), "dis":"Eq-AB", "spec":Ref("hx.test.xeto::EquipWithSystems"), "equip":m, "siteRef":site.id, "systemRef":[sysA.id, sysB.id]])
    eqC  := addRec(["id":Ref("eqC"),  "dis":"Eq-C",  "spec":Ref("hx.test.xeto::EquipWithSystems"), "equip":m, "siteRef":site.id, "systemRef":sysC.id])

    // via query
    via := "hx.test.xeto::EquipWithSystems.systems"
    verifyQuery(eqA,  via, [sysA])
    verifyQuery(eqB,  via, [sysB])
    verifyQuery(eqAB, via, [sysA, sysB])
    verifyQuery(eqC,  via, [sysC, sysA, sysB])

    // inverse query
    inverse := "hx.test.xeto::SystemWithEquips.equips"
    verifyQuery(sysA, inverse, [eqA, eqAB, eqC])
    verifyQuery(sysB, inverse, [eqB, eqAB, eqC])
    verifyQuery(sysC, inverse, [eqC])

    // add cyclic back edge sysA -> sysC (sysC already refs sysA)
    commit(sysA, ["systemRef":[sysC.id]])

    // via query with cycle
    verifyQuery(eqA,  via, [sysA, sysC, sysB])
    verifyQuery(eqB,  via, [sysB])
    verifyQuery(eqAB, via, [sysA, sysB, sysC])
    verifyQuery(eqC,  via, [sysC, sysA, sysB])

    // inverse query with cycle
    verifyQuery(sysA, inverse, [eqA, eqAB, eqC])
    verifyQuery(sysB, inverse, [eqA, eqB, eqAB, eqC])
    verifyQuery(sysC, inverse, [eqA, eqAB, eqC])
  }

  Void verifyQuery(Dict rec, Str query, Dict[] expect)
  {
    // no options
    expr := "queryAll($rec.id.toCode, spec($query.toCode))"
    // echo("-- $expr")
    Grid actual := eval(expr)
    // actual.dump
    origActual := actual
    x := actual.sortDis.mapToList { it.dis }.join(",")
    y := Etc.sortDictsByDis(expect).join(",") { it.dis }
    // echo("   $x ?= $y")
    verifyEq(x, y)

    // sort option
    expr = "queryAll($rec.id.toCode, spec($query.toCode), {sort})"
    actual = eval(expr)
    x = actual.mapToList { it.dis }.join(",")
    y = Etc.sortDictsByDis(expect).join(",") { it.dis }
    verifyEq(x, y)

    // limit  option
    expr = "queryAll($rec.id.toCode, spec($query.toCode), {limit:2})"
    actual = eval(expr)
    if (expect.size == 1)
    {
      verifyEq(actual.size, 1)
      verifyEq(y.contains(actual[0].dis), true)
    }
    else
    {
      verifyEq(actual.size, 2)
      verifyEq(y.contains(actual[0].dis), true)
      verifyEq(y.contains(actual[1].dis), true)
    }

    // query
    single := eval("query($rec.id.toCode, spec($query.toCode))")
    verifyDictEq(single, origActual.first)
  }

  Void verifyQueryNamed(Dict subject, Spec spec, Str:Dict expect)
  {
    cx := makeContext
    Dict actual := cx.evalToFunc("queryNamed").call(cx, [subject, spec])
    // echo("-- queryNamed:"); Etc.dictDump(actual)
    expect.each |e, name|
    {
      a := actual[name]
      if (a == null) fail("Missing $name")
      verifyDictEq(e, a)
    }
  }

}

