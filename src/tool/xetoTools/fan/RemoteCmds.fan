//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   25 Apr 2026  Brian Frank  Creation
//

using util
using xeto
using haystack
using xetom
using xetodoc


**
** Base class for doc commands
**
internal abstract class RemoteCmd : XetoCmd
{
  XetoEnv env() { XetoEnv.cur }

  RemoteRepoRegistry registry() { env.remoteRepos }
}

**************************************************************************
** RepoRemoteCmd
**************************************************************************

**
** RepoRemoteCmd handles standard logic to -repo or -r option
**
internal abstract class RepoRemoteCmd : RemoteCmd
{
  @Opt { help = "Name of remote repo (if not default)"; aliases = ["r"] }
  Str? repo

  ** Get name for repo safely for error reporting
  Str getRepoName()
  {
    if (repo == null)
      return registry.def(false)?.name ?: "---"
    else
      return repo
  }

  ** Get the repo from option or default
  RemoteRepo getRepo()
  {
    if (repo == null)
      return registry.def
    else
      return registry.get(repo)
  }
}

**************************************************************************
** RemoteListCmd
**************************************************************************

internal class RemoteListCmd : RemoteCmd
{
  override Str cmdName() { "remote-list" }

  override Str[] aliases() { ["rl"] }

  override Str summary() { "List configured remote repos in registry" }

  @Opt { help = "Include pathDir in the listing" }
  Bool pathDir

  override Int usage(OutStream out := Env.cur.out)
  {
    super.usage(out)
    out.printLine("Examples:")
    out.printLine("  xeto remote-list  // list the configured remote repos")
    out.printLine("  xeto rl           // use command alias")
    out.printLine("  xeto rl -pathDir  // include where config is defined in path")
    return 1
  }

  override Int run()
  {
    repos := registry.list

    table := Obj[,]

    header := ["name", "uri", "authToken"]
    if (pathDir) header.add("pathDir")
    header.add("notes")
    table.add(header)

    repos.each |r, i|
    {
      notes := i == 0 ? "default" : ""
      authToken := r.authTokenEnvName
      row := [r.name, r.uri.toStr, authToken]
      if (pathDir) row.add(r.pathDir.osPath)
      row.add(notes)
      table.add(row)
    }

    Console.cur.table(table)
    return 0
  }
}

**************************************************************************
** RemoteAddCmd
**************************************************************************

internal class RemoteAddCmd : RemoteCmd
{
  override Str cmdName() { "remote-add" }

  override Str[] aliases() { ["ra"] }

  override Str summary() { "Configure a new remote repo in registry" }

  @Arg { help = "Name used to uniquely identify the repo in operations" }
  Str? name

  @Arg { help = "URI for the repo endpoint" }
  Str? uri

  @Opt { help = "Specify config dir in path (default is workDir)" }
  File? pathDir

  override Int usage(OutStream out := Env.cur.out)
  {
    super.usage(out)
    n := cmdName
    out.printLine("Examples:")
    out.printLine("  xeto remote-add acme https://acme.com/")
    return 1
  }

  override Int run()
  {
    try
    {
      meta := Str:Obj[:]

      opts := Str:Obj[:]
      opts.setNotNull("pathDir", pathDir)

      r := registry.add(name, uri.toUri, Etc.dictFromMap(meta), Etc.dictFromMap(opts))
      return ok("Added $r.name.toCode")
    }
    catch (Err e)
    {
      return err("Remove failed", e)
    }
  }
}

**************************************************************************
** RemoteRemoveCmd
**************************************************************************

internal class RemoteRemoveCmd : RemoteCmd
{
  override Str cmdName() { "remote-remove" }

  override Str[] aliases() { ["rr"] }

  override Str summary() { "Remove a remote repo from registry" }

  @Arg { help = "Name of repo to remove" }
  Str? name

  @Opt { help = "Allow remove from any dir in path (workDir only by default)" }
  Bool anyPathDir

  override Int run()
  {
    try
    {
      opts := Str:Obj[:]
      opts.setNotNull("anyPathDir", Marker.fromBool(anyPathDir))

      registry.remove(name, Etc.dictFromMap(opts))
      return ok("Removed [$name]")
    }
    catch (Err e)
    {
      return err("Remove failed [$name]", e)
    }
  }
}

**************************************************************************
** RemotePingCmd
**************************************************************************

internal class RemotePingCmd : RepoRemoteCmd
{
  override Str cmdName() { "remote-ping" }

  override Str[] aliases() { ["rp"] }

  override Str summary() { "Ping a remote repo to ensure connectivity" }

  override Int usage(OutStream out := Env.cur.out)
  {
    super.usage(out)
    out.printLine("Examples:")
    out.printLine("  xeto remote-ping  // ping default remote repo")
    out.printLine("  xeto rp           // using command alias")
    out.printLine("  xeto rp -r acme   // ping remote repo named 'acme'")
    return 1
  }

  override Int run()
  {
    try
    {
      repo := getRepo
      s := repo.open
      try
      {
        meta := s.ping
        ok("Ping success [$repo.name]")
        Etc.dictDump(meta)
      }
      finally s.close
      return 0
    }
    catch (Err e)
    {
      return err("Ping failed [$getRepoName]", e)
    }
  }
}

**************************************************************************
** RemoteSearchCmd
**************************************************************************

internal class RemoteSearchCmd : RepoRemoteCmd
{
  override Str cmdName() { "remote-search" }

  override Str[] aliases() { ["rs"] }

  override Str summary() { "Search the libs of remote repo" }

  @Arg { help = "Query string for libs to search" }
  Str? query

  override Int usage(OutStream out := Env.cur.out)
  {
    super.usage(out)
    out.printLine("Examples:")
    out.printLine("  xeto remote-search foo  // search for 'foo' in default remote repo")
    out.printLine("  xeto rs foo             // using command alias")
    out.printLine("  xeto rs -r acme foo     // search for 'foo' in repo named 'acme'")
    return 1
  }

  override Int run()
  {
    try
    {
      repo := getRepo
      req  := RemoteRepoSearchReq(query)
      s    := repo.open
      RemoteRepoSearchRes? res
      try
        res = s.search(req)
      finally
        s.close

      table := Obj[,]
      table.add(["name", "latest", "stable", "doc"])
      res.libs.each |lib|
      {
        table.add([lib.lib, lib.latestVersion.toStr, lib.latestStable?.toStr ?: "-", lib.doc])
      }
      Console.cur.table(table)

      ok("Search success [$repo.name, ${matchesStr(res)}]")
      return 0
    }
    catch (Err e)
    {
      return err("Search failed [$getRepoName]", e)
    }
  }

  ** Report the returned count against the total when the server knows it
  private Str matchesStr(RemoteRepoSearchRes res)
  {
    if (res.total != null) return "showing $res.libs.size of $res.total matches"
    return "$res.libs.size matches" + (res.more ? " (more available)" : "")
  }
}

**************************************************************************
** RemoteVersionsCmd
**************************************************************************

internal class RemoteVersionsCmd : RepoRemoteCmd
{
  override Str cmdName() { "remote-versions" }

  override Str[] aliases() { ["rv"] }

  override Str summary() { "Read version details from remote repo" }

  @Arg { help = "Lib name or name-version to query" }
  Str? name

  @Opt { help = "Max number to query" }
  Int limit := 1

  @Opt { help = "Version constraints" }
  Str? versions

  override Int usage(OutStream out := Env.cur.out)
  {
    super.usage(out)
    out.printLine("Examples:")
    out.printLine("  xeto remote-verions foo      // all versions of foo")
    out.printLine("  xeto rv foo                  // using command alias")
    out.printLine("  xeto rv foo -r acme          // from repo named 'acme'")
    out.printLine("  xeto rv foo -limit 10        // increase limit to 10")
    out.printLine("  xeto rv foo -versions 3.1.x  // match version constraints")
    out.printLine("  xeto rv foo-3.1.x            // convenience for above")
    return 1
  }

  override Int run()
  {
    try
    {
      repo := getRepo
      arg  := LibDependArg(name)
      n    := arg.name
      c    := arg.constraints
      opts := Etc.dict2x("limit", limit, "versions", c)
      s    := repo.open
      LibVersion[]? vers
      try
        vers = s.versions(n, opts)
      finally
        s.close

      table := Obj[,]
      table.add(["name", "version", "depends"])
      vers.each |x|
      {
        table.add([x.name, x.version.toStr, x.depends.join(", ")])
      }
      Console.cur.table(table)

      ok("Versions success [$repo.name, $vers.size versions]")
      return 0
    }
    catch (Err e)
    {
      return err("Versions failed [$getRepoName]", e)
    }
  }
}

**************************************************************************
** RemoteLoginCmd
**************************************************************************

internal class RemoteLoginCmd : RepoRemoteCmd
{
  override Str cmdName() { "remote-login" }

  override Str summary() { "Configure a remote repo bearer token in fan.props" }

  @Opt { help = "Configure token for type of repos"; aliases=["t"] }
  Str? type

  override Int usage(OutStream out := Env.cur.out)
  {
    super.usage(out)
    out.printLine("Examples:")
    out.printLine("  xeto remote-login            // configure token for default repo")
    out.printLine("  xeto remote-login -r acme    // configure token for repo named 'acme'")
    out.printLine("  xeto remote-login -t github  // configure default token to use for all github repos")
    return 1
  }

  override Int run()
  {
    try
    {
      name := type ?: getRepo.name

      val := Env.cur.promptPassword("Enter $name token> ").trim
      if (val.isEmpty) return err("Cancelled")

      key := env.remoteRepos.saveAuthToken(name, val)

      ok("Login success [$key]")
      return 0
    }
    catch (Err e)
    {
      return err("Login failed [$getRepoName]", e)
    }
  }
}

**************************************************************************
** RemoteLogoutCmd
**************************************************************************

internal class RemoteLogoutCmd : RepoRemoteCmd
{
  override Str cmdName() { "remote-logout" }

  override Str summary() { "Remove a remote repo bearer token from fan.props" }

  @Opt { help = "Configure token for type of repos"; aliases=["t"] }
  Str? type

  override Int usage(OutStream out := Env.cur.out)
  {
    super.usage(out)
    out.printLine("Examples:")
    out.printLine("  xeto remote-logout            // remove token for default repo")
    out.printLine("  xeto remote-logout -r acme    // remove token for repo named 'acme'")
    out.printLine("  xeto remote-logout -t github  // remove default token to use for all github repos")
    return 1
  }

  override Int run()
  {
    try
    {
      name := type ?: getRepoName

      key  := env.remoteRepos.saveAuthToken(name, null)

      ok("Logout success [$key]")
      return 0
    }
    catch (Err e)
    {
      return err("Login failed [$getRepoName]", e)
    }
  }
}

**************************************************************************
** RemoteFetchCmd
**************************************************************************

internal class RemoteFetchCmd : RepoRemoteCmd
{
  override Str cmdName() { "remote-fetch" }

  override Str[] aliases() { ["rf"] }

  override Str summary() { "Download lib without installing it" }

  @Arg { help = "Lib name or name-version to query" }
  Str? name

  @Opt { help = "Directory to download to" }
  File? dir

  override Int usage(OutStream out := Env.cur.out)
  {
    super.usage(out)
    out.printLine("Examples:")
    out.printLine("  xeto remote-fetch foo     // fetch latest version of foo to cwd")
    out.printLine("  xeto rf foo               // using command alias")
    out.printLine("  xeto rf foo-1.2.3         // fetch specific version of foo")
    out.printLine("  xeto rf foo -dir someDir  // fetch to a specific directory")
    return 1
  }

  override Int run()
  {
    try
    {
      repo := getRepo
      arg  := LibVerArg(name)
      n    := arg.name

      // one session resolves the version and fetches
      s := repo.open
      Buf? buf
      Version? v
      try
      {
        v = arg.version ?: s.latest(n).version
        buf = s.fetch(n, v)
      }
      finally s.close

      // write to file
      fileName := "${n}-${v}.xetolib"
      file := dir == null ? File(fileName.toUri) : dir.uri.plusSlash.plusName(fileName).toFile
      file.out.writeBuf(buf).close

      // print success
      size := file.size.toLocale("B")
      ok("Fetched [$file.osPath, $size]")
      return 0
    }
    catch (Err e)
    {
      return err("Fetch failed [$getRepoName $name]", e)
    }
  }
}

**************************************************************************
** LibArgs
**************************************************************************

** Parse "lib" or "lib-1.2.3" formats
internal const class LibVerArg
{
  new make(Str s)
  {
    dash := s.index("-")
    if (dash == null)
    {
      this.name = s
    }
    else
    {
      this.name    = s[0..<dash]
      this.version = Version.fromStr(s[dash+1..-1])
    }
  }

  const Str name
  const Version? version // null if no dash
}

** Parse "lib" or "lib-3.x.x" formats
internal const class LibDependArg
{
  new make(Str s)
  {
    this.depend      = LibDepend.parse(s, '-')
    this.name        = depend.name
    this.constraints = s.index("-") == null ? null : depend.versions
  }

  const Str name
  const LibDepend depend
  const LibDependVersions? constraints  // null if no dash
}

