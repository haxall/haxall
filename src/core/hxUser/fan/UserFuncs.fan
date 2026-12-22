//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   10 Dec 2026  Brian Frank  Creation
//

using xeto
using haystack
using axon
using hx

** User Axon functions
const class UserFuncs
{
  ** Read user rec Dict for current session user without the password hash
  @Api @Axon
  static Dict userCur() { Context.cur.user.clientMeta }

  ** Read the prefs of the current user, or empty dict if none
  @Api @Axon
  static Dict userPrefsRead()
  {
    cx := Context.cur
    file := prefsFile(cx)
    if (!file.exists) return Etc.dict0
    return cx.ns.io.readXeto(file.readAllStr)
  }

  ** Write the prefs of the current user
  @Api @Axon
  static Dict userPrefsWrite(Dict prefs)
  {
    cx := Context.cur
    prefsFile(cx).out.print(cx.ns.io.writeXetoToStr(prefs)).close
    return prefs
  }

  ** Prefs file of the user in the "/user/" mount
  private static File prefsFile(Context cx)
  {
    cx.sys.file.resolve(`/user/${cx.user.username}/prefs.xeto`)
  }
}
