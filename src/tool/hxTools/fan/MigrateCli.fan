//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   16 Dec 2026  Matthew Giannini  Creation
//

using auth
using util
using xeto
using haystack
using folio
using hx
using hxd

internal class MigrateCli : HxCli
{
  override Str name() { "migrate" }

  override Str summary() { "Migrate a daemon database to this version" }

  @Arg { help = "Runtime database directory" }
  File? dir

  override Int run()
  {
    // open the database without booting a runtime
    boot := HxdBoot("sys", dir)
    if (!boot.isSetup) return err("Database not found [$boot.dbDir.osPath]")

    printLine
    printLine("hx migrate [$boot.dir.osPath]")
    printLine

    Folio? db := null
    try
    {
      db = boot.initFolio
      HxMigrator(boot.dir, [MigrateTo_4_0_8()]).run(db, Log.get("migrate"))
    }
    catch (Err e)
    {
      e.trace
      return err("Migration failed")
    }
    finally db?.close

    printLine
    printLine("Success!")
    printLine
    return 0
  }
}

**************************************************************************
** HxMigrator
**************************************************************************

**
** HxMigrator runs migrations on one folio database before it is booted.
** The version of the last migration is stored in "migrate.props" as a
** peer of the "db/" directory.
**
@NoDoc class HxMigrator
{
  ** Make for directory which contains "db/" and the available migrations
  new make(File dir, HxMigration[] migrations, |This|? f := null)
  {
    this.dir = dir
    this.migrations = migrations
    f?.call(this)
  }

  ** Directory which contains "db/"
  const File dir

  ** Available migrations
  HxMigration[] migrations { private set }

  ** Run migrations from this version on, even if already migrated
  const Version? rerun

  ** Only run migrations before this version
  const Version? stopVer

  ** Last version migrated or zero if never migrated
  Version curVer()
  {
    if (!propsFile.exists) return Version("0.0.0")
    return Version(propsFile.readProps["version"] ?: "0.0.0")
  }

  ** Migrations which need to run in sorted order
  HxMigration[] todo()
  {
    cur := curVer
    return migrations.findAll |m|
    {
      if (stopVer != null && m.toVer >= stopVer) return false
      if (m.isRepeatable) return true
      return rerun != null ? m.toVer >= rerun : m.toVer > cur
    }.sort |a, b| { a.toVer <=> b.toVer }
  }

  ** Run the [todo] migrations.  If one raises an exception then the rest
  ** are not run, and it runs again the next time.
  Void run(Folio db, Log log)
  {
    todo.each |m|
    {
      log.info("Migrate to $m.toVer")
      m.migrate(db, log)
      finish(m)
    }
  }

  ** Save version, but a repeated migration must not move it back
  private Void finish(HxMigration m)
  {
    if (m.toVer <= curVer) return
    propsFile.writeProps(["ts":DateTime.now.toStr, "version":m.toVer.toStr])
  }

  private File propsFile() { dir + `migrate.props` }
}

**************************************************************************
** HxMigration
**************************************************************************

**
** HxMigration migrates a folio database to a specific version
**
@NoDoc abstract class HxMigration
{
  ** Version this migrates to
  abstract Version toVer()

  ** Run this migration every time, even if the database was already
  ** migrated to its version.  Use this when a restored backup must be
  ** migrated again.  It must only change data which still needs it.
  virtual Bool isRepeatable() { false }

  ** Run the migration
  abstract Void migrate(Folio db, Log log)
}

**************************************************************************
** MigrateTo_4_0_8
**************************************************************************

**
** Prior to 4.0.8 the password database stored the SCRAM salted password.
** Convert every user to the keys returned by `auth::ScramKey.toSecret`.
** The login code can't read the old format, so this is repeatable to
** convert the users in a restored backup.
**
internal class MigrateTo_4_0_8 : HxMigration
{
  override const Version toVer := Version("4.0.8")

  override Bool isRepeatable() { true }

  override Void migrate(Folio db, Log log)
  {
    count := 0
    db.readAllList(Filter.has("user")).each |rec|
    {
      userAuth := rec["userAuth"] as Dict
      if (userAuth == null || userAuth["scheme"] != "scram") return

      stored := db.passwords.get(rec.id.id)
      if (stored == null || stored.startsWith("scram:")) return
      try
      {
        db.passwords.set(rec.id.id, ScramVerifier.fromSaltedPassword(Buf.fromBase64(stored), userAuth->hash).encode)
        count++
      }
      catch (Err e)
      {
        log.err("Cannot convert password for user $rec.id.id.toCode, set a new one: $e.msg")
      }
    }
    log.info("Converted $count user passwords")
  }
}
