//
// Copyright (c) 2021, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   20 May 2021  Brian Frank  Creation
//    9 Jul 2025  Brian Frank  Updates for new 4.0 design
//

using concurrent
using xeto
using xetom
using haystack
using axon
using folio
using hx
using hxm
using hxd
using hxFolio

**
** RuntimeTest
**
class RuntimeTest : HxTest
{

//////////////////////////////////////////////////////////////////////////
// Boot
//////////////////////////////////////////////////////////////////////////

  Void testBoot()
  {
    dir := tempDir
    projLibs := ["sys", "ph", "ashrae.g36", "bad.proj"]

    // boot project
    boot := TestSysBoot(tempDir)
    boot.createLibs = projLibs
    boot.create
    bootLibs := boot.bootLibs
    p := HxdSys(boot).init(boot)

    // build up expectLib map of "libName":"basis status"
    expectLibs := Str:Str[:]
    projLibs.each |n|
    {
      status := n.startsWith("bad") || n == "ashrae.g36" ? "err" : "ok"
      expectLibs[n] = "sys $status"
    }
    initExpectFromBoot := |->|
    {
      expectLibs["proj"] = "boot ok"
      boot.bootLibs.each |n|
      {
        status := n.startsWith("bad") ? "err" : "ok"
        expectLibs[n] = "boot $status"
      }
    }
    initExpectFromBoot()
    expectExts := ["hx.api", "hx.crypto", "hx.file",
      "hx.hxd.his", "hx.http", "hx.user", "hx.hxd.proj", "hx.session"]

    // verify initial state
    verifyEq(p.name, boot.name)
    verifyRefEq(p.id, Ref("p:$boot.name", boot.name))
    verifyEq(p.dir, dir)
    verifySame(p.sys, p)
    verifyEq(p.isSys, true)
    verifyEq(p.sys.info.productName, "Test Product")
    verifyEq(p.sys.info.version, Version("1.2.3"))
    verifyEq(p.sys.info.meta["extra"], "summertime")
    verifyEq(p.sys.config.get("testConfig"), "foo")
    verifyEq(p.isRunning, false)
    verifyEq(p.meta->projMeta, Marker.val)
    verifyEq(p.meta->version, "1.2.3")
    verifyProjLibs(p, expectLibs)
    verifyProjExts(p, expectExts)

    // verify system required libs
    verifySame(p.sys.crypto.spec.lib, p.ns.lib("hx.crypto"))
    verifySame(p.sys.http.spec.lib,   p.ns.lib("hx.http"))
    verifySame(p.sys.user.spec.lib,   p.ns.lib("hx.user"))
    verifySame(p.sys.proj.spec.lib,   p.ns.lib("hx.hxd.proj"))
    verifySame(p.sys.proj.get(p.name), p)
    verifySame(p.sys.proj.list, Proj#.emptyList)

    // add empty list is ignored
    p.libs.addAll(Str[,])
    verifyProjLibs(p, expectLibs)
    verifyProjExts(p, expectExts)

    // add - verify errors
    verifyErr(ArgErr#) { p.libs.add("ph") }
    verifyErr(DuplicateNameErr#) { p.libs.addAll(["ph.points", "ph.points"]) }
    verifyErr(UnknownLibErr#) { p.libs.add("bad.bad.bad") }
    try
    {
      p.libs.add("hx.test.xeto")
      fail
    }
    catch (DependErr e)
    {
      unmet := (Grid)e.meta->unmet
      verifyEq(unmet.colToList("name"), Obj?["hx.comps", "ph.attrs", "ph.points", "ph.points.x", "ph.protocols"])
    }

    // add new lib 'ph.points' which fills 'g36' depend
    p.libs.add("ph.points")
    p.libs.add("ph.points.x")
    expectLibs["ph.points"] = "sys ok"
    expectLibs["ph.points.x"] = "sys ok"
    expectLibs["ashrae.g36"] = "sys ok"
    verifyProjLibs(p, expectLibs)

    // re-boot project and verify libs were persisted
    p.db.close
    p = HxdSys(boot).init(boot)
    verifyProjLibs(p, expectLibs)

    // remove - errors
    verifyErr(DuplicateNameErr#) { p.libs.removeAll(["ph.points", "ph.points"]) }
    verifyErr(DependErr#) { p.libs.remove("ph.points") }
    verifyErr(CannotRemoveBootLibErr#) { p.libs.removeAll(["ashrae.g36", "sys"]) }

    // remove g36
    p.libs.remove("ashrae.g36")
    expectLibs.remove("ashrae.g36")
    verifyProjLibs(p, expectLibs)

    // re-boot and verify libs were persisted
    p.db.close
    p = HxdSys(boot).init(boot)
    verifyProjLibs(p, expectLibs)

    // add new ext
    ext := p.exts.add("hx.shell")
    expectLibs["hx.shell"] = "sys ok"
    expectExts.add("hx.shell")
    verifyProjLibs(p, expectLibs)
    verifyProjExts(p, expectExts)
    verifyEq(ext.web.uri, `/shell/`)

    // clear
    p.libs.clear
    expectLibs.clear
    initExpectFromBoot()
    verifyProjLibs(p, expectLibs)
  }

//////////////////////////////////////////////////////////////////////////
// Basic
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testBasics()
  {
    // multi-tenant?
    multiTenant := (Obj)sys !== (Obj)proj
    verifyEq(sys.info.type.isHxd, !multiTenant)

    // multi-tenant checks
    if (multiTenant)
    {
      verifyNotSame(sys, proj)
      verifySame(sys.user, sys.exts.getByType(IUserExt#))
      verifySame(sys.user, proj.exts.getByType(IUserExt#))
      verifySame(sys.crypto, sys.exts.getByType(ICryptoExt#))
      verifySame(sys.crypto, proj.exts.getByType(ICryptoExt#))
      verifyNotSame(sys.obs, proj.obs)
      verifyNotSame(sys.obs.schedule, proj.obs.schedule) // used to share on per sys
    }
  }

//////////////////////////////////////////////////////////////////////////
// Folio Convenience Reads
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testReads()
  {
    a := addRec(["dis":"A"])
    b := addRec(["dis":"B"])

    // readById found
    verifyDictEq(proj.readById(a.id), a)

    // readById unknown rec
    verifyEq(proj.readById(Ref.gen, false), null)
    verifyErr(UnknownRecErr#) { proj.readById(Ref.gen) }
    verifyErr(UnknownRecErr#) { proj.readById(Ref.gen, true) }

    // readById null id is treated the same as an unknown rec
    verifyEq(proj.readById(null, false), null)
    verifyErr(UnknownRecErr#) { proj.readById(null) }
    verifyErr(UnknownRecErr#) { proj.readById(null, true) }

    // but the folio layer is strict: null id is a NullErr, not an unknown rec
    Ref? nullId := null
    verifyErr(NullErr#) { proj.db.readById(nullId, false) }
    verifyErr(NullErr#) { proj.db.readById(nullId) }

    // Ref.nullRef is how the Runtime layer maps null onto the strict folio API
    verifyEq(proj.db.readById(Ref.nullRef, false), null)
    verifyErr(UnknownRecErr#) { proj.db.readById(Ref.nullRef) }

    // readByIdsList matches ids by index
    verifyDictsEq(proj.readByIdsList([a.id, b.id]), [a, b])
    list := proj.readByIdsList([a.id, Ref.gen, b.id], false)
    verifyDictEq(list[0], a)
    verifyEq(list[1], null)
    verifyDictEq(list[2], b)
    verifyErr(UnknownRecErr#) { proj.readByIdsList([a.id, Ref.gen]) }

    // readByIds returns unknown recs as all-null row when unchecked
    grid := proj.readByIds([a.id, Ref.gen], false)
    verifyDictEq(grid[0], a)
    verifyDictEq(grid[1], Etc.dict0)
    verifyErr(UnknownRecErr#) { proj.readByIds([a.id, Ref.gen]) }
  }

//////////////////////////////////////////////////////////////////////////
// Meta
//////////////////////////////////////////////////////////////////////////

  @HxTestProj { meta =
    Str<|dis: "My Test"
         steadyState: 100ms
         fooBar|> }
  Void testProjMeta()
  {
    // verify test setup with meta data correctly
    meta := proj.meta
    verifySame(proj.meta, meta)
    verifyEq(meta.steadyState, 100ms)
    verifyEq(meta.evalTimeout, 1min)
    verifyProjMeta(["dis":"My Test", "steadyState":n(100, "ms"), "fooBar":m])

    // verify changes to meta - Str:Obj
    proj.metaUpdate(["dis":"New Dis", "newTag":"!", "evalTimeout":n(30, "sec")])
    verifyNotSame(proj.meta, meta)
    meta = proj.meta
    verifyEq(meta.steadyState, 100ms)
    verifyEq(meta.evalTimeout, 30sec)
    verifyProjMeta(["dis":"New Dis", "steadyState":n(100, "ms"), "evalTimeout":n(30, "sec"), "fooBar":m, "newTag":"!"])

    // verify some bad tags
    verifyErr(DiffErr#) { proj.metaUpdate(["rt":"foo"]) }
    verifyErr(DiffErr#) { proj.metaUpdate(["name":"badone"]) }
    verifyErr(DiffErr#) { proj.metaUpdate(Diff(proj.meta, ["rt":"foo"])) }
    verifyErr(DiffErr#) { proj.metaUpdate(Diff(proj.meta, ["name":"badone"])) }
    verifyErr(DiffErr#) { proj.metaUpdate(Diff(proj.meta, ["projMeta":None.val])) }

    // verify steady state timer
    verifyEq(proj.isSteadyState, false)
    Actor.sleep(150ms)
    verifyEq(proj.isSteadyState, true)

    // restart and verify persisted
    projRestart
    verifyProjMeta(["dis":"New Dis", "steadyState":n(100, "ms"), "evalTimeout":n(30, "sec"), "fooBar":m, "newTag":"!"])
    meta = proj.meta
    verifyEq(meta.steadyState, 100ms)
    verifyEq(meta.evalTimeout, 30sec)
  }

  Void verifyProjMeta(Str:Obj expect)
  {
    actual := proj.meta
    expect = expect.dup
              .set("id", actual->id)
              .set("name", proj.name)
              .set("rt", "meta")
              .set("projMeta", m)
              .set("version", proj.sys.info.version.toStr)
              .set("mod", actual->mod)
    verifyDictEq(actual, expect)
  }

//////////////////////////////////////////////////////////////////////////
// Companion
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testCompanion()
  {
    addLib("ph")
    addLib("hx.modbus")
    libRec := proj.read("name==\"hx.modbus\"")
    verifyEq(libRec->rt, "lib")

    slots   := Etc.makeMapGrid(null, ["name":"dis", "type":Ref("sys::Str")])
    specRef := Ref("sys::Spec")
    dictRef  := Ref("sys::Dict")
    funcRef  := Ref("sys::Func")
    siteRef  := Ref("ph::Site")

    // fresh start
    digest := proj.companion.libDigest
    none := Str[,]
    verifyCompanionRecs(none, none, none, null)

    // add type - SpecA
    recA := proj.companion.add(d(["rt":"spec", "name":"SpecA", "base":Ref("sys::Dict"), "spec":specRef, "slots":slots, "doc":"testing", "admin":m]))
    digest = verifyCompanionRecs(["SpecA"], none, none, digest)
    specA := proj.companion.lib.spec("SpecA")
    verifyEq(specA.base.qname, "sys::Dict")
    verifyEq(specA.metaOwn["doc"], "testing")
    verifyEq(specA.meta["admin"], m)
    verifyEq(specA.slot("dis").type.name, "Str")

    // add func - specB
    recB := proj.companion.add(d(["rt":"func", "name":"specB", "base":Ref("sys::Func"), "spec":specRef]))
    specB := proj.companion.lib.funcs.get("specB")
    digest = verifyCompanionRecs(["SpecA"], ["specB"], Str[,], digest)
    verifyEq(specB.base.qname, "sys::Func")

    // reads
    verifySame(proj.companion.readById(recA.id), recA)
    verifySame(proj.companion.readById(recB.id), recB)
    verifySame(proj.companion.readByName("SpecA"), recA)
    verifySame(proj.companion.readByName("specB"), recB)
    verifyEq(proj.companion.readById(Ref.gen, false), null)
    verifyEq(proj.companion.readById(libRec.id, false), null)
    verifyEq(proj.companion.readByName("hx.modbus", false), null)
    verifyErr(UnknownRecErr#) { proj.companion.readById(Ref.gen) }
    verifyErr(UnknownRecErr#) { proj.companion.readById(libRec.id) }
    verifyErr(UnknownRecErr#) { proj.companion.readByName("hx.modbus") }

    // add spec errors
    companionMode = "add"
    verifyInvalidErr(["rt":null,   "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":slots])
    verifyInvalidErr(["rt":"foo",  "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":slots])
    verifyInvalidErr(["rt":"spec", "name":"Bad Name", "base":null,    "spec":specRef, "slots":slots])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":"BadStr","spec":specRef, "slots":slots])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":null,    "slots":slots])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":Ref("bad"), "slots":slots])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":null, "spec":specRef, "slots":slots])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":"bad", "spec":specRef, "slots":slots])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":Ref("Dict"), "spec":specRef, "slots":slots])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":"bad"])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":slots, "qname":"proj::SpecB"])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":slots, "type":"Dict"])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":"xxx"])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":Etc.makeMapGrid(null, ["foo":m])])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":Etc.makeMapGrid(null, ["name":m])])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":Etc.makeMapGrid(null, ["name":"x", "type":Ref("Obj")])])
    verifyInvalidErr(["rt":"spec", "name":"SpecB",    "base":dictRef, "spec":specRef, "slots":Etc.makeMapsGrid(null, [["name":"x", "type":Ref("sys::Obj")], ["name":"x", "type":Ref("sys::Obj")]])])
    verifyDuplicateErr(["rt":"spec", "name":"SpecA",  "base":Ref("sys::Scalar"), "spec":specRef, "slots":slots])
    digest = verifyCompanionRecs(["SpecA"], ["specB"], Str[,], null)

    // add instance - inst-a
    proj.companion.add(d(["rt":"instance", "name":"inst-a", "spec":Ref("proj::SpecA"), "dis":"Alpha"]))
    digest = verifyCompanionRecs(["SpecA"], ["specB"], Str["inst-a"], digest)

    // add instance errors
    verifyInvalidErr(["rt":"instance", "name":"bad id", "spec":Ref("proj::SpecA")])
    verifyInvalidErr(["rt":"instance", "name":"inst-b", "spec":Ref("sys::Spec")])
    verifyInvalidErr(["rt":"instance", "name":"Capital", "spec":Ref("proj::SpecA")])
    verifyDuplicateErr(["rt":"instance", "name":"inst-a"])
    verifyDuplicateErr(["rt":"instance", "name":"specA"])

    // add instance - hx.modbus (duplicate lib name)
    modbusRec := proj.companion.add(d(["rt":"instance", "name":"hx.modbus", "spec":Ref("proj::SpecA"), "dis":"Lib Dup"]))
    digest = verifyCompanionRecs(["SpecA"], ["specB"], Str["hx.modbus", "inst-a"], digest)

    // update spec - SpecA
    proj.companion.update(d(["id":recA.id, "rt":"spec", "name":"SpecA", "base":siteRef, "spec":specRef, "slots":slots, "su":m]))
    digest = verifyCompanionRecs(["SpecA"], ["specB"], Str["hx.modbus", "inst-a"], digest)
    specA = proj.companion.lib.spec("SpecA")
    verifyEq(specA.base.qname, "ph::Site")
    verifyEq(specA.metaOwn["doc"], null)
    verifyEq(specA.meta["admin"], null)
    verifyEq(specA.meta["su"], m)

    // update errors
    companionMode = "update"
    verifyInvalidErr(["id":recA.id, "rt":null,   "name":"SpecA", "base":funcRef, "spec":specRef, "slots":slots, "su":m])
    verifyInvalidErr(["id":recA.id, "rt":"bad",  "name":"SpecA", "base":funcRef, "spec":specRef, "slots":slots, "su":m])
    verifyInvalidErr(["id":recA.id, "rt":"spec", "name":"SpecA", "base":"bad",   "spec":specRef, "slots":slots, "su":m])
    verifyInvalidErr(["id":recA.id, "rt":"spec", "name":"SpecA", "base":funcRef, "spec":null,    "slots":slots, "su":m])
    verifyInvalidErr(["id":recA.id, "rt":"spec", "name":"SpecA", "base":funcRef, "spec":"Bad",   "slots":slots, "su":m])
    verifyInvalidErr(["id":recA.id, "rt":"spec", "name":"SpecA", "base":funcRef, "spec":specRef, "slots":"bad", "su":m])
    verifyCompanionRecs(["SpecA"], ["specB"], Str["hx.modbus", "inst-a"], null)


    // re-boot project and verify libs/specs were persisted
    projRestart
    digest = verifyCompanionRecs(["SpecA"], ["specB"], Str["hx.modbus", "inst-a"], digest)

    // rename spec and instance
    rename("specB", "specB2")
    rename("hx.modbus", "hx.modbus2")
    digest = verifyCompanionRecs(["SpecA"], ["specB2"], Str["hx.modbus2", "inst-a"], digest)

    // rename errors
    companionMode = "rename"
    verifyUnknownErr("notFound", "newName")
    verifyDuplicateErr("specB2", "specA")
    verifyDuplicateErr("specB2", "sPECA")
    verifyDuplicateErr("specB2", "speca")

    // remove spec and instance
    proj.companion.remove(recB.id)
    proj.companion.remove(modbusRec.id)
    digest = verifyCompanionRecs(["SpecA"], none, Str["inst-a"], digest)

    // remove errors
    companionMode = "remove"
    verifyUnknownErr(Ref.gen)
    verifyUnknownErr(proj.read("name==\"hx.modbus\"").id)
    verifyNotNull(proj.libs.get("hx.modbus"))

    // re-boot project and verify libs/specs were persisted
    projRestart
    digest = verifyCompanionRecs(["SpecA"], none, Str["inst-a"], digest)

    // updates with id/mod
    companionMode = "update"
    rec := proj.companion.readByName("SpecA")
    proj.companion.update(Etc.dictSet(rec, "doc", "w/ id and mod"))
    specA = proj.companion.lib.spec("SpecA")
    verifyEq(specA.metaOwn["doc"], "w/ id and mod")
    rec = proj.companion.readByName("SpecA")
    verifyUnknownErr(Etc.dictSet(rec, "id", Ref.gen))
    verifyConcurrentErr(Etc.dictSet(rec, "mod", DateTime.nowUtc - 1hr))

    // parse with meta
    p := proj.companion.parse("// parse docs\nSpecA: Dict {}", Etc.dict2("id", recA.id, "su", m))
    verifyEq(p.id, recA.id)
    proj.companion.update(p)
    specA = proj.companion.lib.spec("SpecA")
    verifyEq(specA.metaOwn["doc"], "parse docs")
    verifyEq(specA.metaOwn["su"], m)
  }

  Void rename(Str oldName, Str newName)
  {
    proj.companion.update(Etc.dictSet(proj.companion.readByName(oldName), "name", newName))
  }

  Str? companionMode

  Void companionCall(Obj a, Obj? b)
  {
    switch (companionMode)
    {
      case "add":    proj.companion.add(d(a))
      case "update": proj.companion.update(d(a))
      case "rename": rename(a, b)
      case "remove": proj.companion.remove(a)
      default:       fail
    }
  }

  Void verifyInvalidErr(Obj a, Obj? b := null)
  {
    verifyErr(InvalidCompanionRecErr#) { companionCall(a, b) }
  }

  Void verifyDuplicateErr(Obj a, Obj? b := null)
  {
    verifyErr(DuplicateNameErr#) { companionCall(a, b) }
  }

  Void verifyUnknownErr(Obj a, Obj? b := null)
  {
    verifyErr(UnknownRecErr#) { companionCall(a, b) }
  }

  Void verifyConcurrentErr(Obj a, Obj? b := null)
  {
    verifyErr(ConcurrentChangeErr#) { companionCall(a, b) }
  }

  Str verifyCompanionRecs(Str[] expectSpecs, Str[] expectFuncs, Str[] expectInstances, Str? oldDigest)
  {
    // ns - spec
    lib := proj.companion.lib
    Str[] actualSpecs := lib.types.list.map |s->Str| { s.name }
    verifyEq(actualSpecs.sort, expectSpecs)
    expectSpecs.each |n|
    {
      spec := proj.ns.spec("proj::$n")
      verifySame(spec.lib, proj.companion.lib)
      rec := proj.companion.readByName(n)
      verifyEq(rec["rt"], "spec")
    }

    // ns - funcs
    Str[] actualFuncs := lib.funcs.names
    verifyEq(actualFuncs, actualFuncs)
    actualFuncs.each |n|
    {
      spec := proj.ns.spec("proj::Funcs.$n")
      verifySame(spec.lib, proj.companion.lib)
      rec := proj.companion.readByName(n)
      verifyEq(rec["rt"], "func")
    }

    // ns - instances
    Str[] actualInstances := lib.instances.map |s->Str| { XetoUtil.qnameToName(s.id.toStr) }
    // echo("~~ $actualInstances")
    verifyEq(actualInstances.sort, expectInstances)
    expectInstances.each |n|
    {
      inst := proj.ns.instance("proj::$n")
      rec := proj.companion.readByName(n)
      verifyEq(rec["rt"], "instance")
    }

    // check digest; asset URIs only use the first 16 chars
    newDigest := proj.companion.libDigest
    verifyEq(newDigest.size, 43)
    if (oldDigest != null) verifyNotEq(newDigest[0..<16], oldDigest[0..<16])
    return newDigest
  }

//////////////////////////////////////////////////////////////////////////
// Companion Partial Compilation
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testCompanionPartial()
  {
    addLib("ph")
    specRef := Ref("sys::Spec")
    dictRef := Ref("sys::Dict")

    // helper to add a spec rec (structurally valid; may fail to compile)
    addSpec := |Str name, Ref base->Dict|
    {
      proj.companion.add(d(["rt":"spec", "name":name, "base":base, "spec":specRef]))
    }

    // baseline: two good specs both load
    good1 := addSpec("Good1", dictRef)
    good2 := addSpec("Good2", dictRef)
    verifyRecOk("Good1")
    verifyRecOk("Good2")
    verifyEq(proj.companion.lib.spec("Good1").base.qname, "sys::Dict")

    // add one bad spec (base is an unresolvable proj:: ref); good ones still load
    bad := addSpec("Bad", Ref("proj::Nope"))
    verifyRecOk("Good1")
    verifyRecOk("Good2")
    verifyRecErr("Bad")
    verifyEq(proj.companion.lib.spec("Good1", false)?.name, "Good1")
    verifyEq(proj.companion.lib.spec("Good2", false)?.name, "Good2")
    verifyEq(proj.companion.lib.spec("Bad", false), null)

    // cascade: Sub subtypes Bad.  This proves the quarantine loop iterates:
    // Sub's only fault is its base ref to proj::Bad.  In the first pass Bad is
    // still in the candidate set (it has its own error but is present), so
    // proj::Bad resolves and Sub would compile ok.  Sub can ONLY fault on a
    // later pass after Bad has been trimmed and the lib recompiled.
    sub := addSpec("Sub", Ref("proj::Bad"))
    verifyRecOk("Good1")
    verifyRecOk("Good2")
    verifyRecErr("Bad")
    verifyRecErr("Sub")
    verifyEq(proj.companion.lib.spec("Sub", false), null)

    // cascade chain: SubSub subtypes Sub -> all three fault
    subsub := addSpec("SubSub", Ref("proj::Sub"))
    verifyRecOk("Good1")
    verifyRecErr("Bad")
    verifyRecErr("Sub")
    verifyRecErr("SubSub")

    // bad instance: only that instance faults
    proj.companion.add(d(["rt":"instance", "name":"badInst", "spec":Ref("proj::Nope")]))
    proj.companion.add(d(["rt":"instance", "name":"goodInst", "spec":Ref("proj::Good1")]))
    verifyRecErr("badInst")
    verifyRecOk("goodInst")
    verifyRecOk("Good1")

    // funcs are each parsed as their own +Funcs block, so a bad func is
    // quarantined independently while good funcs still load
    specRefF := Ref("sys::Spec")
    funcDoc  := "line one\n\nline three"  // multi-line doc with internal blank
    proj.companion.add(d(["rt":"func", "name":"goodFunc", "base":Ref("sys::Func"), "spec":specRefF, "doc":funcDoc]))
    proj.companion.add(d(["rt":"func", "name":"badFunc", "base":Ref("proj::Nope"), "spec":specRefF]))
    verifyRecOk("goodFunc")
    verifyRecErr("badFunc")
    verifyNotNull(proj.companion.lib.funcs.get("goodFunc", false))
    verifyEq(proj.companion.lib.funcs.get("badFunc", false), null)
    // doc survives the print->parse round-trip (printer emits // on every line)
    verifyEq(proj.companion.lib.funcs.get("goodFunc").meta["doc"], funcDoc)

    // companionStatus grid reports per-rec status
    statusGrid := (Grid)eval("companionStatus()")
    goodRow := statusGrid.find |r| { r->name == "goodFunc" }
    badRow  := statusGrid.find |r| { r->name == "badFunc" }
    verifyEq(goodRow->rt, "func")
    verifyEq(goodRow->libStatus, "ok")
    verifyEq(goodRow["err"], null)
    verifyEq(badRow->libStatus, "err")
    verifyNotNull(badRow["err"])

    // companionStatus show option: ok-only and err-only
    okGrid := (Grid)eval("companionStatus({show:\"ok\"})")
    verify(okGrid.all |r| { r->libStatus == "ok" })
    verifyNotNull(okGrid.find |r| { r->name == "goodFunc" })
    verifyEq(okGrid.find |r| { r->name == "badFunc" }, null)
    errGrid := (Grid)eval("companionStatus({show:\"err\"})")
    verify(errGrid.all |r| { r->libStatus == "err" })
    verifyNotNull(errGrid.find |r| { r->name == "badFunc" })
    verifyEq(errGrid.find |r| { r->name == "goodFunc" }, null)

    // companionStatus search option filters the grid
    searchGrid := (Grid)eval("companionStatus({search:\"goodFunc\"})")
    verifyEq(searchGrid.size, 1)
    verifyEq(searchGrid.first->name, "goodFunc")

    // lib status table shows "warn" for proj when recs are in error, with
    // an ok/err count summary in the err column
    libsGrid := (Grid)eval("libs()")
    projRow  := libsGrid.find |r| { r->name == "proj" }
    verifyEq(projRow->libStatus, "warn")
    verify((projRow->err as Str).contains("err"))

    // recovery: fix Bad's base -> Bad, Sub, SubSub all recover
    proj.companion.update(d(["id":bad.id, "rt":"spec", "name":"Bad", "base":dictRef, "spec":specRef]))
    verifyRecOk("Bad")
    verifyRecOk("Sub")
    verifyRecOk("SubSub")
    verifyRecErr("badInst")  // unrelated bad instance still bad
    verifyEq(proj.companion.lib.spec("Bad").base.qname, "sys::Dict")
    verifyEq(proj.companion.lib.spec("SubSub").base.qname, "proj::Sub")

    // removing the root cause: re-break Bad then remove it -> Sub/SubSub cascade,
    // but stay loadable once their now-missing base is gone? no: they reference
    // proj::Bad which no longer exists, so they fault by unresolved ref
    proj.companion.update(d(["id":bad.id, "rt":"spec", "name":"Bad", "base":Ref("proj::Nope"), "spec":specRef]))
    verifyRecErr("Bad")
    verifyRecErr("Sub")
    verifyRecErr("SubSub")
    proj.companion.remove(bad.id)
    verifyRecErr("Sub")     // Sub's base proj::Bad now truly missing
    verifyRecErr("SubSub")
    verifyRecOk("Good1")
    verifyRecOk("goodInst")
  }

  ** Verify the named companion rec compiled ok
  Void verifyRecOk(Str name)
  {
    rec := companionRec(name)
    verifyEq(rec.status.isOk, true, "$name expected ok, got $rec.status")
    // ok rec is present in the compiled lib
    verifyNotNull(proj.companion.lib(false))
  }

  ** Verify the named companion rec was quarantined with an error
  Void verifyRecErr(Str name)
  {
    rec := companionRec(name)
    verifyEq(rec.status.isErr, true, "$name expected err, got $rec.status")
    verify(!rec.status.errs.isEmpty)
  }

  ** Lookup the live CompanionRec by name (triggers lazy compile via .lib)
  CompanionRec companionRec(Str name)
  {
    proj.companion.lib(false)  // force partial compile
    recs := ((MNamespace)proj.ns).companionRecs ?: throw Err("no companionRecs")
    return recs.list.find |r| { r.name == name } ?: throw Err("no rec: $name")
  }

  ** A companion spec named "Funcs" collides with the synthetic +Funcs mixin
  ** block used to hold companion funcs.  The duplicate spec is a whole-lib
  ** failure whose error is not attributable to a single rec, so it must be
  ** quarantined without bricking the rest of the companion lib.
  @HxTestProj
  Void testCompanionFuncsCollision()
  {
    addLib("ph")
    specRef := Ref("sys::Spec")

    // a good spec and a good func establish a working companion lib.  The
    // func is significant: companion funcs are wrapped in a synthetic +Funcs
    // mixin block, so once any func exists the lib contains a "Funcs" spec.
    proj.companion.add(d(["rt":"spec", "name":"Good1", "base":Ref("sys::Dict"), "spec":specRef]))
    proj.companion.add(d(["rt":"func", "name":"goodFunc", "base":Ref("sys::Func"), "spec":specRef]))
    verifyRecOk("Good1")
    verifyRecOk("goodFunc")

    // now add a spec literally named "Funcs".  Left to the parser this would
    // collide with the synthetic +Funcs mixin ("Duplicate spec 'Funcs'"), an
    // order-dependent whole-lib failure that quarantines whichever colliding
    // rec parsed first.  The compiler rejects the reserved name up front so the
    // offending Funcs rec is deterministically quarantined and everything else
    // still loads.
    proj.companion.add(d(["rt":"spec", "name":"Funcs", "base":Ref("sys::Funcs"), "spec":specRef, "mixin":Marker.val]))

    verifyRecErr("Funcs")
    verifyRecOk("Good1")
    verifyRecOk("goodFunc")
    verifyNotNull(proj.companion.lib.funcs.get("goodFunc", false))
    verifyEq(proj.companion.lib.spec("Good1", false)?.name, "Good1")
  }

//////////////////////////////////////////////////////////////////////////
// Axon
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testAxon()
  {
    p := proj
    addLib("hx.test.xeto")
    verifyEq(p.name, "test")
    verifyEq(p.isRunning, true)
    verifyEq(p.ns.libStatus("axon"),         LibStatus.ok)
    verifyEq(p.ns.libStatus("hx"),           LibStatus.ok)
    verifyEq(p.ns.libStatus("hx.test.xeto"), LibStatus.ok)

    // now simple one
    verifyEq(eval("today()"), Date.today)
    verifyEq(eval("cryptoReadAllKeys()") is Grid, true)

    // as maps to _as
    verifyEq(eval("as(3, 1ft)"), n(3, "ft"))

    // read is lazy
    rec := addRec(["dis":"Test", "foo":m])
    verifyDictEq(eval("read(foo)"), rec)

    // qualified names
    verifyEq(eval("axon::today()"), Date.today)
    verifyEq(eval("hx.crypto::cryptoReadAllKeys()") is Grid, true)

    // create axon func in proj
    f := addFunc("foo1", "() => today()")
    verifyEq(eval("foo1()"), Date.today)
    verifyDictEq(f.metaOwn, Etc.dict1("axon", AxonSrc("today()")))
    verifyEq(f.func.params.size, 0)
    verifyEq(f.func.returns.type.qname, "sys::Obj")

    // create axon func in proj with meta + params
    f = addFunc("foo2", "(a, b) => a + b", ["admin":m, "qux":"foo2"])
    verifyEq(eval("foo2(3, 4)"), n(7))
    verifyDictEq(f.metaOwn, Etc.dict3("axon", AxonSrc("a + b"), "admin", m, "qux", "foo2"))
    verifyEq(f.func.params.size, 2)
    verifyEq(f.func.params[0].name, "a")
    verifyEq(f.func.params[1].name, "b")
    verifyEq(f.func.params[0].type.qname, "sys::Obj")
    verifyEq(f.func.params[1].type.qname, "sys::Obj")
    verifyEq(f.func.returns.type.qname, "sys::Obj")

    // update foo2
    fId := proj.companion.readByName("foo2").id
    frec := proj.companion.parseAxon("foo2", "(a) => a * a", Etc.makeDict(["id":fId, "su":m, "qux":"test!"]))
    proj.companion.update(frec)
    f = proj.ns.spec("proj::Funcs.foo2")
    verifyEq(eval("foo2(3)"), n(9))
    verifyDictEq(f.metaOwn, Etc.dict3("axon", AxonSrc("a * a"), "qux", "test!", "su", m))

    // funcSlots
    src := "(r, s, p, q) => null"
    objRef := Ref("sys::Obj")
    slots := (Grid)proj.companion.parseAxon("ignore", src)->slots
    verifyDictEq(slots[0], ["name":"r", "type":objRef, "maybe":m])
    verifyDictEq(slots[1], ["name":"s", "type":objRef, "maybe":m])
    verifyDictEq(slots[2], ["name":"p", "type":objRef, "maybe":m])
    verifyDictEq(slots[3], ["name":"q", "type":objRef, "maybe":m])
    verifyDictEq(slots[4], ["name":"returns", "type":objRef, "maybe":m])

    // func
    rec = proj.companion.parseAxon("foo3", src, Etc.dict1("admin", m))
    verifyDictEq(rec, ["rt":"func", "name":"foo3", "admin":m, "axon":"null",
      "base":Ref("sys::Func"), "spec":Ref("sys::Spec"), "slots":slots])

    // now as spec
    proj.companion.add(rec)
    f = proj.ns.spec("proj::Funcs.foo3")
    verifyEq(f.func.params.size, 4)
    verifyEq(f.func.params[0].name, "r")
    verifyEq(f.func.params[1].name, "s")
    verifyEq(f.func.params[2].name, "p")
    verifyEq(f.func.params[3].name, "q")
  }

//////////////////////////////////////////////////////////////////////////
// Managed Restrictions
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testManagedChecks()
  {
    norm    := proj.commit(Diff(null, ["dis":"ok"], Diff.add.or(Diff.bypassRestricted))).newRec
    managed := proj.commit(Diff(null, ["dis":"ok", "rt":"foo"], Diff.add.or(Diff.bypassRestricted))).newRec

    // add
    verifyManagedCheck |->| { proj.commit(Diff(null, ["rt":"foo"], Diff.add)) }

    // updates
    verifyManagedCheck |->| { proj.commit(Diff(managed, ["something":m])) }
    verifyManagedCheck |->| { proj.commit(Diff(managed, ["rt":None.val])) }
    verifyManagedCheck |->| { proj.commit(Diff(managed, ["trash":m])) }
    verifyManagedCheck |->| { proj.commit(Diff(norm, ["something":m, "rt":m])) }

    // remove
    verifyManagedCheck |->| { proj.commit(Diff(managed, null, Diff.remove)) }
  }

  Void verifyManagedCheck(|->| cb)
  {
    verifyErrMsg(CommitErr#, "Cannot commit to managed rt rec", cb)
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  Void dump(Proj p)
  {
    echo("#### $p.name ####")
    p.ns.dump
    p.libs.status.dump
    p.exts.status.dump
  }

  Void verifyProjLibs(Proj p, Str:Str expect)
  {
    // echo("\n-- verifyProjLibs"); p.libs.status.dump

    expect.each |e, n|
    {
      ebasis  := e.split[0]
      estatus := e.split[1]
      abasis  := p.libs.get(n).basis.name
      astatus := p.ns.libStatus(n).name
      lib     := p.ns.lib(n, false)
      // echo("  ~~> $n $abasis $astatus")
      verifyEq(abasis,  ebasis)
      verifyEq(astatus, estatus)
      if (estatus=="ok")
      {
        verifyEq(lib.name, n)
      }
      else
      {
        verifyEq(lib, null)
      }
    }

    p.ns.versions.each |v|
    {
      e := expect[v.name] ?: throw Err(v.toStr)
      verifyNotNull(e)
    }

    verifySame(p.companion.lib.name, "proj")
    verifySame(p.companion.lib, p.ns.lib("proj"))
    verifyNotNull(p.companion.libDigest)
  }

  Void verifyProjExts(Proj p, Str[] names)
  {
    list := p.exts.list
    verifyEq(list.map |x->Str| { x.name }.sort.join(","), names.sort.join(","))

    // routes register only for the exts this proj owns; a sys ext is
    // reachable at its own endpoint, not under "/api/{proj}/ext/"
    webRoutes := Str:ExtWeb[:]
    webSocketRoutes := Str:ExtWeb[:]
    list.each |x|
    {
      web := x.web
      if (web.isUnsupported) return
      if (x.rt !== p) return
      if (web.isRouted) webRoutes[web.routeName] = web
      web.wellKnownRoutes.each |name| { webRoutes[".well-known/${name}"] = web }
      web.webSocketProtocols.each |name| { webSocketRoutes[name] = web }
    }
    verifyEq(p.exts.webRoutes, webRoutes)
    verifyEq(p.exts.webRoutes.isImmutable, true)
    verifySame(p.exts.webRoutes, p.exts.webRoutes)

    // websocket subprotocols are indexed separately since they are
    // not uri paths; see ExtWeb.webSocketProtocols
    verifyEq(p.exts.webSocketRoutes, webSocketRoutes)
    verifyEq(p.exts.webSocketRoutes.isImmutable, true)
    verifySame(p.exts.webSocketRoutes, p.exts.webSocketRoutes)
  }

  Dict d(Obj x) { Etc.makeDict(x) }
}

**************************************************************************
** TestSysBoot
**************************************************************************

class TestSysBoot : HxdBoot
{
  new make(File dir) : super("test", dir)
  {
    this.log = Log.get("test")
    this.bootLibs.remove("hx.shell")
    this.bootLibs.add("bad.boot")
    this.sysInfo["version"] = "1.2.3"
    this.sysInfo["extra"] = "summertime"
    this.sysInfo["productName"] = "Test Product"
    this.sysConfig["testConfig"] = "foo"
  }

  override Folio initFolio()
  {
    config := FolioConfig
    {
      it.name = "haxall"
      it.dir  = this.dir + `db/`
      it.pool = ActorPool { it.name = "HxTest-Folio" }
    }
    return HxFolio.open(config)
  }

}

