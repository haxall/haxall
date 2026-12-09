//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   9 Dec 2026  Brian Frank  Creation
//

**
** FolioCommits is the manager of the commit pipeline.  Commits are
** made thru the Folio commit methods; this is for the work they queue.
**
@NoDoc
const mixin FolioCommits : FolioMgr
{
}

**************************************************************************
** NilCommits
**************************************************************************

** Commits of a folio that has no queued commit work
@NoDoc const class NilCommits : FolioCommits
{
  new make(Folio db) { this.db = db }
  override const Folio db
  override Void sync(Duration? timeout := null) {}
}
