//
// Copyright (c) 2015, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   28 Oct 2015  Brian Frank  Creation
//

using concurrent
using xeto
using haystack
using folio
using hxStore

**
** Haxall folio implementation
**
const class HxFolio : Folio
{

//////////////////////////////////////////////////////////////////////////
// Construction
//////////////////////////////////////////////////////////////////////////

  **
  ** Open database for given directory.  This method blocks until
  ** database is synchronously loaded into memory.
  **
  static Folio open(FolioConfig config)
  {
    loader := Loader(config)
    loader.load
    return make(loader)
  }

  ** Constructor for open
  private new make(Loader loader) : super(loader.config)
  {
    this.passwords  = PasswordStore.open(dir+`passwords.props`, config)
    this.debug      = DebugMgr(this)
    this.index      = IndexMgr(this, loader)
    this.store      = StoreMgr(this, loader)
    this.disMgr     = DisMgr(this)
    this.stats      = StatsMgr(this)
    this.backup     = BackupMgr(this)
    this.his        = HisMgr(this)
    this.file       = FileMgr(this)
    disMgr.updateAll.get(null)
  }

//////////////////////////////////////////////////////////////////////////
// Identity
//////////////////////////////////////////////////////////////////////////

  ** Password storage
  const override PasswordStore passwords

  ** In-memory indexing
  internal const IndexMgr index

  ** Persistent storage
  internal const StoreMgr store

  ** Ref.dis manager
  internal const DisMgr disMgr

  ** Debugging manager
  const DebugMgr debug

  ** Statistics manager
  internal const StatsMgr stats

  ** Backup manager
  override const BackupMgr backup

  ** History manager
  override const HisMgr his

  ** File manager
  override const FileMgr file

  ** Commits are processed by the index
  override FolioCommits commits() { index }

  ** Diagnostics to map to debug::DiagAttr (without dependency)
  FolioDiag[] diags() { stats.diags }

  ** Current version as incrementing counter
  override Int curVer() { store.blobs.ver }

//////////////////////////////////////////////////////////////////////////
// HxFolio Recs
//////////////////////////////////////////////////////////////////////////

  ** Lookup the Rec which wraps the Dict for a given id
  internal Rec? rec(Ref id, Bool checked := true) { index.rec(id, checked) }

  ** If database has namespace, ensure given ref is absolute
  internal Ref toAbsRef(Ref ref)
  {
    if (ref.isRel && idPrefix != null) return ref.toAbs(idPrefix)
    return ref
  }

//////////////////////////////////////////////////////////////////////////
// Folio API
//////////////////////////////////////////////////////////////////////////

  override Str flushMode
  {
    get { store.blobs.flushMode }
    set { store.blobs.flushMode = it }
  }

  override Void flush()
  {
    store.blobs.flush
  }

  ** Block until every manager with queued writes is done.  Commits
  ** and his writes are made by the index, which posts work on: store,
  ** dis.
  override This sync(Duration? timeout := null)
  {
    syncInOrder(timeout, [index, store, disMgr])
    return this
  }

  override protected FolioFuture doCloseAsync()
  {
    FolioFuture(sendInOrder(Msg(MsgId.close), [index, store]))
  }

  ** Block until each manager is done, each after the ones before it
  internal Void syncInOrder(Duration? timeout, HxFolioMgr[] mgrs)
  {
    sendInOrder(Msg(MsgId.sync), mgrs).get(timeout)
  }

  ** Send msg to each manager once the one before it is done
  private Future sendInOrder(Msg msg, HxFolioMgr[] mgrs)
  {
    Future? f := null
    mgrs.each |mgr| { f = f == null ? mgr.send(msg) : mgr.sendWhenComplete(f, msg) }
    return f
  }

  override protected FolioRec? doReadRecById(Ref id)
  {
    index.rec(id, false)
  }

  override protected Obj? doReadAllEachWhile(Filter filter, FolioReader sink)
  {
    Query(this, filter).eachWhile(sink)
  }

  override protected Obj? doReadTrashEachWhile(Filter filter, FolioReader sink)
  {
    Query(this, filter).onlyTrash.eachWhile(sink)
  }

  override protected FolioFuture doCommitAllAsync(Diff[] diffs, Obj? cxInfo)
  {
    diffs = diffs.toImmutable

    // build set of normalized new ids we are adding
    [Ref:Ref]? newIds := null
    diffs.each |diff|
    {
      if (!diff.isAdd) return
      if (newIds == null) newIds = Ref:Ref[:]
      id := toAbsRef(diff.id)
      newIds[id] = id
    }

    // route to index actor thread
    return FolioFuture(index.send(Msg(MsgId.commit, diffs, newIds, cxInfo)))
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  Void debugDump(OutStream out) { debug.dump(out) }

}

