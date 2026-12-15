//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   28 Jul 2026  Brian Frank  Creation
//

using xeto
using haystack
using axon
using folio
using hx

**
** Core "sys.api" axon functions which define the network API
** supported by all Xeto servers
**
@Gen
const class SysApiFuncs
{

//////////////////////////////////////////////////////////////////////////
// Database Reads
//////////////////////////////////////////////////////////////////////////

  ** Read the first entity which matches [filter](doc.xeto::Filters).
  ** If no matches found raise error or return null based on checked
  ** flag.  If there are multiple matches it is indeterminate which one is
  ** returned.
  **
  ** Examples:
  **
  **     read(Site)                 // read any entity which subtypes Site
  **     read(Site and dis=="HQ")   // read site with specific dis tag
  **     read(Room)                 // raise error if no room entities
  **     read(Room, false)          // return null if no room entities
  @Api @Axon
  static Dict? read(Expr filterExpr, Expr checked := Literal.trueVal)
  {
    cx := curContext
    filter := filterExpr.evalToFilter(cx)
    check := AxonFuncsUtil.evalArgChecked(cx, checked)
    return cx.db.read(filter, check)
  }

  ** Read an entity by `id`.  If not found raise error or
  ** return null based on checked flag.  A null id behaves as
  ** an entity which is not found.
  **
  ** Examples:
  **
  **      readById(@2b00f9dc-82690ed6)
  **      readById(@2b00f9dc-82690ed6, false)
  @Api @Axon
  static Dict? readById(Ref? id, Bool checked := true)
  {
    curContext.db.readById(id ?: Ref.nullRef, checked)
  }

  ** Read a list of entities by their ids into a grid.  The rows in the
  ** result correspond by index to the ids list.  If checked is true,
  ** then every id must be found or an error is raised.  If checked
  ** is false, then an unknown entity is returned as a row with every column
  ** set to null (including the `id` tag).
  **
  ** Examples:
  **
  **     readByIds([@2af6f9ce-6ddc5075, @2af6f9ce-2d56b43a])
  **     readByIds([@2af6f9ce-6ddc5075, @2af6f9ce-2d56b43a], false)
  @Api @Axon
  static Grid readByIds(Ref[] ids, Bool checked := true)
  {
    curContext.db.readByIds(ids, checked)
  }

  ** Read all entities which match the [filter](doc.xeto::Filters).
  **
  ** Options:
  **   - `limit`: max number of entities to return
  **   - `sort`: sort by display name
  **   - `search`: platform specific search pattern
  **   - `gridMeta`: dict to use for the result's grid level meta
  **
  ** Examples:
  **
  **     readAll(Site)                      // read all site entities
  **     readAll(Equip and siteRef==@xyz)   // read all equip in a given site
  **     readAll(Equip, {limit:10})         // read up to ten equips
  **     readAll(Equip, {sort})             // read all equip sorted by dis
  @Api @Axon
  static Grid readAll(Expr filterExpr, Expr? optsExpr := null)
  {
    cx := curContext
    filter := filterExpr.evalToFilter(cx)
    opts := AxonFuncsUtil.evalArgOpts(cx, optsExpr)
    return cx.db.readAll(filter, opts)
  }

//////////////////////////////////////////////////////////////////////////
// Server
//////////////////////////////////////////////////////////////////////////

  ** Return summary information about the server. See [AboutInfo] for
  ** the tags a server should report where applicable.  Vendors may add
  ** their own tags.
  **
  ** See [ph.doc::Ops#about].
  @Api @Axon
  static Dict about() { curContext.about }

  ** Close the client's current session and release any server side
  ** resources held by it.  Any future requests using the session's
  ** authentication token are rejected and the client must reauthenticate.
  **
  ** Servers which do not maintain per-session state may implement this
  ** as a no-op.
  **
  ** See [ph.doc::Ops#close].
  @Api @Axon
  static Obj? close()
  {
    cx := curContext
    cx.sys.session.close(cx.session)
    return null
  }

  ** List the operations this server supports, one row per op; see
  ** `OpInfo` for the columns.  This is a quick summary for debugging
  ** and discovery - to inspect an op's full definition, or to generate
  ** a client or an API schema, use the openapi op instead.
  **
  ** Clients written against an older protocol version receive that
  ** version's format instead; see [ph.doc::Ops#ops].
  @Api @Axon
  static Grid ops()
  {
    gb := GridBuilder()
    gb.setMeta(Etc.dict1("of", opInfoRef))
    gb.addCol("qname")
      .addCol("doc")
      .addCol("noSideEffects").addCol("signature")
      .addCol("spec")

    acc := Spec[,]
    curContext.ns.libs.each |lib|
    {
      lib.funcs.list.each |f| { if (f.meta.has("op")) acc.add(f) }
    }
    acc.sort |a, b| { a.func.qname <=> b.func.qname }

    acc.each |f|
    {
      gb.addRow([
        f.func.qname,
        Etc.firstSentence(f["doc"] as Str),
        f.meta["noSideEffects"],
        f.func.signature,
        opInfoRef,
      ])
    }
    return gb.toGrid
  }

  private static const Ref opInfoRef := Ref("sys.api::OpInfo")

  ** List the libraries composing the server's namespace, one row per
  ** lib sorted by name; see [LibInfo] for the columns.  These are the
  ** libs a client resolves to mirror the namespace locally.
  @Api @Axon
  static Grid libs()
  {
    gb := GridBuilder()
    gb.setMeta(Etc.dict1("of", libInfoRef))
    gb.addCol("name").addCol("version").addCol("doc").addCol("spec")
    versions := curContext.ns.versions.dup.sort |a, b| { a.name <=> b.name }
    versions.each |v|
    {
      gb.addRow([v.name, v.version.toStr, Etc.firstSentence(v.doc.trimToNull), libInfoRef])
    }
    return gb.toGrid
  }

  private static const Ref libInfoRef := Ref("sys.api::LibInfo")

  ** List the filetypes available for content negotiation, one row per
  ** format sorted by name; see [FiletypeInfo] for the columns and
  ** [doc.xeto::HttpApi#filetypes] for how a format is selected.
  **
  ** Clients written against an older protocol version receive the
  ** legacy def format instead.
  @Api @Axon
  static Grid filetypes()
  {
    gb := GridBuilder()
    gb.setMeta(Etc.dict1("of", filetypeInfoRef))
    gb.addCol("name").addCol("dis").addCol("mime").addCol("fileExt")
      .addCol("fileSpec").addCol("canRead").addCol("canWrite").addCol("spec")
    Filetype.list.each |f|
    {
      gb.addRow([f.name, f.dis, f.mime.toStr, f.fileExt, Ref(f.spec),
                 f.canRead, f.canWrite, filetypeInfoRef])
    }
    return gb.toGrid
  }

  private static const Ref filetypeInfoRef := Ref("sys.api::FiletypeInfo")

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Current context
  private static Context curContext() { Context.cur }
}

