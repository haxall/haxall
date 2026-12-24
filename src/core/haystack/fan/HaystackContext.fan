//
// Copyright (c) 2020, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   10 Aug 2020  Brian Frank  Creation
//

using xeto

**
** HaystackContext defines an environment of defs and data
**
@Js
mixin HaystackContext : XetoContext
{
  ** Nil context has no data and no inference
  @NoDoc static HaystackContext nil() { nilRef }
  private static const NilContext nilRef := NilContext()

  ** Return true if the given rec fits the given spec as defined by
  ** [xeto::Namespace.fits] which includes sugar specs.  This is used by
  ** haystack Filters with a spec name.  The spec name may be qualified
  ** or unqualified.
  @NoDoc override Bool xetoFits(Str spec, Dict rec) { false }

  ** Read a data record by id or return null
  @NoDoc override Dict? xetoReadById(Obj id) { deref(id) }

  ** Read all the records that match given haystack filter
  @NoDoc override Obj? xetoReadAllEachWhile(Str filter, |Dict->Obj?| f) { null }

  ** Dereference an id to an record dict or null if unresolved
  @NoDoc abstract Dict? deref(Ref id)

  ** Return inference engine used for def aware filter queries
  @NoDoc abstract FilterInference inference()

  ** Return contextual data as dict - see context()
  @NoDoc abstract Dict toDict()

  ** Call a func value with no args such as `today` passed as a
  ** span; return any other value as is
  @NoDoc virtual Obj? callIfFunc(Obj? val) { val }
}

**************************************************************************
** NilContext
**************************************************************************

@Js
internal const class NilContext : HaystackContext
{
  override Namespace ns() { throw UnsupportedErr("Nil context has no ns") }
  override Dict? deref(Ref id) { null }
  override FilterInference inference() { FilterInference.nil }
  override Dict toDict() { Etc.dict0 }
}

**************************************************************************
** PatherContext
**************************************************************************

** PatherContext provides legacy support for filter pathing
@NoDoc @Js
class PatherContext : HaystackContext
{
  new make(Namespace ns, |Ref->Dict?| pather) { this.ns = ns; this.pather = pather }
  override const Namespace ns
  override Dict? deref(Ref id) { pather(id) }
  private |Ref->Dict?| pather
  override FilterInference inference() { FilterInference.nil }
  override Dict toDict() { Etc.dict0 }
}

