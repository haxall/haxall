//
// Copyright (c) 2023, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   17 Mar 2023  Brian Frank  Creation
//

using concurrent

**
** XetoContext is used to pass contextual state to XetoEnv operations.
**
@Js
mixin XetoContext : ActorContext
{
  ** Namespace of the recs this context reads.  
  abstract Namespace ns()

  ** Read a data record by id or return null
  @NoDoc abstract Dict? xetoReadById(Obj id)

  ** Read all the records that match given haytack filter
  @NoDoc abstract Obj? xetoReadAllEachWhile(Str filter, |Dict->Obj?| f)

  ** Return true if the given rec fits the given spec as defined by
  ** [xeto::Namespace.fits] which includes sugar specs.  This is used by
  ** haystack Filters with a spec name.  The spec name may be qualified
  ** or unqualified.
  @NoDoc abstract Bool xetoFits(Str spec, Dict rec)

  ** Can this context call function thunks, which require an Axon
  ** runtime.  Func validation rules skip when this is false.
  @NoDoc virtual Bool xetoCanCallFuncs() { false }
}

**************************************************************************
** NilContext
**************************************************************************

@NoDoc @Js
const class NilXetoContext : XetoContext
{
  ** Nil context with no namespace
  static const NilXetoContext val := make

  ** Make with no data for the given namespace
  new make(Namespace? ns := null) { this.nsRef = ns }

  override Namespace ns() { nsRef ?: throw UnsupportedErr("Nil context has no ns") }
  private const Namespace? nsRef
  override Dict? xetoReadById(Obj id) { null }
  override Obj? xetoReadAllEachWhile(Str filter, |Dict->Obj?| f) { null }
  override Bool xetoFits(Str spec, Dict rec) { false }
}

