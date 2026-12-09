//
// Copyright (c) 2012, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   18 Jul 2012  Brian Frank  Creation
//   14 Jul 2021  Brian Frank  Refactor for Haxall
//

using concurrent
using xeto
using haystack
using obs
using folio
using hx

**
** Point historization and writable support
**
const class PointExt : ExtObj, IPointExt
{
  new make()
  {
    enums         = EnumDefs()
    hisCollectMgr = HisCollectMgrActor(this)
    writeMgr      = WriteMgrActor(this)
    demoMgr       = DemoMgrActor(this)
    observables   = [writeMgr.observable]
  }

  ** Settings record
  override PointSettings settings() { super.settings }

  override Grid pointArray(Dict point) { writeMgr.array(point) }

  override Future pointWrite(Dict point, Obj? val, Int level, Obj who, Dict? opts := null) { writeMgr.write(point, val, level, who, opts) }

  @NoDoc override [Str:Actor]? debugActors()
  {
    ["writeMgr":writeMgr, "hisCollectMgr":hisCollectMgr, "demoMgr":demoMgr]
  }

  ** Return list of observables this library publishes
  override const Observable[] observables

  ** Should we collect bad data as NA or just omit it
  Bool hisCollectNA() { settings.hisCollectNA }

  ** Start callback
  override Void onStart()
  {
    // subscribe to point commits (do this before we start
    // the managers so that all the init observations are received
    // before the first onCheck)
    observe("obsCommits",
      Etc.makeDict([
        "obsAdds":      Marker.val,
        "obsUpdates":   Marker.val,
        "obsRemoves":   Marker.val,
        "obsAddOnInit": Marker.val,
        "syncable":     Marker.val,
        "obsFilter":   "point"
      ]), #onPointEvent)

    // subscribe to enumMeta commits
    observe("obsCommits",
      Etc.makeDict([
        "obsAdds":      Marker.val,
        "obsUpdates":   Marker.val,
        "obsRemoves":   Marker.val,
        "obsAddOnInit": Marker.val,
        "syncable":     Marker.val,
        "obsFilter":   "enumMeta"
      ]), #onEnumMetaEvent)

    // start up manager checks
    if (!settings.disableWritables)  writeMgr.start
    if (!settings.disableHisCollect) hisCollectMgr.start
    if (settings.demoMode) demoMgr.start
  }

  ** Stop callback
  override Void onStop()
  {
    writeMgr.stop
    hisCollectMgr.stop
    demoMgr.stop
  }

  ** Steady state callback
  override Void onSteadyState()
  {
    if (writeMgr.isRunning) writeMgr.forceCheck
  }

  ** Sync callback to drain the manager actors
  override Void onSync()
  {
    writeMgr.sync
    hisCollectMgr.sync
  }

  ** Event when `enumMeta` record is modified
  internal Void onEnumMetaEvent(CommitObservation e)
  {
    newRec := e.newRec
    if (newRec.has("trash")) newRec = Etc.dict0
    enums.updateMeta(newRec, log)
  }

  ** Event when `point` record is modified
  internal Void onPointEvent(CommitObservation e)
  {
    // check for writable changes
    if (e.recHas("writable"))
      writeMgr.send(HxMsg("obs", e))

    // check for hisCollect changes
    if (PointUtil.isHisCollect(e.oldRec) || PointUtil.isHisCollect(e.newRec))
      hisCollectMgr.send(HxMsg("obs", e))
  }

  internal const EnumDefs enums
  internal const HisCollectMgrActor hisCollectMgr
  internal const WriteMgrActor writeMgr
  internal const DemoMgrActor demoMgr
}

**************************************************************************
** PointSettings
**************************************************************************

@Gen
const class PointSettings : Settings
{
  ** Constructor
  new make(Dict d, |This| f) : super(d) { f(this) }

  ** Historize the NA value for every point in the project the same
  ** as the `hisCollectNA` tag on a point
  @Gen @Setting
  const Bool hisCollectNA := false

  ** Disable the writable engine
  @Gen @Setting
  const Bool disableWritables := false

  ** Disable history collection
  @Gen @Setting
  const Bool disableHisCollect := false

  ** Simulate point values for demos
  @NoDoc @Gen @Setting
  const Bool demoMode := false
}
