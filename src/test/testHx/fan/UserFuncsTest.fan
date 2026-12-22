//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   10 Dec 2026  Brian Frank  Creation
//

using xeto
using haystack
using hx

**
** UserFuncsTest
**
class UserFuncsTest : HxTest
{
  @HxTestProj
  Void testCur()
  {
    alice := addUser("alice", "a-pass", ["userRole":"op"])
    verifyEq(alice.meta.has("userAuth"), true)
    verifyEq(alice.clientMeta.has("userAuth"), false)
    verifyDictEq(evalAs(alice, "userCur()"), alice.clientMeta)
  }

  @HxTestProj
  Void testPrefs()
  {
    alice := addUser("alice", "a-pass", ["userRole":"op"])
    bob   := addUser("bob",   "b-pass", ["userRole":"op"])

    // no prefs yet
    verifyPrefs(alice, Etc.dict0)

    // write and read back
    verifyDictEq(evalAs(alice, Str<|userPrefsWrite({editor:{editMode:"vim"}, theme:"dark"})|>), ["editor":Etc.dict1("editMode", "vim"), "theme":"dark"])
    verifyPrefs(alice, ["editor":Etc.dict1("editMode", "vim"), "theme":"dark"])

    // write replaces all prefs
    evalAs(alice, Str<|userPrefsWrite({theme:"light"})|>)
    verifyPrefs(alice, ["theme":"light"])

    // each user has their own prefs
    verifyPrefs(bob, Etc.dict0)
  }

  Void verifyPrefs(User user, Obj expect)
  {
    verifyDictEq(evalAs(user, "userPrefsRead()"), expect)
  }

  Obj? evalAs(User user, Str expr) { makeContext(user).eval(expr) }
}
