//
// Copyright (c) 2021, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//    3 Oct 2009  Brian Frank        Creation
//   22 Mar 2011  Brian Frank        Rename Permissions -> User
//    3 Jan 2016  Brian Frank        Refactor for 3.0
//    5 Feb 2020  Matthew Giannini   User is a Person
//    8 Jan 2021  Matthew GIannini   User is *not* a Person (removed Person API)
//   25 May 2021  Brian Frank        Haxall copy
//

using concurrent
using xeto
using haystack
using folio

**
** User account
**
@Js
const mixin User
{
  ** Ref identifier
  abstract Ref id()

  ** Username identifier
  abstract Str username()

  ** User meta data as Haystack dict
  abstract Dict meta()

  ** User meta that is safe to send to a client: no password hash or salt
  @NoDoc Dict clientMeta() { Etc.dictRemove(meta, "userAuth") }

  ** Display string for user
  abstract Str dis()

  ** Does this user have superuser permissions
  abstract Bool isSu()

  ** Does this user have admin permissions
  abstract Bool isAdmin()

  ** Does this user have an associated email address
  abstract Bool hasEmail()

  ** Email address if configured
  abstract Str? email(Bool checked := true)

  ** User timezone
  @NoDoc abstract TimeZone tz()

  ** User record modified time
  @NoDoc abstract DateTime mod()

  ** Is this the special guest user for public context
  @NoDoc virtual Bool isGuest() { false }

  ** Is this user account disabled
  @NoDoc Bool isDisabled()
  {
    // check disabled flag
    if (meta.has("disabled")) return true

    // check expired
    expires := meta["expires"] as Date
    if (expires == null) return false
    return Date.today >= expires
  }

  ** Access control APIs
  @NoDoc abstract UserAccess access()
}

**************************************************************************
** Session
**************************************************************************

**
** User authentication session
**
@Js
const mixin UserSession
{
  ** A unique session identifier that does not expose the session key.
  @NoDoc abstract Ref id()

  ** Unique session key
  abstract Str key()

  ** Attestation session key used as secondary verification of cookie key
  abstract Str attestKey()

  ** Authenticated user associated with the sesssion
  abstract User user()

  ** Authenticated username associated with the session
  Str username() { user.username }

  ** Session metadata
  @NoDoc abstract Dict meta()

  ** The client's remote address. The default implementation uses the `remoteAddr`
  ** tag of the meta, or returns `unknown` if not specified.
  @NoDoc virtual Str remoteAddr() { meta["remoteAddr"] ?: "unknown" }

  ** User agent of the client. The default implementation use the `userAgent` tag
  ** of the meta, or returns `unknown` if not specified.
  @NoDoc virtual Str userAgent() { meta["userAgent"] ?: "unknown" }

  ** Session creation time
  @NoDoc abstract DateTime created()

  ** Get the system ticks when the session was last touched
  @NoDoc abstract Int touched()

  ** Touch this session to update its usage. If the user is non-null
  ** the user is updated for the session. It is an error to change
  ** users for a session.
  @NoDoc abstract Void touch(User? user)

  ** How long before this session times out due to inactivity.
  @NoDoc abstract Duration lease()

  ** Is the session expired
  @NoDoc abstract Bool isExpired(Duration now)

  ** Is this a cluster session
  @NoDoc virtual Bool isCluster() { meta.has("cluster") }

  ** Is this a web session
  @NoDoc virtual Bool isWeb() { meta.has("web") }

  ** Is this a fixed lease session
  @NoDoc virtual Bool isFixedLease() { meta.has("fixedLease") }

  ** Stash allows you to stash information on the UserSession
  ** for the duration of the session. The keys of the map must
  ** be Str, and should be scoped by pod to avoid naming collisions.
  @NoDoc abstract ConcurrentMap stash()
}

**************************************************************************
** UserAccess
**************************************************************************

@Js @NoDoc
const mixin UserAccess
{
  ** Can the given user override level 1, 8, or 17 (relinquish default)
  abstract Bool canPointWriteAtLevel(Int level)

  ** Allow action/func name for given user
  abstract Bool allow(Str action)
}

