//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   9 Dec 2026  Brian Frank  Creation
//

using xeto
using haystack
using hx

**
** Mounts "/user/" with a dir for each user by username, such as for
** their prefs.  A user may access only their own dir, and a superuser
** every dir.
**
internal const class UserMount : LocalMount
{
  new make(FileExt ext, Dict config) : super(ext, config) {}

  ** The owner of the dir, else the standard checks for a superuser
  override Bool allowed(Uri uri, Str mode)
  {
    user := cx.user
    if (uri.path.first == user.username && !user.isGuest) return true
    return user.isSu && super.allowed(uri, mode)
  }
}
