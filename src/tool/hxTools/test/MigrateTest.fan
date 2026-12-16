//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   16 Dec 2026  Matthew Giannini  Creation
//

using auth
using xeto
using haystack
using folio
using hxd
using hxUser

**
** MigrateTest
**
class MigrateTest : Test
{

//////////////////////////////////////////////////////////////////////////
// Cli
//////////////////////////////////////////////////////////////////////////

  Void testCli()
  {
    dir := tempDir + `demo/`
    verifyEq(MigrateCli { it.dir = dir }.run, 1)
    verifyEq(dir.exists, false)

    // new users are stored with keys
    db    := open(dir)
    alice := UserUtil.addUser(db, "alice", "a-pass", [:]).meta
    bob   := UserUtil.addUser(db, "bob", "b-pass", ["disabled":Marker.val]).meta
    bad   := UserUtil.addUser(db, "bad", "x-pass", [:]).meta
    hmac  := UserUtil.addUser(db, "hmac", "h-pass", [:]).meta
    none  := UserUtil.addUser(db, "none", "n-pass", [:]).meta
    aKeys := db.passwords.get(alice.id.id)
    bKeys := db.passwords.get(bob.id.id)
    verify(aKeys.startsWith("scram:"))

    // setup old, malformed, non-scram, missing, and non-user passwords
    aOld := toOld(alice, "a-pass")
    db.passwords.set(alice.id.id, aOld)
    db.passwords.set(bob.id.id, toOld(bob, "b-pass"))
    db.passwords.set(bad.id.id, "bad-value-x")
    db.commit(Diff(hmac, ["userAuth":Etc.dict2("scheme", "hmac", "hash", "SHA-1")]))
    db.passwords.set(hmac.id.id, aOld)
    db.passwords.remove(none.id.id)
    db.passwords.set("conn", aOld)
    db.close

    // migrate, the second time does nothing
    2.times
    {
      verifyEq(MigrateCli { it.dir = dir }.run, 0)
      verifyEq((dir + `migrate.props`).readProps["version"], "4.0.8")
      db = open(dir)
      verifyEq(db.passwords.get(alice.id.id), aKeys)
      verifyEq(db.passwords.get(bob.id.id), bKeys)
      verifyEq(db.passwords.get(bad.id.id), "bad-value-x")
      verifyEq(db.passwords.get(hmac.id.id), aOld)
      verifyEq(db.passwords.get(none.id.id), null)
      verifyEq(db.passwords.get("conn"), aOld)
      db.close
    }

    // restored backup
    db = open(dir)
    db.passwords.set(alice.id.id, aOld)
    db.close
    verifyEq(MigrateCli { it.dir = dir }.run, 0)
    db = open(dir)
    verifyEq(db.passwords.get(alice.id.id), aKeys)
    db.close
  }

  private Folio open(File dir) { HxdBoot("test", dir).initFolio }

  ** Value which older versions stored
  private Str toOld(Dict rec, Str pass)
  {
    ScramKey.fromAuthMsg(UserUtil.dictToAuthMsg(rec->userAuth)).toSaltedPassword(pass)
  }

//////////////////////////////////////////////////////////////////////////
// Migrator
//////////////////////////////////////////////////////////////////////////

  Void testMigrator()
  {
    a := TestMigration("4.0.8", true)
    b := TestMigration("4.0.9")
    c := TestMigration("4.0.10")
    db := open(tempDir)
    try
    {
      // only newer versions run unless repeatable
      verifyMigrator(db, [b, a], "4.0.8, 4.0.9", "4.0.9")
      verifyMigrator(db, [b, a], "4.0.8", "4.0.9")
      verifyMigrator(db, [c, b, a], "4.0.8, 4.0.10", "4.0.10")

      // options
      verifyMigrator(db, [a, b, c], "4.0.8, 4.0.9, 4.0.10", "4.0.10", Version("4.0.9"))
      verifyMigrator(db, [a, b, c], "4.0.8, 4.0.9", "4.0.10", Version("4.0.9"), Version("4.0.10"))
      verifyMigrator(db, [a, b, c], "", "4.0.10", null, Version("4.0.8"))

      // failure stops and runs again next time
      d := TestMigration("4.0.11")
      e := TestMigration("4.0.12")
      d.fail = true
      verifyErr(UnsupportedErr#) { verifyMigrator(db, [a, d, e], "", "") }
      verifyEq(HxMigrator(tempDir, [,]).curVer, Version("4.0.10"))
      d.fail = false
      verifyMigrator(db, [a, d, e], "4.0.8, 4.0.11, 4.0.12", "4.0.12")
    }
    finally db.close
  }

  private Void verifyMigrator(Folio db, TestMigration[] list, Str expect, Str ver, Version? rerun := null, Version? stopVer := null)
  {
    ran := Str[,]
    list.each |m| { m.ran = ran }
    m := HxMigrator(tempDir, list) { it.rerun = rerun; it.stopVer = stopVer }
    m.run(db, Log("test", false) { it.level = LogLevel.silent })
    verifyEq(ran.join(", "), expect)
    verifyEq(m.curVer, Version(ver))
  }
}

**************************************************************************
** TestMigration
**************************************************************************

internal class TestMigration : HxMigration
{
  new make(Str ver, Bool repeatable := false)
  {
    this.toVer = Version(ver)
    this.isRepeatable = repeatable
  }

  override const Version toVer
  override const Bool isRepeatable
  Str[] ran := [,]
  Bool fail := false

  override Void migrate(Folio db, Log log)
  {
    ran.add(toVer.toStr)
    if (fail) throw UnsupportedErr("test")
  }
}
