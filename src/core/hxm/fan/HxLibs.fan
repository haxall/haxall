//
// Copyright (c) 2021, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   20 May 2021  Brian Frank  Creation
//    9 Jul 2025  Brian Frank  Redesign from HxdRuntimeLibs
//

using concurrent
using crypto
using xeto
using haystack
using xetom
using xetoc
using folio
using hx
using hxUtil

**
** RuntimeLibs implementation
**
const class HxLibs : RuntimeLibs
{

//////////////////////////////////////////////////////////////////////////
// Construction
//////////////////////////////////////////////////////////////////////////

  new make(Runtime rt, HxBoot boot)
  {
    if (!rt.isSys && !boot.bootLibs.isEmpty)
      throw Err("Proj boot cannot specify boot libs")

    this.rt           = rt
    this.isSys        = rt.isSys
    this.myBasis      = isSys ? RuntimeLibBasis.sys : RuntimeLibBasis.proj
    this.env          = boot.xetoEnv
    this.log          = boot.log
    this.bootLibNames = boot.bootLibs
    if (rt.isProj) this.companionLib = HxLib.makeCompanion(boot.sysInfoVersion)
  }

  internal HxNamespace init()
  {
    doUpdate(HxLibUpdate { it.init = true })
  }

//////////////////////////////////////////////////////////////////////////
// Lookup
//////////////////////////////////////////////////////////////////////////

  const Runtime rt

  const Bool isSys

  const RuntimeLibBasis myBasis

  const Str[] bootLibNames  // always empty for proj

  const Log log

  const override XetoEnv env

  LocalRepo repo() { env.repo }

  Folio db() { rt.db }

  HxNamespace ns()
  {
    while (cleanCount.val < dirtyCount.val) update(HxLibUpdate {})
    return nsRef.val
  }

  override RuntimeLib[] list() { map.vals }

  override Bool has(Str name) { map.containsKey(name) }

  override RuntimeLib? get(Str name, Bool checked := true)
  {
    lib := map[name]
    if (lib != null) return lib
    if (checked) throw UnknownLibErr(name)
    return null
  }
  private Str:HxLib map() { mapRef.val }


  override RuntimeLibPack pack() { packRef.val }
  private const AtomicRef packRef := AtomicRef()

  Str? companionLibDigest() { companionLibDigestRef.val }
  private const AtomicRef companionLibDigestRef := AtomicRef()

  override RuntimeLib[] installed()
  {
    acc := this.map.dup
    env.repo.libs.each |v|
    {
      n := v.name
      if (acc[n] != null) return
      if (!HxLib.showInstalled(v)) return
      acc[n] = HxLib(v, RuntimeLibBasis.disabled)
    }
    return acc.vals
  }

//////////////////////////////////////////////////////////////////////////
// Debug
//////////////////////////////////////////////////////////////////////////

  override Grid status(Dict? opts := null)
  {
    if (opts == null) opts = Etc.dict0

    // use list or installed based on opts
    ns := this.ns
    libs := opts.has("installed") ? installed : this.list.dup

    // check sysOnly/projOnly
    show := (opts["show"] as Str)?.lower ?: ""
    if (opts.has("sysOnly") || show.contains("sys"))
    {
      libs = libs.findAll |x|
      {
        if (x.basis.isDisabled) return x.isSysOnly && !x.isBootOnly
        return !x.basis.isProj
      }
    }
    else if (opts.has("projOnly") || show.contains("proj"))
    {
      libs = libs.findAll |x|
      {
        if (x.basis.isDisabled) return !x.isSysOnly && !x.isBootOnly
        return x.basis.isProj
      }
    }

    // sort based basis, then name (but move proj to top)
    libs.sort |a, b|
    {
      if (a.basis != b.basis) return a.basis <=> b.basis
      return a.name <=> b.name
    }
    libs.moveTo(libs.find { it.name == "proj" }, 0)

    // build grid
    gb := GridBuilder()
    gb.setMeta(Etc.dict1("projName", rt.name))
    gb.addCol("name")
      .addCol("libBasis",  Etc.dict1("of", Ref("hx::LibBasis")))
      .addCol("libStatus", Etc.dict1("of", Ref("hx::LibStatus")))
      .addCol("sysOnly").addCol("version").addCol("doc").addCol("err")
      .addCol("depends", Etc.dict1("hidden", Marker.val))
      .addCol("file", Etc.dict1("hidden", Marker.val))

    // add rest of the rows
    libs.each |HxLib x|
    {
      n := x.name
      depends := x.ver.depends.join("\n")
      status := ns.libStatus(n, false)?.name ?: "disabled"
      err    := ns.libErr(n, false)?.toStr

      // companion lib reports per-rec status: warn if any rec in error, and
      // always summarize the ok/err rec counts in the err column
      if (n == XetoUtil.companionLibName)
      {
        recs := ns.companionRecs
        if (recs != null)
        {
          numErr := recs.numErrs
          numOk  := recs.list.size - numErr
          if (numErr > 0) status = "warn"
          err = numErr > 0 ? "$numOk ok, $numErr err" : "$numOk ok"
        }
      }

      gb.addRow([
        n,
        x.basis.name,
        status,
        Marker.fromBool(x.isSysOnly),
        x.ver.isNotFound ? null : x.ver.version.toStr,
        x.ver.doc,
        err,
        depends,
        x.ver.file(false)?.osPath,
      ])
    }
    grid := gb.toGrid

    search := opts["search"] as Str
    if (search != null) grid = grid.filter(Filter.search(search))

    return grid
  }

//////////////////////////////////////////////////////////////////////////
// Public Modification APIs
//////////////////////////////////////////////////////////////////////////

  override Void add(Str name)
  {
    addAll([name])
  }

  override Void addAll(Str[] names)
  {
    update(HxLibUpdate { it.adds = checkDupNames(names) })
  }

  override Void remove(Str name)
  {
    removeAll([name])
  }

  override Void removeAll(Str[] names)
  {
    update(HxLibUpdate { it.removes = checkDupNames(names) })
  }

  override Void clear()
  {
    toRemove := list.findAll { it.basis == myBasis }.map { it.name }
    removeAll(toRemove)
  }

  override Void refresh()
  {
    dirtyCount.increment
  }

  Void refreshSync()
  {
    refresh
    ns
  }

  override Void reload()
  {
    env.clearLibCache
    refresh
  }

  private Str[] checkDupNames(Str[] names)
  {
    map := Str:Str[:]
    names.each |n|
    {
      if (map[n] != null) throw DuplicateNameErr(n)
      else map[n] = n
    }
    return names
  }

  override Void addDepends(Str name, Bool self)
  {
    // solve depends we need to enable too
    depends := repo.resolveDepends([LibDepend(name)])
    names := depends.map |d->Str| { d.name }
    names = names.findAll |n| { !has(n) }
    if (!self) names.remove(name)
    addAll(names)
  }

//////////////////////////////////////////////////////////////////////////
// Update
//////////////////////////////////////////////////////////////////////////

  internal Void addExt(Str name, Dict? settings)
  {
    update(HxLibUpdate { it.adds = [name]; it.settings = settings })
  }

  private HxNamespace update(HxLibUpdate u)
  {
    lock.lock
    try
    {
      // a refresh pass is satisfied if the update we waited on published
      if (u.isRefresh && cleanCount.val >= dirtyCount.val) return nsRef.val
      return doUpdate(u)
    }
    finally
      lock.unlock
  }

  private HxNamespace doUpdate(HxLibUpdate u)
  {
    // capture dirty epoch before reading any state; a refresh flagged
    // while we compile keeps clean < dirty so the ns() loop recompiles
    epoch := dirtyCount.val

    // save old namespace for thunk reuse
    oldNs := nsRef.val as MNamespace

    // build list of all the libs that should be in my namespace
    acc := Str:HxLib[:]
    updateBootLibs(acc)
    updateSysLibs(acc)
    updateConfiguredLibs(acc)
    updateCompanionLib(acc)
    updateAdds(acc, u.adds)
    updateRemoves(acc, u.removes)
    companionRecs := updateCompanionRecs(oldNs)

    // report libs not found in repo once on init
    if (u.init) logNotFound(acc)

    // create namespace
    nsVers := acc.vals.map |x->LibVersion| { x.ver }
    nsOpts := Etc.dict2x("uncheckedDepends", Marker.val, "companionRecs", companionRecs)
    ns := HxNamespace(env, nsVers, nsOpts)

    // update in-memory lookup tables
    this.nsRef.val   = ns
    this.mapRef.val  = acc.toImmutable
    this.packRef.val = updatePack(ns, acc)
    this.companionLibDigestRef.val = "companion-${rt.name}-${Ref.gen.id}"
    this.cleanCount.val = epoch

    // if this is initialization, then we are done
    if (u.init) return ns

    // persist to folio database
    commit(u)

    // notify runtime
    this.rt.onNamespaceModified(ns)

    return ns
  }

  private Void updateBootLibs(Str:HxLib acc)
  {
    // add in boot libs (sys only)
    bootLibNames.each |n|
    {
      acc[n] = HxLib(updateVersion(n), RuntimeLibBasis.boot)
    }
  }

  private Void updateSysLibs(Str:HxLib acc)
  {
    // add in system libs if I am not a sys
    if (isSys) return
    rt.sys.libs.list.each |lib|
    {
      acc[lib.name] = lib
    }
  }

  private Void updateConfiguredLibs(Str:HxLib acc)
  {
    // add in my libs defined by folio recs
    readLibNames.each |n|
    {
      if (acc[n] != null) return
      acc[n] = HxLib(updateVersion(n), myBasis)
    }
  }

  private Void updateCompanionLib(Str:HxLib acc)
  {
    // add in special "proj" companion lib if I am a proj
    if (companionLib != null) acc[companionLib.name] = companionLib
  }

  private Void updateAdds(Str:HxLib acc, Str[]? names)
  {
    if (names == null || names.isEmpty) return

    names.each |name|
    {
      // check if already enabled
      dup := acc[name]
      if (dup != null) throw ArgErr("Lib already enabled: $name [$dup.basis]")

      // find latest version and add with my basis
      ver := repo.lib(name)

      // sys-only libs cannot be enabled directly on a proj
      if (!rt.isSys && HxLib.isLibVersionSysOnly(ver))
        throw ArgErr("Lib '$name' must be enabled from 'Sys Libs' view")

      acc[name] = HxLib(ver, myBasis)
    }

    // verify depends will be met (either from curent or what we are adding)
    unmet := Str:LibDepend[:]
    unmetFrom := Str:Str[:]
    names.each |name|
    {
      acc[name].ver.depends.each |d|
      {
        x := acc[d.name]
        if (x == null || !d.versions.contains(x.ver.version))
        {
          unmet[d.name] = d
          unmetFrom[d.name] = name
        }
      }
    }

    // raise exception that includes detailed info on unmet depends
    if (!unmet.isEmpty)
    {
      gb := GridBuilder().addCol("from").addCol("name").addCol("versions").addCol("err")
      unmetNames := unmet.keys.sort
      unmetNames.each |n|
      {
        from := unmetFrom[n]  // original lib with unmet dependency
        d := unmet[n]         // LibDepend with missing dependency

        // check that this depend can be met by current view
        err := null
        x := env.repo.lib(n, false)
        if (x == null) err = "Dependency '$n' is not installed"
        else if (!d.versions.contains(x.version)) err = "Dependency '$n' has unmet version constraints: $x.version != $d.versions"
        else if (!rt.isSys && HxLib.isLibVersionSysOnly(x)) err = "Dependency '$n' must be first enabled from 'Sys Libs' view"

        // add info about this unmet depend for UI views
        gb.addRow([from, n, d.versions.toStr, err])
      }
      throw DependErr("Cannot add, missing depends: " + unmetNames.join(", "), null, Etc.dict1("unmet", gb.toGrid))
    }
  }

  private Void updateRemoves(Str:HxLib acc, Str[]? names)
  {
    if (names == null || names.isEmpty) return

    removed := Str[,]
    names.each |name|
    {
      x := acc[name]

      // ignore names not found
      if (x == null) return

      // check basis
      if (x.basis != myBasis)
      {
        if (x.basis.isBoot) throw CannotRemoveBootLibErr("Cannot remove boot lib: $name")
        throw CannotRemoveSysLibErr("Proj cannot remove sys lib: $name")
      }

      // remove it
      acc.remove(name)
      removed.add(name)
    }

    // check we are not removing libs that are required for remaining libs;
    // only removed libs count so existing unmet depends don't block removes
    acc.each |remaining|
    {
      d := remaining.ver.depends.find |d| { removed.contains(d.name) }
      if (d != null) throw DependErr("Removing '$d.name' breaks depends for '$remaining.name'")
    }
  }

  private LibVersion updateVersion(Str name)
  {
    repo.lib(name, false) ?: FileLibVersion.makeNotFound(name)
  }

  private Void logNotFound(Str:HxLib acc)
  {
    // proj skips sys libs already reported by sys
    acc.keys.sort.each |n|
    {
      x := acc[n]
      if (x.ver.isNotFound && (x.basis == myBasis || bootLibNames.contains(n))) log.err("Lib '$n' not found")
    }
  }

  private CompanionRecs? updateCompanionRecs(HxNamespace? oldNs)
  {
    if  (!rt.isProj) return null
    recs := readCompanionRecs
    thunks := updateCompanionReuseThunks(recs, oldNs)
    return CompanionRecs(recs, thunks)
  }

  private Dict[] readCompanionRecs()
  {
    recs := rt.db.readAllList(Filter.has("rt")).findAll |rec| { HxCompanion.isCompanionRec(rec) }
    return recs.map |rec->Dict| { stripCloneTags(rec) }
  }

  ** Strip clone replication bookkeeping tags from cloned companion
  ** recs so they do not compile into the spec meta; the clone framework
  ** reserves the "clone" prefix for its tags
  private static Dict stripCloneTags(Dict rec)
  {
    if (rec.missing("clone")) return rec
    return Etc.dictFindAll(rec) |v, n| { !n.startsWith("clone") }
  }

  private Str:Thunk updateCompanionReuseThunks(Dict[] newRecs, HxNamespace? oldNs)
  {
    // gotta have old namespace
    acc := Str:Thunk[:]
    if (oldNs == null) return acc

    // old recs by name
    oldCompanionRecs := oldNs.companionRecs

    // now walk thru new records and try to reuse thunk
    oldLib := oldNs.lib(XetoUtil.companionLibName, false)
    newRecs.each |newRec|
    {
      name := newRec["name"] as Str
      if (name == null) return

      // if old rec is not match, then do not reuse
      oldRec := oldCompanionRecs.recByName(name, false)?.rec
      if (newRec !== oldRec) return

      // try to reuse from previous proj lib, but if it failed to
      // compile then fallback to the previous companionRecs cache
      if (oldLib != null)
      {
        spec := oldLib.funcs.get(name, false)
        if (spec != null && spec.isFunc && spec.func.hasThunk)
          acc[name] = spec.func.thunk
      }
      else
      {
        acc.setNotNull(name, oldCompanionRecs.thunks.get(name))
      }
    }

    return acc
  }

  private RuntimeLibPack updatePack(Namespace ns, Str:HxLib allLibs)
  {
    // find my pack libs in namespace depend order
    packLibs := Lib[,]
    ns.libs.each |lib|
    {
      // always skip proj companion lib
      if (lib.name == XetoUtil.companionLibName) return

      // only want my own
      hx := allLibs[lib.name]
      isPack := this.isSys || hx.basis.isProj
      if (!isPack) return

      // add to our pack
      packLibs.add(lib)
    }
    return RuntimeLibPack(packLibs)
  }

//////////////////////////////////////////////////////////////////////////
// Database
//////////////////////////////////////////////////////////////////////////

  private Str[] readLibNames()
  {
    acc := Str[,]
    recs := HxUtil.readLibRecs(rt.db)
    recs.each |rec|
    {
      acc.addNotNull(rec["name"] as Str)
    }
    return acc
  }

  private Void commit(HxLibUpdate u)
  {
    diffs := Diff[,]

    // add diffs
    u.eachAdd |n, extra| { diffs.add(addDiff(n, extra)) }

    // remove diffs
    u.eachRemove |n|
    {
      rec := HxUtil.readLibRec(rt.db, n, false)
      if (rec == null) log.warn("Remove unknown lib: $n")
      else diffs.add(removeDiff(rec))
    }

    if (diffs.isEmpty) return
    db.commitAll(diffs)
  }

  static Filter readFilter(Str n)
  {
    Filter.eq("rt", "lib").and(Filter.eq("name", n))
  }

  static Diff addDiff(Str n, Dict? extra := null)
  {
    diff := Etc.dict2("rt", "lib", "name", n)
    if (extra != null) diff = Etc.dictMerge(extra, diff)
    return Diff(null, diff, Diff.add.or(Diff.bypassRestricted))
  }

  static Diff removeDiff(Dict rec)
  {
    Diff(rec, Etc.dict0, Diff.remove.or(Diff.bypassRestricted))
  }

//////////////////////////////////////////////////////////////////////////
// Fields
//////////////////////////////////////////////////////////////////////////

  private const AtomicRef nsRef := AtomicRef()
  private const AtomicInt dirtyCount := AtomicInt(1)
  private const AtomicInt cleanCount := AtomicInt()
  private const AtomicRef mapRef := AtomicRef()
  private const Lock lock := Lock.makeReentrant
  private const HxLib? companionLib
}

**************************************************************************
** HxLibUpdate
**************************************************************************

internal class HxLibUpdate
{
  Str[]? adds     // lib names to add
  Str[]? removes  // lib names to remove
  Bool init       // initialization
  Dict? settings  // if adding extension

  Bool isRefresh() { adds == null && removes == null && !init }

  Void eachAdd(|Str n, Dict? extra| f)
  {
    if (adds == null) return
    adds.each |n, i|
    {
      f(n, i == 0 ? settings : null)
    }
  }

  Void eachRemove(|Str n| f)
  {
    if (removes == null) return
    removes.each(f)
  }
}

**************************************************************************
** HxLib
**************************************************************************

const class HxLib : RuntimeLib
{
  internal new make(FileLibVersion ver, RuntimeLibBasis basis)
  {
    this.ver        = ver
    this.basis      = basis
    this.isBootOnly = isBootOnlyName(ver.name)
    this.isSysOnly  = isLibVersionSysOnly(ver)
  }

  internal new makeCompanion(Version version)
  {
    this.ver       = FileLibVersion.makeCompanion(version)
    this.basis     = RuntimeLibBasis.boot
    this.isSysOnly = false
  }

  static Bool showInstalled(FileLibVersion ver)
  {
    n := ver.name
    if (n.startsWith("hx.hxd.")) return false

    toks := n.split('.')
    doc := toks.any |x| { x == "doc" }
    if (doc) return false

    return true
  }

  static Bool isBootOnlyName(Str n)
  {
    // for now just hardcode
    n == "hx.axonsh" || n.startsWith("hx.platform")
  }

  static Bool isLibVersionSysOnly(FileLibVersion ver)
  {
    ver.isHxSysOnly || isSysOnlyName(ver.name)
  }

  private static Bool isSysOnlyName(Str n)
  {
    if (n == "hx")   return true
    if (n == "axon") return true
    if (n == "sys")  return true
    if (n.startsWith("sys.")) return true
    return false
  }

  override Str name() { ver.name }
  override const RuntimeLibBasis basis
  override const Bool isBootOnly
  override const Bool isSysOnly
  const FileLibVersion ver

  override Str toStr() { "$name [$basis] $ver.version" }
}

