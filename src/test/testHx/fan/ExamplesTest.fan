//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   16 Dec 2026  Brian Frank  Creation
//

using markdown
using xeto
using xetom
using haystack
using axon
using hx

**
** ExamplesTest checks the code examples of every installed lib: the
** examples in its func docs and in the markdown of its skills.
**
** An Axon example must parse and every func it calls must exist.
** A Xeto example must compile.  The words after the language of a
** fenced block change how it is checked:
**   - 'xeto slots': slots without their spec
**   - 'xeto value': one value without a name
**
** An indented block in a func doc is Axon.  Put anything else, such
** as a format or output, in a fenced block with no language.
**
** The Axon examples of the libs in `run` are also evaluated in a test
** project that `ExampleRunner` fills with fixture recs and files:
**   - an example must evaluate without an error
**   - if every line has '>>' then each line must evaluate to the
**     value after it
**   - an example is not evaluated if it calls a func that the project
**     does not have or a func in `ExampleRunner.norun`
**
** Run with a lib name to list every failure of that lib:
**
**   fan testHx::ExamplesTest hx.io
**
class ExamplesTest : HxTest
{

//////////////////////////////////////////////////////////////////////////
// Test
//////////////////////////////////////////////////////////////////////////

  Void test()
  {
    ns := XetoEnv.cur.createInstalledNamespace
    libs := ns.libs.findAll |lib| { !todo.contains(lib.name) }
    errs := ExampleChecker(ns).checkLibs(libs)
    errs.each |err| { echo(err) }
    verifyEq(errs.size, 0)
  }

  ** Libs with examples that do not pass yet
  static const Str[] todo := [
    "axon",
    "hx",
    "hx.ai",
    "hx.arcbeam",
    "hx.axonsh",
    "hx.energystar",
    "hx.his",
    "hx.hiskit",
    "hx.hvac",
    "hx.math",
    "hx.obix",
    "hx.point",
    "hx.task",
    "hx.xeto",
    "hx.xml",
    "ion",
  ]

//////////////////////////////////////////////////////////////////////////
// Run
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testRun()
  {
    checker := ExampleChecker(XetoEnv.cur.createInstalledNamespace)
    runner  := ExampleRunner(this, checker)
    errs    := Str[,]
    run.each |name|
    {
      lib := checker.ns.lib(name, false)
      if (lib == null) return
      addLib(name)
      runner.onLibs
      checker.read(lib).each |x|
      {
        msg := runner.run(x)
        if (msg != null) errs.add(x.err(msg))
      }
    }
    errs.each |err| { echo(err) }
    echo("Examples run: $runner.numRun, not run: $runner.numSkipped")
    verifyEq(errs.size, 0)
  }

  ** Libs with examples that are evaluated
  static const Str[] run := [
    "hx.io",
  ]

//////////////////////////////////////////////////////////////////////////
// Harness
//////////////////////////////////////////////////////////////////////////

  @HxTestProj
  Void testHarness()
  {
    runner := ExampleRunner(this, ExampleChecker(XetoEnv.cur.createInstalledNamespace))
    addLib("hx.io")
    runner.onLibs

    // results
    verifyRun(runner, """readAll(site).size  >>  2""", null)
    verifyRun(runner, """readAll(site).size  >>  3""", "expected 3")
    verifyRun(runner, """"a-b".replace("-", "")  >>  "ab"\n[1, 2].size  >>  2""", null)

    // fixture variables and files
    verifyRun(runner, """grid.size""", null)
    verifyRun(runner, """ioReadCsv(`io/data.csv`).size""", null)
    verifyRun(runner, """ioReadStr(`io/missing.txt`)""", "IOErr")

    // mistakes that parse and resolve
    verifyRun(runner, """ioReadCsv(`io/sites.csv`).map(row => diff(null, {dis: row->name}, {add})).commit""", "Err")
    verifyRun(runner, """ioReadCsv(`io/sites.csv`).toRecList.map(row => row->sqft)""", "UnknownNameErr")
    verifyRun(runner, """ioEachCsv(`io/data.csv`, (cells, num) => echo(cells))""", "ArgErr")
    verifyRun(runner, """ioReadZinc(`io/data.zinc`)  /  grid.ioWriteZinc(`io/out.zinc`)""", "Unsupported")

    // not run
    verifyRun(runner, """ioHttp(`http://example.com/`, "GET", null, null, (code, headers, body) => code)""", null)
    verifyRun(runner, """notInProj(3)""", null)
  }

  ** Verify the error of running an Axon example contains the text, or no error
  private Void verifyRun(ExampleRunner runner, Str src, Str? expected)
  {
    msg := runner.run(CodeExample("test", "axon", Str#.emptyList, src))
    if (expected == null) verifyNull(msg)
    else verify(msg != null && msg.contains(expected), "$src: $msg")
  }

//////////////////////////////////////////////////////////////////////////
// Main
//////////////////////////////////////////////////////////////////////////

  ** List the failures of the given libs, or of every lib installed
  static Int main(Str[] args)
  {
    ns := XetoEnv.cur.createInstalledNamespace
    libs := args.isEmpty ? ns.libs : args.map |n->Lib| { ns.lib(n) }
    checker := ExampleChecker(ns)
    total := 0
    libs.each |Lib lib|
    {
      errs := checker.checkLibs([lib])
      num := checker.read(lib).size
      if (num == 0) return
      errs.each |err| { echo(err) }
      echo("$lib.name: $num examples, $errs.size failed")
      total += errs.size
    }
    return total == 0 ? 0 : 1
  }

}

**************************************************************************
** CodeExample
**************************************************************************

**
** CodeExample is one block of code from a func doc or a skill
**
const class CodeExample
{
  ** Constructor
  new make(Str loc, Str lang, Str[] words, Str src)
  {
    this.loc   = loc
    this.lang  = lang
    this.words = words
    this.src   = src
  }

  ** Func qname or skill file with the first line of the code
  const Str loc

  ** Language: "axon" or "xeto"
  const Str lang

  ** Words after the language of a fenced block
  const Str[] words

  ** Source code
  const Str src

  ** Error message for this example
  Str err(Str msg) { "$loc: $msg" }
}

**************************************************************************
** ExampleChecker
**************************************************************************

**
** ExampleChecker reads and checks the examples of a lib
**
class ExampleChecker
{
  ** Constructor
  new make(Namespace ns) { this.ns = ns }

  ** Namespace to resolve funcs and specs
  const Namespace ns

//////////////////////////////////////////////////////////////////////////
// Check
//////////////////////////////////////////////////////////////////////////

  ** Check every example of the libs and return the error messages
  Str[] checkLibs(Lib[] libs)
  {
    errs := Str[,]
    libs.each |lib|
    {
      read(lib).each |x|
      {
        msg := check(x)
        if (msg != null) errs.add(x.err(msg))
      }
    }
    return errs
  }

  ** Check one example and return the error message or null
  Str? check(CodeExample x)
  {
    try
      return x.lang == "axon" ? checkAxon(x) : checkXeto(x)
    catch (Err e)
      return e.toStr.splitLines.first
  }

//////////////////////////////////////////////////////////////////////////
// Axon
//////////////////////////////////////////////////////////////////////////

  private Str? checkAxon(CodeExample x)
  {
    unknown := calls(stripResults(x.src)).findAll |n| { !isFunc(n) }
    return unknown.isEmpty ? null : "Unknown func: " + unknown.join(", ")
  }

  ** Names of the funcs an Axon example calls but does not define
  Str[] calls(Str src)
  {
    defs  := Str:Str[:]
    calls := Str[,]
    walk(parseAxon(src).encode, defs, calls, Str[,])
    return calls.unique.findAll |n| { !defs.containsKey(n) }
  }

  ** Names of the variables an Axon example uses but does not define
  Str[] freeVars(Str src)
  {
    defs := Str:Str[:]
    vars := Str[,]
    walk(parseAxon(src).encode, defs, Str[,], vars)
    return vars.unique.findAll |n| { !defs.containsKey(n) }
  }

  ** Parse as one expr, or as the exprs of a block
  static Expr parseAxon(Str src)
  {
    try
      return axon::Parser(src.in).parse
    catch (Err e)
      return axon::Parser("do\n$src\nend".in).parse
  }

  ** Strip the result that follows ">>" from each line
  static Str stripResults(Str src)
  {
    src.splitLines.map |line->Str|
    {
      i := line.index(resultSep)
      return i == null ? line : line[0..<i]
    }.join("\n")
  }

  ** Find the names defined, the funcs called, and the variables
  ** used in an encoded expr
  private Void walk(Obj? x, Str:Str defs, Str[] calls, Str[] vars)
  {
    if (x is List) { ((List)x).each |v| { walk(v, defs, calls, vars) }; return }
    dict := x as Dict
    if (dict == null) return
    func := dict["func"] as Dict
    if (func != null) calls.addNotNull(func["name"] ?: func["topName"])
    if (dict["type"] == "var") vars.add(dict->name)
    if (dict["type"] == "def") defs[dict->name] = dict->name
    if (dict.has("errVarName")) defs[dict->errVarName] = dict->errVarName
    (dict["params"] as List)?.each |Dict p| { defs[p->name] = p->name }
    dict.each |v, n| { if (n != "func") walk(v, defs, calls, vars) }
  }

  ** Is the name or qname a func of the namespace
  Bool isFunc(Str name)
  {
    funcs.getOrAdd(name) |->Bool|
    {
      if (!name.contains("::")) return ns.libs.any |lib| { lib.funcs.has(name) }
      lib := ns.lib(XetoUtil.qnameToLib(name), false)
      return lib != null && lib.funcs.has(XetoUtil.qnameToName(name))
    }
  }

//////////////////////////////////////////////////////////////////////////
// Xeto
//////////////////////////////////////////////////////////////////////////

  private Str? checkXeto(CodeExample x)
  {
    ns.io.readAst(wrapXeto(x), Etc.dict0)
    return null
  }

  ** Wrap a fragment so that it parses as a spec
  private static Str wrapXeto(CodeExample x)
  {
    if (x.words.contains("slots")) return "Example: Dict {\n$x.src\n}"
    if (x.words.contains("value")) return "Example: Dict { v:\n$x.src\n}"
    return x.src
  }

//////////////////////////////////////////////////////////////////////////
// Read
//////////////////////////////////////////////////////////////////////////

  ** Read the examples of a lib
  CodeExample[] read(Lib lib)
  {
    acc := CodeExample[,]
    lib.funcs.list.each |func| { readFunc(func, acc) }
    if (lib.files.isSupported) lib.files.list.each |file| { readSkill(lib, file, acc) }
    return acc
  }

  ** An indented block of a func doc is Axon
  private Void readFunc(Spec func, CodeExample[] acc)
  {
    doc := func.meta["doc"] as Str
    if (doc == null) return
    eachCode(parser.parse(doc)) |node|
    {
      code := node as IndentedCode
      if (code != null) acc.add(CodeExample(loc(func.qname, code.literal), "axon", Str#.emptyList, code.literal))
      else readFenced(func.qname, node, acc)
    }
  }

  ** Skills are the markdown files of the skills dir
  private Void readSkill(Lib lib, LibFile file, CodeExample[] acc)
  {
    path := file.uri.path
    if (path.size != 2 || path[0] != "skills" || file.uri.ext != "md") return
    eachCode(parser.parse(file.readAllStr)) |node| { readFenced("$lib.name/$file.uri.name", node, acc) }
  }

  ** A fenced block is an example if its language is axon or xeto
  private Void readFenced(Str from, Node node, CodeExample[] acc)
  {
    code := node as FencedCode
    if (code == null) return
    words := (code.info ?: "").split
    if (words.first != "axon" && words.first != "xeto") return
    acc.add(CodeExample(loc(from, code.literal), words.first, words[1..-1], code.literal))
  }

  ** Call the function with every code block under the node
  private static Void eachCode(Node node, |Node| f)
  {
    if (node is IndentedCode || node is FencedCode) f(node)
    node.eachChild |kid| { eachCode(kid, f) }
  }

  ** Location is where it is from with its first line of code
  private static Str loc(Str from, Str src)
  {
    "$from [" + (src.splitLines.find |line| { !line.trim.isEmpty } ?: "").trim + "]"
  }

//////////////////////////////////////////////////////////////////////////
// Fields
//////////////////////////////////////////////////////////////////////////

  ** Separator of an expr and its result
  static const Str resultSep := ">>"

  private markdown::Parser parser := markdown::Parser.builder.build
  private Str:Bool funcs := [:]
}

**************************************************************************
** ExampleRunner
**************************************************************************

**
** ExampleRunner evaluates Axon examples in the project of a test.
** The project is filled with the fixture: the recs, files, and
** variables that examples are written against.
**
class ExampleRunner
{
  ** Constructor adds the fixture recs to the project of the test
  new make(HxTest test, ExampleChecker checker)
  {
    this.test    = test
    this.checker = checker
    test.addLib("ph")
    recs.each |tags| { test.addRec(tags) }
    onLibs
  }

  ** Callback when the libs of the project change
  Void onLibs() { projFuncs = ExampleChecker(test.proj.ns) }

  ** Number of examples evaluated
  Int numRun

  ** Number of examples not evaluated
  Int numSkipped

//////////////////////////////////////////////////////////////////////////
// Run
//////////////////////////////////////////////////////////////////////////

  ** Evaluate one example and return the error message or null
  Str? run(CodeExample x)
  {
    if (x.lang != "axon") return null
    if (!canRun(x)) { numSkipped++; return null }
    numRun++
    try
    {
      writeFiles
      return hasResults(x.src) ? runResults(x.src) : runBlock(x.src)
    }
    catch (Err e) return (e.cause ?: e).toStr.splitLines.first
  }

  ** Can the example be evaluated in the project
  private Bool canRun(CodeExample x)
  {
    try
      return checker.calls(ExampleChecker.stripResults(x.src)).all |n| { !norun.contains(n) && projFuncs.isFunc(n) }
    catch (Err e)
      return false
  }

  ** Evaluate the whole example as one block
  private Str? runBlock(Str src)
  {
    eval(ExampleChecker.stripResults(src))
    return null
  }

  ** Evaluate each line and compare it to the value after ">>"
  private Str? runResults(Str src)
  {
    codeLines(src).eachWhile |line->Str?|
    {
      i := line.index(ExampleChecker.resultSep)
      expr := line[0..<i].trim
      expected := eval(line[i+2..-1])
      actual := eval(expr)
      return Etc.eq(actual, expected) ? null : "$expr: expected $expected, not $actual"
    }
  }

  ** Does every line of code have a result
  private static Bool hasResults(Str src)
  {
    lines := codeLines(src)
    return !lines.isEmpty && lines.all |line| { line.contains(ExampleChecker.resultSep) }
  }

  ** Lines that are not blank and not a comment
  private static Str[] codeLines(Str src)
  {
    src.splitLines.findAll |line| { !line.trim.isEmpty && !line.trim.startsWith("//") }
  }

  ** Evaluate with the fixture variables that the source uses
  private Obj? eval(Str src)
  {
    defs := StrBuf()
    checker.freeVars(src).each |n| { if (vars.containsKey(n)) defs.add("$n: ${vars[n]}\n") }
    return test.eval("do\n$defs$src\nend")
  }

//////////////////////////////////////////////////////////////////////////
// Fixture
//////////////////////////////////////////////////////////////////////////

  ** Write the fixture files, since an example may change them
  private Void writeFiles()
  {
    dir := test.proj.dir
    files.each |content, uri| { (dir + uri).out.print(content).close }
    zip := Zip.write((dir + `io/batch.zip`).out)
    zip.writeNext(`/data.csv`).print(files[`io/data.csv`]).close
    zip.close
  }

  ** Funcs that are never evaluated
  static const Str[] norun := [
    "ioHttp",      // network
    "ioWriteRdf",  // needs the site uri of the http ext
    "hisRead",     // SkySpark func; in Haxall the name is the API op
  ]

  ** Recs of the project
  static const [Str:Obj][] recs := [
    ["id":Ref("hq"),     "dis":"HQ",     "site":Marker.val, "area":Number(1000, Unit("ft²")), "spec":Ref("ph::Site")],
    ["id":Ref("branch"), "dis":"Branch", "site":Marker.val, "area":Number(400, Unit("ft²")),  "spec":Ref("ph::Site")],
    ["id":Ref("power"),  "dis":"Power",  "point":Marker.val, "power":Marker.val, "his":Marker.val, "kind":"Number", "unit":"kW", "tz":"New_York", "siteRef":Ref("hq")],
  ]

  ** Files of the project io dir
  static const Uri:Str files := [
    `io/file.txt`:  "line one\nline two\n",
    `io/data.csv`:  "name,area\nHQ,1000\nBranch,\nEast,300\nWest,200\nNorth,100\n",
    `io/sites.csv`: "name,sqft\nHQ,1000\nBranch,\n",
    `io/data.json`: """{"a":1, "b":[true, "x"]}""",
    `io/data.zinc`: "ver:\"3.0\"\ndis,area\n\"HQ\",1000\n",
    `io/recs.trio`: "dis:HQ\nsite\n---\ndis:Branch\nsite\n",
    `io/recs.json`: """[{"dis":"HQ", "site":{"_kind":"marker"}}]""",
    `io/grid.json`: """{"_kind":"grid", "meta":{"ver":"3.0"}, "cols":[{"name":"dis"}], "rows":[{"dis":"HQ"}]}""",
    `io/site.json`: """{"dis":"HQ", "site":"✓"}""",
    `io/data.xeto`: "Dict { dis:\"HQ\" }\n",
  ]

  ** Variables an example may use without defining them, as Axon
  static const Str:Str vars := [
    "grid":   "readAll(site)",
    "rec":    "read(site and dis==\"HQ\")",
    "recs":   "readAll(site).toRecList",
    "val":    "readAll(site)",
    "handle": "`io/data.json`",
    "str":    "\"hello\"",
  ]

  private HxTest test
  private ExampleChecker checker
  private ExampleChecker? projFuncs
}
