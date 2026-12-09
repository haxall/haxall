//
// Copyright (c) 2021, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   18 May 2021  Brian Frank  Creation
//    8 Jul 2025  Brian Frank  Redesign from HxLib
//

using concurrent
using web
using xeto
using haystack
using obs
using folio

**
** Extension
**
const mixin Ext
{

//////////////////////////////////////////////////////////////////////////
// Identity
//////////////////////////////////////////////////////////////////////////

  ** Runtime which is proj if project ext or sys if system ext
  virtual Runtime rt() { spi.rt }

  ** System
  virtual Sys sys() { spi.sys }

  ** Project if a project extension, otherwise raise exception
  virtual Proj proj() { spi.proj(true) }

  ** Library dotted name that identifies the extension
  Str name() { spi.name }

  ** Xeto spec for this extension
  Spec spec() { spi.spec }

  ** Settings for the extension
  virtual Dict settings() { spi.settings }

  ** Update settings with Str:Obj, Dict, or Diff.  The changes are merged
  ** into the current settings; use [xeto::None.val] to remove a tag.  The
  ** 'rt' and 'name' tags cannot be modified.  The [onSettings] callback
  ** is invoked asynchronously.
  Void settingsUpdate(Obj changes) { spi.settingsUpdate(changes) }

  ** Logger to use for this extension
  Log log() { spi.log }

  ** Web service handling for this extension
  virtual ExtWeb web() { UnsupportedExtWeb(this) }

  ** Get an upload handler for this extenstion
  @NoDoc virtual UploadHandler uploadHandler(WebReq req, WebRes res, Dict opts)
  {
    UploadHandler(req, res, opts)
  }

  ** Initialize a feed from a subscription request for this library
  @NoDoc virtual Feed feedInit(Dict req, Context cx)
  {
    throw Err("Ext does not support feedInit: $name")
  }

  ** Service provider interface
  @NoDoc abstract ExtSpi spi()

  ** Return console commands
  @NoDoc virtual HxConsoleCmd[] consoleCmds() { HxConsoleCmd#.emptyList }

  ** Actors owned by this extension keyed by name for debugging or null.
  ** The ext's own background actor is reported separately via spi.
  @NoDoc virtual [Str:Actor]? debugActors() { null }

//////////////////////////////////////////////////////////////////////////
// Observables
//////////////////////////////////////////////////////////////////////////

  ** Return list of observables this extension publishes.  This method
  ** must be overridden as a const field and set in the constructor.
  virtual Observable[] observables() { Observable#.emptyList }

  ** Observable subscriptions for this extension
  Subscription[] subscriptions() { spi.subscriptions }

  ** Subscribe this library to an observable. The callback must be an
  ** Actor instance or Method literal on this class.  If callback is a
  ** method, then its called on the lib's dedicated background actor.
  ** pool. This method should be called in the [onStart] callback.
  ** The observation is automatically unsubscribed on stop.  You should
  ** **not** unsubscribe this subscription - it must be managed by the
  ** extension itself.  See [hx.doc.haxall::Observables#fantom-observe].
  Subscription observe(Str name, Dict config, Obj callback) { spi.observe(name, config, callback) }

//////////////////////////////////////////////////////////////////////////
// Lifecycle Callbacks
//////////////////////////////////////////////////////////////////////////

  ** Running flag.  On startup this flag transitions to true before
  ** calling [onStart].  On shutdown this flag transitions to false
  ** before calling [onUnready] and [onStop].  If the `onStart` callback
  ** raises an exception then this flag transitions back to false.
  Bool isRunning() { spi.isRunning }

  ** Callback when library is started.
  ** This is called on dedicated background actor.
  virtual Void onStart() {}

  ** Callback when all libs are fully started.
  ** This is called on dedicated background actor.
  virtual Void onReady() {}

  ** Callback before we stop the project
  ** This is called on dedicated background actor.
  virtual Void onUnready() {}

  ** Callback when extension is stopped.
  ** This is called on dedicated background actor.
  virtual Void onStop() {}

  ** Callback when extension reaches steady state.
  ** This is called on dedicated background actor.
  virtual Void onSteadyState() {}

  ** Callback when associated settings are modified.
  ** This is called on dedicated background actor.
  virtual Void onSettings() {}

  ** Callback to block until background work owned by this extension
  ** has completed.  Override if the extension routes work to its own
  ** actors so that runtime sync waits on them.  This is called on
  ** dedicated background actor.
  virtual Void onSync() {}

  ** Callback made periodically to perform background tasks.
  ** Override [houseKeepingFreq] to enable the frequency of this callback.
  virtual Void onHouseKeeping() {}

  ** Override to return non-null for onHouseKeeping callback
  virtual Duration? houseKeepingFreq() { null }

  ** System reload of pods and xeto libs callback
  ** This is called on dedicated background actor.
  @NoDoc virtual Void onSysReload() {}

  ** Callback when the runtime namespace is modified by adding,
  ** removing, or upgrading libs.  Not called for the extension's own
  ** startup namespace.  This is called on dedicated background actor.
  @NoDoc virtual Void onNamespaceModified() {}

  ** Callback to handle a non-standard actor message to this library.
  @NoDoc virtual Obj? onReceive(HxMsg msg)
  {
    // if its a predefined msg name not handled, then ignore it
    if (ExtMsgId.fromStr(msg.id, false) != null) return "not handled"

    // raise exception
    throw UnsupportedErr("Unknown msg: $msg")
  }
}

**************************************************************************
** ExtObj
**************************************************************************

**
** Base class for all [Ext] implementations
**
abstract const class ExtObj : Ext
{
  ** All subclasses must declare public no-arg constructor.
  new make()
  {
    this.spi = Actor.locals["hx.spi"] as ExtSpi ?: throw Err("Invalid make context")
  }

  ** Identity hash
  override final Int hash() { super.hash }

  ** Equality is based on reference equality
  override final Bool equals(Obj? that) { this === that }

  ** Return `name`
  override final Str toStr() { name }

  @NoDoc
  const override ExtSpi spi
}

**************************************************************************
** ExtMsgId
**************************************************************************

** List of predefined ids for Ext actor processing
@NoDoc
enum class ExtMsgId
{
  // built-in routing

  houseKeeping,   // onHouseKeeping poll
  sync,           // routes to onSync once queue is drained
  settings,       // routes to onSettings
  start,          // routes to onStart
  ready,          // routes to onReady
  steadyState,    // routes to onSteadyState
  unready,        // routes to onUnready
  stop,           // routes to onStop
  sysReload,      // routes to onSysReload
  nsModified,     // routes to onNamespaceModified
  obs,            // routes to ExtMethodObserver
  hkForce,        // routes to onHouseKeeping outside of normal poll time

  // routes to onReceive

  certModified,   // crypto certificate modified: a=alias
  vhostsModified  // vhost table needs to be rebuilt
}

**************************************************************************
** ExtSpi
**************************************************************************

**
** Ext service provider interface
**
@NoDoc
const mixin ExtSpi
{
  abstract Runtime rt()
  abstract Sys sys()
  abstract Proj? proj(Bool checked)
  abstract Str name()
  abstract Spec spec()
  abstract Dict settings()
  abstract Void settingsUpdate(Obj changes)
  abstract Log log()
  abstract Bool isRunning()
  abstract Future send(Obj? msg)
  abstract Actor actor()
  abstract Void sync(Duration? timeout := 30sec)
  abstract Subscription[] subscriptions()
  abstract Subscription observe(Str name, Dict config, Obj callback)
  abstract Bool isFault()
}

**************************************************************************
** UploadHandler
**************************************************************************

**
** Ext support for uploading files
**
@NoDoc
class UploadHandler
{
  new make(WebReq req, WebRes res, Dict opts)
  {
    this.req  = req
    this.res  = res
    this.opts = opts
  }

  Context cx() { Context.cur }
  WebReq req { private set }
  WebRes res { private set }
  const Dict opts

  ** Get the requested upload path for this ext
  Uri? path() { opts["path"] }

  ** Handle file upload.
  **
  ** Return a Haystack value that should be returned to the client, or you may commit
  ** the response yourself, in which case the return value is ignored.
  virtual Obj? upload()
  {
    res.sendErr(404)
    return null
  }

  ** Send and commit an error response to the client.
  protected Obj? sendErr(Int code, Str? msg := null)
  {
    res.sendErr(code, msg)
    return null
  }

  ** If the file exists, should it be renamed so as to avoid overwriting the existing file
  protected Bool isRename() { req.method == "POST" }

//////////////////////////////////////////////////////////////////////////
// File Utils
//////////////////////////////////////////////////////////////////////////

  ** Create a unique file or directory
  protected File uniquify(File file)
  {
    iter     := 0
    isDir    := file.isDir
    baseDir  := file.parent ?: throw ArgErr("Cannot create new root: $file")
    nameUri  := file.name.toUri
    basename := nameUri.basename
    ext      := isDir ? "" : ".${nameUri.ext}"
    testUri  := nameUri
    while (iter < 1_000)
    {
      if (isDir) testUri = testUri.plusSlash

      target := baseDir + testUri
      if (!target.exists) return target

      ++iter
      suffix := iter.toLocale("0000")
      testUri = `${basename}-${suffix}${ext}`
    }
    throw IOErr("Too many files prefixed with ${nameUri.toCode} in ${baseDir}")
  }
}

**************************************************************************
** FileUploadHandler
**************************************************************************

**
** Upload handler with common functionality that can be shared by all
** implementations of IFileExt
**
@NoDoc
class FileUploadHandler : UploadHandler
{
  new make(WebReq req, WebRes res, Dict opts) : super(req, res, opts)
  {
  }

  ** Use 8MB chunks for output
  private static const Int mb8 := 1024 * 1024 * 8

  ** Return true if this web req is attempting to create a new rec file
  virtual Bool isCreateRec() { isRecDir(path) }

  ** Return true if the uri is a dir which holds rec files
  private Bool isRecDir(Uri? uri) { uri == `/proj/${cx.rt.name}/rec/` || uri == `/rec/` }

  IFileExt ifileExt() { cx.sys.file }

  override Obj? upload()
  {
    file  := ifileExt.resolve(path)

    // cannot POST to existing rec files
    if (isRename && !file.isDir && isRecDir(file.uri.parent))
      return sendErr(405, "Use 'PUT' to write to an existing rec file: ${file.uri}")

    // handle upload to a directory
    if (file.isDir) file = toDirFile

    // check if we need a rename
    if (isRename && !isCreateRec) file = uniquify(file)

    // upload
    try
    {
      file.withOut |out|
      {
        buf := Buf(mb8)
        in  := req.in
        while (in.readBuf(buf, mb8) != null)
        {
          out.writeBuf(buf.flip)
          buf.clear
        }
      }
    }
    catch (Err e)
    {
      // don't leave behind the rec we just created without its file
      if (isCreateRec) cx.db.commit(Diff(cx.db.readById(Ref(file.name)), null, Diff.remove))
      throw e
    }

    // result Dict
    tags := Str:Obj?["uri":file.uri]
    if (isCreateRec) tags["rec"] = cx.db.readById(Ref(file.name), false)

    return Etc.makeDict(tags)
  }

  ** When uploading to a directory we need to figure out which file to write
  protected File toDirFile()
  {
    File? file
    name := toFilename
    spec := toSpec(name)
    if (name == null)
    {
      name = "upload-" + DateTime.now.toLocale("YYYYMMDD-hhmmss")
      ext := spec.meta["fileExt"]
      if (ext != null) name = "${name}.${ext}"
    }
    if (isCreateRec)
    {
      tags := Str:Obj?[
        "dis": name,
        "spec": spec.id,
      ]
      rec := cx.db.commit(Diff.makeAdd(tags)).newRec
      // very important to return the FileExt uri
      file = ifileExt.resolve(path.plus(`${rec.id.toProjRel.id}`))
    }
    else
    {
      file = ifileExt.resolve(`${path}${name}`)
    }
    return file
  }

  ** Check if a filename was specified for this upload
  virtual protected Str? toFilename()
  {
    // an explicit name in the upload path always takes precedence
    if (!path.isDir) return path.name

    // check header
    return req.headers["X-Filename"]
  }

  ** Get the File spec that best fits file being uploaded
  protected Spec toSpec(Str? filename)
  {
    cx.ns.specForFileExt(filename?.toUri?.ext)
  }
}

