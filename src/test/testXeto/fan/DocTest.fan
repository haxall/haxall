//
// Copyright (c) 2024, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   22 Sep 2024  Brian Frank  Creation
//

using util
using xeto
using xetom
using xetoc
using haystack
using xetodoc

**
** DocTest
**
class DocTest : AbstractXetoTest
{

//////////////////////////////////////////////////////////////////////////
// Basics
//////////////////////////////////////////////////////////////////////////

  DocCompiler? compiler

  Void testBasics()
  {
    ns := createNamespace(["ph.points", "hx.test.xeto", "doc.xeto"])
    lib := ns.lib("hx.test.xeto")
    docXeto := ns.lib("doc.xeto")
    compiler = DocCompiler
    {
      it.ns = ns
      it.libs = [lib, docXeto]
      it.outDir = tempDir
      it.testMode = true
    }
    compiler.compileJson

    // lib - hx.test.xeto
    page := toPage(compiler, `/$lib.name/index`)
    verifyHxLib(lib, page)
    verifyHxLib(lib, roundtrip(page))

    // lib - doc.xeto
    verifyEq(docXeto.hasChapters, true)
    page = toPage(compiler, `/$docXeto.name/index`)
    verifyDocLib(docXeto, page)
    verifyDocLib(docXeto, roundtrip(page))

    // type
    spec := lib.spec("EqA")
    page = toPage(compiler, `/$lib.name/$spec.name`)
    verifyTypeSpec(spec, page)
    verifyTypeSpec(spec, roundtrip(page))

    // mixin
    spec = lib.spec("TestGlobalsD")
    page = toPage(compiler, `/$lib.name/$spec.name`)
    verifySpec( spec, page)
    verifySpec( spec, roundtrip(page))

    // instance
    Dict inst := lib.instance("test-a")
    page = toPage(compiler, `/$lib.name/test-a`)
    verifyInstance(inst, page)
    verifyInstance(inst, roundtrip(page))

    // type sigs
    spec = lib.spec("Sigs")
    page = toPage(compiler, `/$lib.name/$spec.name`)
    verifyTypeRefs(spec, page)
    verifyTypeRefs(spec, roundtrip(page))

    // supertypes
    spec = lib.spec("AB")
    page = toPage(compiler, `/$lib.name/$spec.name`)
    verifySupertypes(spec, page)
    verifySupertypes(spec, roundtrip(page))

    // subtypes
    spec = lib.spec("A")
    page = toPage(compiler, `/$lib.name/$spec.name`)
    verifySubtypes(spec, page)
    verifySubtypes(spec, roundtrip(page))

    // nested queries with points
    spec = lib.spec("EqAX")
    page = toPage(compiler, `/$lib.name/$spec.name`)
    verifyPoints(spec, page)
    verifyPoints(spec, roundtrip(page))

    // func axon source
    spec = lib.spec("Funcs")
    page = toPage(compiler, `/$lib.name/$spec.name`)
    verifyFuncSrc(page)
    verifyFuncSrc(roundtrip(page))

    // chapter
    page = toPage(compiler, `/doc.xeto/Namespaces`)
    verifyChapter(page)
    verifyChapter(roundtrip(page))

    // tags
    verifySame(DocTag.intern("lib"), DocTags.lib)
    verifySame(DocTag.intern("type"), DocTags.type)
    verifyEq(DocTag.intern("foobar").name, "foobar")

    // search
    search := DocSearch { it.pattern = "q"; it.hits = [
      DocSummary(DocLink(`/foo`, "Foo"), DocMarkdown("summary"), [DocTags.chapter, DocTags.lib]),
      DocSummary(DocLink(`/bar`, "Bar"), DocMarkdown("here")),
    ]}
    search = roundtripMem(search)
    // echo(JsonOutStream.prettyPrintToStr(search.encode))
    verifyEq(search.pattern, "q")
    verifyEq(search.hits.size, 2)
    verifyEq(search.hits[0].tags.size, 2)
    verifyEq(search.hits[1].tags.size, 0)
    verifySame(search.hits[0].tags[0], DocTags.chapter)
    verifySame(search.hits[0].tags[1], DocTags.lib)
  }

  DocPage toPage(DocCompiler c, Uri uri)
  {
    c.pages.find { it.uri == uri } ?: throw Err("Not found: $uri")
  }

  DocPage roundtrip(DocPage page)
  {
    file := tempDir + (page.uri.toStr[1..-1] + `.json`).toUri
    json := file.readAllStr
    // echo("\n#### rountrip $page.uri\n$json")
    obj  := JsonInStream(json.in).readJson
    return DocPage.decode(obj)
  }

  DocPage roundtripMem(DocPage p)
  {
    buf := StrBuf()
    JsonOutStream(buf.out).writeJson(p.encode)
    obj := JsonInStream(buf.toStr.in).readJson
    return DocPage.decode(obj)
  }

  Void verifyLib(Lib lib, DocLib n)
  {
    verifyEq(n.pageType, DocPageType.lib)
    verifyEq(n.name, lib.name)
    verifyScalar(n.meta.get("version"), "sys::Version", lib.version.toStr)

    docTypes := lib.types.list.findAll { it.name[0] != '_' }

    verifySummaries(n.types,     docTypes)
    verifySummaries(n.mixins,    lib.mixins.list.findAll { it.name != "Funcs" })
    verifySummaries(n.instances, lib.instances)
  }

  Void verifyHxLib(Lib lib, DocLib n)
  {
    verifyLib(lib, n)

    // walk thru all the lib specs
    lib.specs.each |a|
    {
      if (XetoUtil.isAutoName(a.name)) return
      if (a.isMixin) return
      b := n.specs.find { it.link.dis == a.name } ?: throw Err("$a.name $a.flavor")
      verifyEq(a.flavor, b.flavor)
      if (!a.isType) verifyEq(a.type.qname, b.type.qname)
    }

    // DocLib.depends
    verifyEq(n.depends.size, lib.depends.size)
    d1 := n.depends.find { it.lib.name == "ph" }
    d2 := lib.depends.find { it.name == "ph" }
    verifyEq(d1.versions.toStr, d2.versions.toStr)
  }

  Void verifyDocLib(Lib lib, DocLib n)
  {
    verifyLib(lib, n)
  }

  Void verifySpec(Spec spec, DocSpec n)
  {
    verifyEq(n.pageType, DocPageType.spec)
    verifyEq(n.qname,    spec.qname)
    verifyEq(n.name,     spec.name)
    verifyEq(n.libName,  spec.lib.name)
    verifyEq(n.lib.name, spec.lib.name)
    verifyEq(n.lib.uri,  "/${spec.lib.name}/index".toUri)
    verifyEq(n.flavor,   spec.flavor)
  }

  Void verifyTypeSpec(Spec spec, DocSpec n)
  {
    verifySpec(spec, n)
    verifyEq(n.pageType, DocPageType.spec)

    siteRef := n.slots.getChecked("siteRef")
    verifyEq(siteRef.parent.qname, "ph::Equip")
    verifyEq(siteRef.base.dis, "ph::PhEntity.siteRef")
    verifyEq(siteRef.base.uri, `/ph/PhEntity#siteRef`)
    verifyEq(siteRef.type.qname, "sys.refs::ContainedByRef")

    verifyEq(n.doc.html.trim, "<p>Equip with <em>points</em></p>")
  }

  Void verifyFuncSrc(DocSpec n)
  {
    // axon source is included in slot meta
    verifyEq(n.slots.getChecked("add1").meta.getStr("axon"), "a + b")

    // nosrc strips axon source from slot meta
    nosrc := n.slots.getChecked("add1NoSrc")
    verifyEq(nosrc.meta.has("nosrc"), true)
    verifyEq(nosrc.meta.has("axon"), false)
  }

  Void verifyInstance(Dict inst, DocInstance n)
  {
    verifyEq(n.pageType, DocPageType.instance)
    verifyEq(n.lib.name, n.libName)
    verifyEq(n.lib.uri,  "/${n.libName}/index".toUri)
  }

  Void verifySummaries(DocSummary[] nodes, Obj[] defs)
  {
    verifyEq(nodes.size, defs.size)
    nodes.each |n, i|
    {
      verifySummary(n, defs[i])
    }
  }

  Void verifySummary(DocSummary n, Obj def)
  {
    if (def is Spec)
    {
      x := (Spec)def
      if (x.name.lower == "index")
        verifyEq(n.link.uri, "/$x.lib.name/_$x.name".toUri)
      else
        verifyEq(n.link.uri, "/$x.lib.name/$x.name".toUri)
      verifyEq(n.link.dis, x.name)
    }
    else if (def is Dict)
    {
      x := (Dict)def
      qname := x.id.id
      lib := XetoUtil.qnameToLib(qname)
      name := XetoUtil.qnameToName(qname)
      verifyEq(n.link.uri, "/$lib/$name".toUri)
      verifyEq(n.link.dis, name)
    }
    else
    {
      echo("TODO: verfiySummary $n.link.uri | $def.typeof")
    }
  }

  Void verifyTypeRefs(Spec spec, DocSpec n)
  {
    /*
      a: Str
      b: Str?
      c: A | B
      d: A & B
      e: A | B <maybe>
      f: A & B <maybe>
      g: List <of:Str>
      h: List <of:Ref<of:A>>
    */

    x := n.slots["a"].type
    verifyEq(x.qname, "sys::Str")
    verifyEq(x.isMaybe, false)
    verifyEq(x.isOf, false)
    verifyEq(x.isCompound, false)

    x = n.slots["b"].type
    verifyEq(x.qname, "sys::Str")
    verifyEq(x.isMaybe, true)
    verifyEq(x.isOf, false)
    verifyEq(x.isCompound, false)

    x = n.slots["c"].type
    verifyEq(x.qname, "sys::Or")
    verifyEq(x.isMaybe, false)
    verifyEq(x.isOf, false)
    verifyEq(x.isCompound, true)
    verifyEq(x.compoundSymbol, "|")
    verifyOfs := |->|
    {
      verifyEq(x.ofs.size, 2)
      verifyEq(x.ofs[0].name, "A")
      verifyEq(x.ofs[1].name, "B")
    }
    verifyOfs()

    x = n.slots["d"].type
    verifyEq(x.qname, "sys::And")
    verifyEq(x.isMaybe, false)
    verifyEq(x.isOf, false)
    verifyEq(x.isCompound, true)
    verifyEq(x.compoundSymbol, "&")
    verifyOfs()

    x = n.slots["e"].type
    verifyEq(x.qname, "sys::Or")
    verifyEq(x.isMaybe, true)
    verifyEq(x.isOf, false)
    verifyEq(x.isCompound, true)
    verifyEq(x.compoundSymbol, "|")
    verifyOfs()

    x = n.slots["f"].type
    verifyEq(x.qname, "sys::And")
    verifyEq(x.isMaybe, true)
    verifyEq(x.isOf, false)
    verifyEq(x.isCompound, true)
    verifyEq(x.compoundSymbol, "&")
    verifyOfs()

    x = n.slots["g"].type
    verifyEq(x.qname, "sys::List")
    verifyEq(x.isMaybe, false)
    verifyEq(x.isOf, true)
    verifyEq(x.isCompound, false)
    verifyEq(x.of.qname, "sys::Str")

    x = n.slots["h"].type
    verifyEq(x.qname, "sys::List")
    verifyEq(x.isMaybe, false)
    verifyEq(x.isOf, true)
    verifyEq(x.isCompound, false)
    verifyEq(x.of.qname, "sys::Ref")
    verifyEq(x.of.isOf, true)
    verifyEq(x.of.of.name, "A")

  }

  Void verifySupertypes(Spec spec, DocSpec n)
  {
    /*
       A: Dict
       B: Dict
       AB: A & B
    */

    x := n.supertypes
    e := x.edges[0]
    verifyEq(e.mode, DocTypeGraphEdgeMode.and)
    verifyEq(e.types.size, 2)
    e0a := e.types[0]
    e0b := e.types[1]
    verifyEq(x.types[0].name, "AB")
    verifyEq(x.types[e0a].name, "A")
    verifyEq(x.types[e0b].name, "B")
  }

  Void verifySubtypes(Spec spec, DocSpec n)
  {
    /*
       A: Dict
       C: A
       AB: A & B
    */

    x := n.subtypes
    verifyEq(x.types.size, 2)
    verifyEq(x.types[0].name, "AB")
    verifyEq(x.types[1].name, "C")
  }

  Void verifyScalar(DocScalar n, Str qname, Str s)
  {
    // echo("~~ verifyScalar $n.type $n.scalar")
    verifyEq(n.type.qname, qname)
    verifyEq(n.scalar, s)
  }

  Void verifyPoints(Spec spec, DocSpec n)
  {
    /*
    EqA: Equip {
      points: {
        a: ZoneCo2Sensor
        b: ZoneCo2Sensor { geoCity:"!" }
      }
    }

    EqAX: EqA {
      points: {
        c: DischargeAirTempSensor
      }
    }
    */

    points := n.slots.getChecked("points").slots

    a := points.getChecked("a")
    verifyEq(a.type.qname, "ph.points::ZoneCo2Sensor")
    verifyEq(a.slots.size, 0)
    verifyEq(a.parent.qname, "hx.test.xeto::EqA.points")

    b := points.getChecked("b")
    verifyEq(b.type.qname, "ph.points::ZoneCo2Sensor")
    verifyEq(b.slots.size, 1)
    verifyEq(b.slots["geoCity"].type.name, "Str")
    verifyEq(b.parent.qname, "hx.test.xeto::EqA.points")

    c := points.getChecked("c")
    verifyEq(c.type.qname, "ph.points.x::DischargeAirTempSensor")
    verifyEq(c.slots.size, 0)
    verifyEq(c.parent, null)
  }

  Void verifyChapter(DocChapter c)
  {
    verifyEq(c.qname, "doc.xeto::Namespaces")
    verifyEq(c.doc.html.contains("A namespace is defined by a list"), true)
  }

//////////////////////////////////////////////////////////////////////////
// IndexHtmlParser
//////////////////////////////////////////////////////////////////////////

  Void testIndexerHtmlParser()
  {
    // if no heading we make one up
    verifyIndexerHtmlParser(
      Str<|<p>foo bar</p>|>,
      Str<|<h1> ""
           foo bar
          |>)

    // simple heading
    verifyIndexerHtmlParser(
      Str<|<h1>title <em>here</em>!</h1>
           <p>para #1</p>
           <ul><li>foo</li><li>bar</li></ul>
           <p>para #2</p>|>,
      Str<|<h1> "title here !"
           para #1 foo bar para #2
          |>)


    // multiple headings
    verifyIndexerHtmlParser(
      Str<|<h1>title <em>here</em>!</h1>
           <p>para #1</p>
           <ul><li>foo</li><li>bar</li></ul>
           <p>para #2</p>

           <h1>Simple H1</h1>
           <p>Foo <b>bold</b> bar</p>

           <h2 id='anchor'><b>Heading 2</b></h2>
           <div>
             <p>Lorem</p>
             <p>ipsum</p>
           </div>
           <div>
             <div><p>dolor sit amet,</p></div>
             <div><p>consectetu</p></div>
           </div>
           |>,
      Str<|<h1> "title here !"
           para #1 foo bar para #2
           <h1> "Simple H1"
           Foo bold bar
           <h2 id='anchor'> "Heading 2"
           Lorem ipsum dolor sit amet, consectetu
          |>)
  }

  Void verifyIndexerHtmlParser(Str html, Str expect)
  {
    // first do sections
    actual := StrBuf(expect.size)
    DocIndexerHtmlParser().parseSections(html) |elem, title, body|
    {
      actual.add("$elem $title.toCode").add("\n").add(body).add("\n")
    }
    verifyEq(actual.toStr, expect)

    // then check whole thing as plaintext
    allExpect := StrBuf()
    expect.eachLine |x|
    {
      if (x.startsWith("<h")) x = x[x.index("\"")+1..-2].trim
      if (x.isEmpty) return
      allExpect.join(x, " ")
    }
    allActual := DocIndexerHtmlParser().parseToPlainText(html)
    verifyEq(allActual, allExpect.toStr)
  }

//////////////////////////////////////////////////////////////////////////
// Linker
//////////////////////////////////////////////////////////////////////////

  Void testLinker()
  {
    ns := createNamespace(["ph.points", "hx", "hx.test.xeto", "doc.xeto", "sys.api"])
    docns = DocNamespace(ns, ns.libs)

    // DocNamespace chapter heading parsing
    chapters := docns.chapters(ns.lib("hx.test.xeto"))
    verifySame(docns.chapters(ns.lib("hx.test.xeto")), chapters)
    verifySame(docns.chapters(ns.lib("sys")), docns.chapters(ns.lib("ph")))
    chapter := chapters.getChecked("ChapterA")
    verifyEq(chapter.name, "ChapterA")
    verifyEq(chapter.uri, `/hx.test.xeto/ChapterA`)
    verifyEq(chapter.headings["dup"], "Dup")
    verifyEq(chapter.headings["dup-2"], "Dup")
    verifyEq(chapter.headings["subsection-3"], "Subsection 3")

    // pass-thru
    verifyLinker("/foo/bar", "/foo/bar")
    verifyLinker("http://xeto.dev/", "http://xeto.dev/")
    verifyLinker("https://xeto.dev/", "https://xeto.dev/")
    verifyLinker("HTTPS://xeto.dev/", "https://xeto.dev/")
    verifyLinker(" https://xeto.dev/\n", "https://xeto.dev/")

    // links with any other scheme never resolve, even after the
    // normalization browsers do
    [
      "javascript://%0Aalert(1)",
      "JAVASCRIPT://x%0aalert(1)",
      "javascript:alert(1)",
      " javascript://x%0aalert(1)",
      "\u0001javascript://x%0aalert(1)",
      "java\tscript://x%0aalert(1)",
      "java\nscript:alert(1)",
      "vbscript://x",
      "data:text/html,<script>alert(1)</script>",
      "ftp://xeto.dev/",
    ].each |x| { verifyEq(DocLinker(docns, lib, doc).resolve(x), null, x) }

    // absolute index
    verifyLinker("ph.points::index", "/ph.points/index", "ph.points")
    verifyLinker("ph.points::index.bad", null)
    verifyLinker("ph.points::index#bad", null)

    // absolute spec
    verifyLinker("sys::Spec", "/sys/Spec", "Spec")
    verifyLinker("ph::Equip", "/ph/Equip", "Equip")
    verifyLinker("ph.points::FluidTempPoint", "/ph.points/FluidTempPoint", "FluidTempPoint")
    verifyLinker("ph::Equip#bad",  null)
    verifyLinker("ph::Bad", null)

    // absolute slot
    verifyLinker("sys::Spec.doc", "/sys/Spec#doc", "doc")
    verifyLinker("ph::PhEntity.temp", "/ph/PhEntity#temp", "temp")
    verifyLinker("hx::Funcs.readLink", "/hx/Funcs#readLink", "readLink")
    verifyLinker("hx.test.xeto::Index", "/hx.test.xeto/_Index", "Index")
    verifyLinker("ph::PhEntity.temp#bad", null)
    verifyLinker("ph::PhEntity.bad", null)

    // absolute instance
    verifyLinker("hx.test.xeto::coerce", "/hx.test.xeto/coerce", "coerce")
    verifyLinker("hx.test.xeto::coerce.float", null)
    verifyLinker("hx.test.xeto::coerce#bad", null)

    // functions
    verifyLinker("readLink()", "/hx/Funcs#readLink", "readLink()")
    verifyLinker("hx::readLink()", "/hx/Funcs#readLink", "readLink()")
    verifyLinker("hx::Funcs.readLink()", null)
    verifyLinker("hx::badFunc()", null)
    verifyLinker("doc.xeto::badFunc()", null)
    verifyLinker("bad.lib::readAll()", null)
    verifyLinker("readAll", null)
    verifyLinker("badOne()",null)
    verifyLinker("readAll().bad", null)
    verifyLinker("readAll()#bad", null)
    verifyLinker("hx::readAll()#bad", null)
    verifyLinker("hx::readAll().bad#bad", null)

    // ambiguous functions - prefer own lib, then func without op tag
    lib = ns.lib("sys.api")
    verifyLinker("about()", "/sys.api/Funcs#about", "about()")
    lib = ns.lib("hx")
    verifyLinker("about()", "/hx/Funcs#about", "about()")
    lib = null
    verifyLinker("about()", "/hx/Funcs#about", "about()")

    // absolute chapter
    verifyLinker("doc.xeto::Xetodoc", "/doc.xeto/Xetodoc", "Xetodoc")
    verifyLinker("doc.xeto::Xetodoc.md", "/doc.xeto/Xetodoc", "Xetodoc")
    verifyLinker("doc.xeto::Xetodoc.bad", null)
    verifyLinker("doc.xeto::Bad", null)

    // absolute chapter frags
    verifyLinker("doc.xeto::Xetodoc#shortcut-links", "/doc.xeto/Xetodoc#shortcut-links", "Xetodoc")
    verifyLinker("doc.xeto::Xetodoc.md#shortcut-links", "/doc.xeto/Xetodoc#shortcut-links", "Xetodoc")
    verifyLinker("doc.xeto::Xetodoc#bad", null)
    verifyLinker("doc.xeto::Xetodoc.md#bad", null)
    verifyLinker("doc.xeto::Xetodoc.md#Shortcut-Links", null)

    // relative specs
    lib = ns.lib("ph")
    verifyLinker("Spec", "/sys/Spec", "Spec")
    verifyLinker("Site", "/ph/Site", "Site")
    verifyLinker("FluidTempPoint", null)

    // relative slots
    lib = ns.lib("ph")
    verifyLinker("Spec.doc", "/sys/Spec#doc", "doc")
    verifyLinker("Equip.siteRef", "/ph/Equip#siteRef", "siteRef")
    verifyLinker("Equip#bad", null)
    verifyLinker("Equip.bad", null)
    verifyLinker("Equip.siteRef#bad", null)

    // relative chapters
    lib = ns.lib("ph")
    verifyLinker("Xetodoc", null)
    verifyLinker("Xetodoc.md", null)
    lib = ns.lib("doc.xeto")
    verifyLinker("Xetodoc", "/doc.xeto/Xetodoc", "Xetodoc")
    verifyLinker("Xetodoc.md", "/doc.xeto/Xetodoc", "Xetodoc")
    verifyLinker("Xetodoc#tables", "/doc.xeto/Xetodoc#tables", "Xetodoc")
    verifyLinker("Xetodoc.md#tables", "/doc.xeto/Xetodoc#tables", "Xetodoc")
    verifyLinker("Xetodoc#bad", null)
    verifyLinker("Xetodoc.md#bad", null)
    verifyLinker("#tables", null)

    // frags internal to chapter
    doc = docns.chapters(lib).getChecked("Xetodoc")
    verifyLinker("#tables", "#tables", "tables")
    verifyLinker("#shortcut-links", "#shortcut-links", "shortcut-links")
    verifyLinker("#bad", null)
    verifyLinker("#Shortcut-Links", null)

    // qualified names whose target is not found build their uri
    verifyUnverified("bad.lib::readAll()", "/bad.lib/Funcs#readAll", "readAll()")
    verifyUnverified("bad.lib::Foo", "/bad.lib/Foo", "Foo")
    verifyUnverified("bad.lib::Foo.bar", "/bad.lib/Foo#bar", "bar")
    verifyUnverified("bad.lib::Guide#intro", "/bad.lib/Guide#intro", "Guide")
    verifyUnverified("bad.lib::index", "/bad.lib/index", "bad.lib")
    verifyUnverified("ph::Bad", "/ph/Bad", "Bad")
    verifyUnverified("doc.xeto::Xetodoc#bad", "/doc.xeto/Xetodoc#bad", "Xetodoc")
    verifyEq(DocLinker(docns, lib, doc).resolve("hx::readAll()#bad"), null)
    verifyEq(DocLinker(docns, lib, doc).resolve("x::"), null)
    verifyEq(DocLinker(docns, lib, doc).resolve("::x"), null)
    verifyUnverified("javascript::alert(1)", "/javascript/alert(1)", "alert(1)")
    verifyUnverified("javascript:x::y", "/javascript:x/y", "y")

    // error boundary conditions
    verifyLinker("", null)
    verifyLinker(":", null)
    verifyLinker("::", null)
    verifyLinker("x::", null)
    verifyLinker("::x", null)
    verifyLinker("#", null)
    verifyLinker("x#", null)
    verifyLinker(".", null)
    verifyLinker("x.", null)
    verifyLinker(".x", null)
    verifyLinker("()", null)
  }

  ** Verify a resolved link, or if expect is null an unresolved one:
  ** no link, or for a qualified name one built unverified
  Void verifyLinker(Str link, Str? expect, Str? dis := expect)
  {
    actual := DocLinker(docns, lib, doc).resolve(link)
    //echo; echo("--> $link"); echo("  > $actual ?= $expect $dis")
    if (expect == null) { verify(actual == null || !actual.verified, link); return }
    verifyEq(actual.uri.toStr, expect)
    verifyEq(actual.dis, dis)
    verify(actual.verified, link)
  }

  ** Verify a qualified link whose target is not found still builds
  ** its uri from the name, flagged unverified
  Void verifyUnverified(Str link, Str expect, Str dis)
  {
    actual := DocLinker(docns, lib, doc).resolve(link)
    verifyEq(actual.uri.toStr, expect)
    verifyEq(actual.dis, dis)
    verifyEq(actual.verified, false)
  }

  DocNamespace? docns
  Lib? lib
  Obj? doc

//////////////////////////////////////////////////////////////////////////
// Unsafe Links
//////////////////////////////////////////////////////////////////////////

  Void testUnsafeLinks()
  {
    // stage a source lib whose doc links are xss payloads, including a
    // qualified link whose html uri is relative to its own lib
    stage := tempDir + `unsafe/`
    stage.delete
    (stage + `src/xeto/unsafe.links/lib.xeto`).out.print(
      Str<|pragma: Lib < version: "1.0.0", depends: { { lib: "sys" } } >

           // [a](javascript://%0Aalert(1)) [b](JAVASCRIPT://x%0aalert(1))
           // [c](javascript:alert(1)) [d](unsafe.links::javascript:alert(1))
           // [e](https://xeto.dev/) [f](mailto:x@xeto.dev)
           Foo: Dict
           |>).close
    env := FileEnv("doctest", [stage].addAll(Env.cur.path))
    ns := env.createNamespace(env.repo.resolveDepends([LibDepend("unsafe.links")]))

    out := tempDir + `unsafe-html/`
    c := DocCompiler
    {
      it.ns = ns
      it.libs = [ns.lib("unsafe.links")]
      it.outDir = out
      it.testMode = true
    }
    c.compileHtml

    html := (out + `unsafe.links/Foo.html`).readAllStr
    hrefs := Str[,]
    Regex<|href=["']([^"']*)["']|>.matcher(html).with |m| { while (m.find) hrefs.add(m.group(1)) }
    verify(hrefs.contains("https://xeto.dev/"), hrefs.toStr)
    verify(hrefs.contains("mailto:x@xeto.dev"), hrefs.toStr)
    verify(hrefs.all |x| { !x.lower.contains("javascript") }, hrefs.toStr)

    // unsafe links are unwrapped to their text
    verify(html.contains("<p>a b\nc d\n<a href=\"https://xeto.dev/\">e</a>"), html)
  }

//////////////////////////////////////////////////////////////////////////
// Util
//////////////////////////////////////////////////////////////////////////

  Void testUtil()
  {
    verifyUriToRef(`/index`)
    verifyUriToRef(`/acme.foo`)
    verifyUriToRef(`/acme.foo/Baz`)
    verifyUriToRef(`/search`)
    verifyUriToRef(`/search?q=foo bar`)
    verifyEq(DocUtil.uriToRef(`/foo/bar#baz`), Ref("foo::bar"))
  }

  Void verifyUriToRef(Uri uri)
  {
    id := DocUtil.uriToRef(uri)
    verifyEq(uri, DocUtil.refToUri(id))
  }

}

