//
// Copyright (c) 2017, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   6 Oct 2017  Brian Frank  Creation
//

using concurrent
using xeto
using haystack
using folio

**
** MiscTest
**
class MiscTest : WhiteboxTest
{
  Int counter

  Void testIntern()
  {
    open

    a := addRec(["dis":"x", "date": Date.today, "ref": Ref("xxx"), "sym": Symbol("bar")])
    b := addRec(["dis":"x", "date": Date.today, "ref": Ref("xxx"), "sym": Symbol("bar")])

    reopen

    a = folio.readById(a.id)
    b = folio.readById(b.id)

    verifySame(a->dis,  b->dis)
    verifySame(a->date, b->date)
    verifySame(a->ref,  b->ref)
    verifySame(a->sym,  b->sym)

    close
  }

  ** readByIdPersistentTags/readByIdTransientTags route through the Folio
  ** base class now, so they exclude trash and check read permission like
  ** every other by-id read.  Previously they read the index raw.
  Void testTagReads()
  {
    open

    a := addRec(["dis":"A", "foo":m])
    folio.commit(Diff(a, ["curVal":n(7)], Diff.transient))
    t := addRec(["dis":"T", "trash":m])

    // basic split
    verifyEq(folio.readByIdPersistentTags(a.id)->dis, "A")
    verifyEq(folio.readByIdPersistentTags(a.id)["curVal"], null)
    verifyEq(folio.readByIdTransientTags(a.id)->curVal, n(7))

    // trash is invisible
    verifyNull(folio.readByIdPersistentTags(t.id, false))
    verifyNull(folio.readByIdTransientTags(t.id, false))
    verifyErr(UnknownRecErr#) { folio.readByIdPersistentTags(t.id) }
    verifyErr(UnknownRecErr#) { folio.readByIdTransientTags(t.id) }

    // recs we cannot read are invisible too, but a denied read reports
    // PermissionErr rather than the UnknownRecErr used for missing/trash
    Actor.locals[ActorContext.actorLocalsKey] = QueryTestContext(Filter("dis == \"B\""))
    try
    {
      verifyNull(folio.readByIdPersistentTags(a.id, false))
      verifyNull(folio.readByIdTransientTags(a.id, false))
      verifyErr(PermissionErr#) { folio.readByIdPersistentTags(a.id) }
      verifyErr(PermissionErr#) { folio.readByIdTransientTags(a.id) }
    }
    finally Actor.locals.remove(ActorContext.actorLocalsKey)

    // and visible again once the filter matches
    Actor.locals[ActorContext.actorLocalsKey] = QueryTestContext(Filter("dis == \"A\""))
    try
      verifyEq(folio.readByIdPersistentTags(a.id)->dis, "A")
    finally Actor.locals.remove(ActorContext.actorLocalsKey)

    close
  }

  Void testSync()
  {
    open

    tz := TimeZone.cur
    ts := DateTime.now.floor(1min)
    pt := addRec(["dis":"Point!", "point":m, "his":m, "kind":"Number", "tz":tz.name, "ts":ts])

    verifySync("index",       [folio.index])
    verifySync("store",       [folio.store])
    verifySync("index,store", [folio.index, folio.store])
    verifySync("store",       [folio.store])
    verifySync("all!",        [folio.index, folio.store])

    close
  }

  Void testMgrSync()
  {
    open

    // busy mgr, blocks his sync, blocks commits sync
    verifyMgrSync(folio.index,  true,  true)
    verifyMgrSync(folio.store,  false, true)
    verifyMgrSync(folio.disMgr, false, true)

    close
  }

  private Void verifyMgrSync(HxFolioMgr busy, Bool his, Bool commits)
  {
    busy.send(Msg(MsgId.testSleep, 300ms))
    verifyBlocked(folio.his, his)
    verifyBlocked(folio.commits, commits)
    verifyErr(TimeoutErr#) { folio.sync(50ms) }
    folio.sync(2sec)
  }

  private Void verifyBlocked(FolioMgr mgr, Bool blocked)
  {
    if (blocked)
      verifyErr(TimeoutErr#) { mgr.sync(50ms) }
    else
      mgr.sync(150ms)
  }

  private Void verifySync(Str test, HxFolioMgr[] mgrs)
  {
    // setup
    counter++
    pt := folio.read(Filter("point"))
    t1 := Duration.now
    index := folio.dir+`folio.index`
    crc1 := index.readAllBuf.crc("CRC-32")
    spark := Etc.makeDict(["targetRef":pt.id, "ruleRef":Ref("foo"), "date":Date.today, "counter":n(counter)])

    // add delay to given managers
    delay := 200ms
    mgrs.each |mgr| { mgr.send(Msg(MsgId.testSleep, delay)) }

    // add Rec
    f1 := folio.commitAsync(Diff.makeAdd(["test":test]))
    verifyEq(f1.status, FutureStatus.pending)

    // sync with timeout
    verifyErr(TimeoutErr#) { folio.sync(100ms) }

    // finish sync
    folio.sync(1sec)

    // read back changes
    t2 := Duration.now
    crc2 := index.readAllBuf.crc("CRC-32")
    diff := t2 - t1
    verifyEq(f1.status, FutureStatus.ok)
    verify(diff > delay && diff < delay+100ms)
    verifyNotEq(crc1, crc2)

    // check add rec
    dict := f1.diff.newRec
    verifyEq(dict->test, test)
  }

}

