//
// Copyright (c) 2021, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   3 Aug 2021  Brian Frank  Creation
//

using concurrent
using crypto
using inet
using web
using xeto
using haystack
using axon
using folio

**
** Base class for system level only extensions
**
const mixin SysExt : Ext
{
}

**************************************************************************
** IHttpExt
**************************************************************************

**
** HTTP system extension
**
const mixin IHttpExt : SysExt
{
  ** Public HTTP or HTTPS URI of this host.  This is always
  ** an absolute URI such `https://acme.com/`
  abstract Uri siteUri()

  ** Get the HTTP port or null if using HTTPS
  @NoDoc abstract Int? httpPort()

  ** Get the HTTPS port or null if using HTTP
  @NoDoc abstract Int? httpsPort()

  ** Root web module
  @NoDoc abstract WebMod? root(Bool checked := true)
}

**************************************************************************
** IProjExt
**************************************************************************

**
** Project management system extension
**
@NoDoc
const mixin IProjExt : SysExt
{
  ** Lookup a project by Ref id or Str name.  If the id is not
  ** formatted as "p:" then raise exception regardless of checked flag.
  abstract Proj? get(Obj id, Bool checked := true)

  ** List all accessible projects
  abstract Proj[] list()

  ** List local projects running in the system
  virtual Proj[] locals() { list }
}

**************************************************************************
** IUserExt
**************************************************************************

**
** User management system extension
**
const mixin IUserExt : SysExt
{
  ** Lookup a user by Ref id, Str username or Filter.  If not found
  ** then raise exception or return null based on the checked flag.
  abstract User? read(Obj username, Bool checked := true)

  ** Authenticate a web request and return an authenticated Context for the given rt.
  ** The context will be installed to current actor if authentication is successful.
  ** If the request is not authenticated then redirect to login page and return null.
  **
  ** Options:
  **   - skipLogin: do not redirect to the login page when the request is
  **     not authenticated; return null instead.  Used to serve public
  **     content such as websites where an anonymous visitor is expected,
  **     but a logged in user should still be seen as themselves.  The
  **     caller creates a `guest` context for the null result.
  abstract Context? authenticate(WebReq req, WebRes res, Runtime rt, Dict? opts := null)

  ** Create a user instance.  The tags arg may be a dict or a map.
  ** The user is given admin role if `userRole` is not specified.
  @NoDoc abstract User makeUser(Str username, Obj? tags := null)

  ** Lookup synthetic user to use for internal system processing
  ** such as observable and clone filter evaluation.  Synthetic users
  ** are not stored in the user database and default to the "op" role;
  ** SkySpark resolves predefined internal users by name which may
  ** carry other roles.  Do not use for public request processing
  ** where least privilege is required.
  @NoDoc abstract User syntheticUser(Str username)

  ** User account for anonymous public request processing such as
  ** website serving.  Implementations should return their stored
  ** least privilege account; the default falls back to a synthetic
  ** "guest" with the op role.
  @NoDoc virtual User guest() { syntheticUser("guest") }

  ** Get the Folio database where user recs are stored
  @NoDoc abstract Folio db()

  ** Send 401 with the Session-Err code to the page of a lost session.
  ** The page is a request with the Attest-Key header.  Codes are
  ** "notFound" and "invalidAttestKey".
  @NoDoc static Void sendSessionErr(WebRes res, Str code, Str msg)
  {
    res.headers["Session-Err"] = code
    res.sendErr(401, msg)
  }

}

**************************************************************************
** ISessionExt
**************************************************************************

**
** User session management extension
**
@NoDoc const mixin ISessionExt : SysExt
{
  ** Open a new session for the given user. Meta may be any additional
  ** information you want to store on the session. The session manager may also
  ** add additional tags to the meta when creating the session.
  **
  ** The following meta must be supported by all implementations:
  **   - `fixedLease` (Marker): indicates that once the session is created it
  **   has a fixed lease lifetime (see `UserSession.lease`). Touching the session
  **   will not extend the lifetime of the session.
  **
  abstract UserSession open(User user, Dict? meta := null)

  ** List all server sessions.
  abstract UserSession[] list()

  ** Get the number of open sessions
  abstract Int size()

  ** Get a server session but its key. Throws an error if checked; otherwise returns null.
  abstract UserSession? get(Str key, Bool checked := true)

  ** Close the given session.
  abstract Void close(UserSession session)
}

**************************************************************************
** ICryptoExt
**************************************************************************

**
** Cryptographic certificate and key pair management
**
@NoDoc
const mixin ICryptoExt : SysExt
{
  ** The keystore to store all trusted keys and certificates
  abstract KeyStore keystore()

  ** Get a keystore containing only the key aliased as "https".
  abstract KeyStore? httpsKey(Bool checked := true)

  ** The host specific public/private key pair
  abstract KeyPair hostKeyPair()

  ** The host specific private key and certificate
  abstract PrivKeyEntry hostKey()

  ** Read the keystore into an in-memory buffer
  abstract Buf readBuf()

  ** Overwrite the contents of the keystore on disk with the contents of this Buf.
  abstract Void writeBuf(Buf buf)
}

**************************************************************************
** ISecretExt
**************************************************************************

**
** Secrets manager system extension. Convention is that secrets
** use a dotted naming convention such as "service.key".
**
@NoDoc
const mixin ISecretsExt : SysExt
{
  ** Get secret as a string value.
  abstract Str? get(Str key, Bool checked := true)

  ** Get secret as key pair
  abstract KeyPair? getKeyPair(Str key, Bool checked := true)
}

**************************************************************************
** IFileExt
**************************************************************************

**
** File APIs
**
@NoDoc
const mixin IFileExt : SysExt
{
  **
  ** Resolve a virtual file system URI.  If the uri does not resolve
  ** to a file, then return a File instance where exists returns false.
  ** All projects must support a sandboxed directory accessed via the
  ** relative path "io/".  The current context is used for permission
  ** checking.
  **
  abstract File resolve(Uri uri)
}

**************************************************************************
** IPlatformExt
**************************************************************************

**
** Platform management system extension
**
@NoDoc
const mixin IPlatformExt : SysExt
{
  ** Reboot the operating system and runtime process
  abstract Void reboot()

  ** Restart runtime process, but do not reboot operating system
  abstract Void restart()

  ** Shutdown operating system and runtime process
  abstract Void shutdown()

  ** Return additional platform summary information as a list of dicts.
  abstract Dict[] info()
}

**************************************************************************
** IIonExt
**************************************************************************

**
** Ion system extension
**
@NoDoc
const mixin IIonExt : SysExt
{
  ** Called when records are add/removed in given runtime
  abstract Void updateNavTree(Runtime rt)

  ** Brand asset file
  abstract File? brandFile(Str name)
}

**************************************************************************
** IWwwExt
**************************************************************************

**
** Website framework extension bound per runtime
**
@NoDoc
const mixin IWwwExt : Ext
{
  ** Domain name claimed by this runtime's bound website or null.
  ** The domain is normalized lowercase without the port.  When the
  ** claim changes the implementation send `ExtMsgId.vhostsModified`
  ** to IHttpExt.  Update the state backing the claim before sending
  ** so the rebuild never reads a stale claim.  Claims are only
  ** honored while the extension is running.
  abstract Str? domain()

  ** Service a web request for this runtime's website.  This is called
  ** when the URI's first path segment does not match any registered
  ** web route and the hostname matches `domain`.  The implementation
  ** handles authentication and web routing itself.  Return true if handled
  ** or false if not serviced, in which case the request falls through
  ** to a 404.
  abstract Bool onServiceWebsite(WebReq req, WebRes res)
}

**************************************************************************
** IClusterExt
**************************************************************************

**
** Arcbeam cluster service
**
@NoDoc
const mixin IClusterExt : SysExt
{
  ** Local node id
  abstract Ref nodeId()

  ** Lookup stashed user for given node and username or raise StashSyncErr
  abstract User stashedUser(Obj node, Str username)
}

**************************************************************************
** IIOExt
**************************************************************************

**
** I/O APIs
**
@NoDoc
const mixin IIOExt : Ext
{
  **
  ** Read from an I/O handle.  The callback is invoked with the input stream
  ** and the callback's result is returned.  The input stream is guaranteed
  ** to be closed.  Raise an exception if the handle cannot be accessed
  ** as an input stream.
  **
  abstract Obj? read(Obj? handle, |InStream->Obj?| f)

  **
  ** Write to an I/O handle.  The callback is invoked with the output stream.
  ** The output stream is guaranteed to be closed.  Raise an exception if the
  ** handle cannot be accessed as an output stream.
  **
  abstract Obj? write(Obj? handle, |OutStream| f)
}

**************************************************************************
** ITaskExt
**************************************************************************

**
** Task APIs to run Axon in the background
**
@NoDoc
const mixin ITaskExt : Ext
{
  ** Get the currently running task
  abstract HxTask? cur(Bool checked := true)

  ** Run the given expression asynchronously in an ephemeral task.
  ** Return a future to track the asynchronous result.
  abstract Future run(Expr expr, Obj? msg := null)

  ** Update current task's progress info for debugging.  If not
  ** running in the context of a task, then this is a no op.
  abstract Void progress(Dict progress)

  ** Get or create an adjunct within the context of the current
  ** task.  If an adjunct is already attached to the task then return
  ** it, otherwise invoke the given function to create it.  Raise an
  ** exception if not running with the context of a task.
  abstract HxTaskAdjunct adjunct(|->HxTaskAdjunct| onInit)
}

**
** HxTask interface models the task record
**
@NoDoc
const mixin HxTask : Dict {}

**
** HxTaskAdjunct is used to bind a Fantom object as a dependency
** within the current task.  Adjuncts are initialized once on the
** first call to adjunct and receive a callback when the task is killed.
**
@NoDoc
const mixin HxTaskAdjunct
{
  ** Callback when task is killed. There is no guarantee which thread is
  ** used to make this callback, so implementations must ensure that
  ** any processing is thread-safe and non-blocking.
  virtual Void onKill() {}
}

**************************************************************************
** IHisExt
**************************************************************************

**
** Point historization APIs
**
@NoDoc
const mixin IHisExt : Ext
{
  **
  ** Read the history items stored for given point.  If span is
  ** null then all items are read, otherwise the span's inclusive
  ** start/exclusive end are used.  Leading and trailing items
  ** may be included.
  **
  abstract Void read(Dict pt, Span? span, Dict? opts, |HisItem| f)

  **
  ** Write history items to the given point.  The items must have
  ** have a matching timezone, value kind, and unit (or be unitless).
  ** Before writing the timestamps are normalized to 1sec or 1ms precision;
  ** items with duplicate normalized timestamps are removed.  If there is
  ** existing history data with a given timestamp then the new data overwrites
  ** the current value, or if the new item's value is [xeto::None.val]
  ** then that item is removed.
  **
  abstract Future write(Dict pt, HisItem[] items, Dict? opts := null)
}

**************************************************************************
** IPointExt
**************************************************************************

**
** Point extension is used to override writable points.
**
@NoDoc
const mixin IPointExt : Ext
{
  **
  ** Set a writable point's priority array value at the given level.
  ** Level must be 1 to 17 (where 17 represents default value).  The
  ** who parameter must be a non-empty string which represent debugging
  ** information about which user or application is writing to this
  ** priorirty array level.
  **
  abstract Future pointWrite(Dict point, Obj? val, Int level, Obj who, Dict? opts := null)

  **
  ** Get current state of a writable points priority array.  The result
  ** is a grid with 17 rows including a `level` and `val` column.
  **
  abstract Grid pointArray(Dict point)
}

**************************************************************************
** IConnExt
**************************************************************************

**
** Connector extension manages the roster of enabled connector libraries,
** connectors, and points.
**
@NoDoc
const mixin IConnExt : Ext
{
  ** List of installed connector libraries
  abstract HxConnExt[] exts()

  ** Lookup of installed connector library by name
  abstract HxConnExt? ext(Str name, Bool checked := true)

  ** List of connectors across all installed libraries
  abstract HxConn[] conns()

  ** Lookup of connector from any installed library
  abstract HxConn? conn(Ref id, Bool checked := true)

  ** Return if given id maps to a connector record
  abstract Bool isConn(Ref id)

  ** List of connector points across all installed libraries
  abstract HxConnPoint[] points()

  ** Lookup of connector point from any installed library
  abstract HxConnPoint? point(Ref id, Bool checked := true)

  ** Return if given id maps to a connector point record
  abstract Bool isPoint(Ref id)
}

**
** HxConnExt models a subtype of ConnExt which models a specific protocol
**
@NoDoc
const mixin HxConnExt
{
  ** Library dotted name
  abstract Str name()

  ** Model name used as prefix for tags and funcs such as "bacnet"
  abstract Str modelName()

  ** Display name to use for connector library
  abstract Str extDis()

  ** Legacy icon name to use for this connector type in Fresco UI
  abstract Str icon3()

  ** Tag name for the connector records such as `bacnetConn`
  abstract Str connTag()

  ** Tag name for the connector records such as `bacnetConnRef`
  abstract Str connRefTag()

  ** Number of configured connectors
  abstract Int numConns()

  ** Dict with markers for supported features: learn, cur, write, his
  abstract Dict connFeatures()
}

**
** HxConn models a connector record
**
@NoDoc
const mixin HxConn
{
  ** Parent connector extension
  abstract HxConnExt ext()

  ** Record id
  abstract Ref id()

  ** Current version of the record.
  ** This dict only represents the current persistent tags.
  ** It does not track transient changes such as `connStatus`.
  abstract Dict rec()

  ** Ping the connector
  abstract Future ping()

  ** Force connector closed
  abstract Future close()

  ** Make a learn request to the connector.  Future result is learn grid.
  abstract Future learnAsync(Obj? arg := null)

  ** Debug details
  abstract Str details()
}

**
** HxConnPoint models a connector point record
**
@NoDoc
const mixin HxConnPoint
{
  ** Parent connector library
  abstract Ext ext()

  ** Parent connector
  abstract HxConn conn()

  ** Record id
  abstract Ref id()

  ** Current version of the record.
  ** This dict only represents the current persistent tags.
  ** It does not track transient changes such as `connStatus`.
  abstract Dict rec()

  ** Debug details
  abstract Str details()
}

