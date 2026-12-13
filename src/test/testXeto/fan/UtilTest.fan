//
// Copyright (c) 2023, Brian Frank
// All Rights Reserved
//
// History:
//   1 Aug 2023  Brian Frank  Creation
//

using xeto
using xetom
using haystack

**
** UtilTest
**
@Js
class UtilTest : AbstractXetoTest
{

//////////////////////////////////////////////////////////////////////////
// SpecMap
//////////////////////////////////////////////////////////////////////////

  Void testSpecMap()
  {
    ns := createNamespace(["sys", "axon"])
    a := ns.sysLib.spec("Str")
    b := ns.sysLib.spec("Number")
    c := ns.sysLib.spec("Date")
    d := ns.sysLib.spec("Time")
    e := ns.sysLib.spec("DateTime")
    f := ns.sysLib.spec("Ref")
    g := ns.sysLib.spec("Marker")
    h := ns.sysLib.spec("Span")
    i := ns.sysLib.spec("Int")
    b2 := ns.sysLib.spec("Float")
    h2 := ns.sysLib.spec("Duration")
    j2 := ns.sysLib.spec("Dict")

    // empty

    verifySame(SpecMap.empty, SpecMap.empty)
    verifySame(SpecMap.makeMap(Str:Spec[:]), SpecMap.empty)
    verifySpecMap(SpecMap.empty, Str:Spec[:], "{}")

    // check getQualified - not tested fully by verifySpecMap
    x := SpecMap(["Str":a])
    verifySame(x.get("Str"), a)
    verifySame(x.getQualified("sys::Str"), a)
    verifyEq(x.getQualified("bad::Str", false), null)
    verifyErr(UnknownSpecErr#) { x.getQualified("bad::Str") }
    verifyErr(UnknownSpecErr#) { x.getQualified("bad::Str", true) }

    // makeMap

    map := Str:Spec[:]
    map.add("a", a)
    verifySpecMap(SpecMap(map), map, "{a}")

    map.add("b", b)
    verifySpecMap(SpecMap(map), map, "{a, b}")

    map.add("c", c).add("d", d).add("e", e).add("f", f)
    q := verifySpecMap(SpecMap(map), map, "{a, b, c, d, e, f}")

    // makeList

    p := SpecMap(["g":g])
    map.add("g", g)
    verifySame(SpecMap.makeList(SpecMap[,]), SpecMap.empty)
    verifySame(SpecMap.makeList([p]), p)
    verifyErr(ArgErr#) { x = SpecMap.makeList([p, SpecMap.empty]) }
    verifySpecMap(SpecMap.makeList([q, p]), map, "{a, b, c, d, e, f, g}")

    r := SpecMap(["h":h, "i":i])
    map.add("h", h).add("i", i)
    s := verifySpecMap(SpecMap.makeList([q, p, r]), map, "{a, b, c, d, e, f, g, h, i}")

    // makeChain

    verifySame(SpecMap.makeChain(p, SpecMap.empty), p)
    verifySame(SpecMap.makeChain(SpecMap.empty, p), p)
    t := SpecMap(["b":b2, "h":h2, "j":j2])
    map.set("b", b2).set("h", h2).set("j", j2)
    verifySpecMap(SpecMap.makeChain(t, s), map, "{b, h, j, a, c, d, e, f, g, i}")

    // makeCollisions

    verifyCollisionsSpecMap(ns)

    // makeLibSpecs

    fmixin := ns.lib("axon").spec("Funcs")
    verifyEq(fmixin.isMixin, true)
    specs := Str:Spec["Str":a, "Number":b, "Date":c, "Time":d, "DateTime":e, "Ref":f, "Marker":g, "Span":h, "Funcs":fmixin]
    x = SpecMap.makeLibSpecs(specs)
    verifySame(x.list, x.list)
    verifySame(x.list.isImmutable, true)
    verifySpecMap(x, specs, "{Date, DateTime, Funcs, Marker, Number, Ref, Span, Str, Time}")

    // makeLibTypes

    x = SpecMap.makeLibTypes(SpecMap.makeLibSpecs(specs))
    verifySpecMap(x, specs.findAll { it.isType }, "{Date, DateTime, Marker, Number, Ref, Span, Str, Time}")
    verifyNotSame(x.list, x.list)
    verifyEq(x.get("Funcs", false), null)
    verifyEq(x.getAll("Funcs"), Spec[,])
    verifyEq(x.getQualified(fmixin.qname, false), null)

    // makeLibMixins

    x = SpecMap.makeLibMixins(SpecMap.makeLibSpecs(specs))
    verifySpecMap(x, specs.findAll { it.isMixin }, "{Funcs}")
    verifyNotSame(x.list, x.list)
    verifyEq(x.get("Date", false), null)
    verifyEq(x.getAll("Date"), Spec[,])
    verifyEq(x.getQualified("sys::Date", false), null)
  }

  SpecMap verifySpecMap(SpecMap x, Str:Spec expect, Str str)
  {
    // echo(">> $x [$x.typeof]")

    verifyEq(x.isEmpty, expect.isEmpty)

    // matches - has, missing, get, getAll, getQualified
    expect.each |s, n|
    {
      verifyEq(x.has(n), true)
      verifyEq(x.missing(n), false)
      verifySame(x.get(n), s)
      verifyEq(x.getAll(n), Spec[s])
      verifyEq(x.getQualified("bad::$n", false), null)
      verifyErr(UnknownSpecErr#) { x.getQualified("bad") }
      verifyErr(UnknownSpecErr#) { x.getQualified("bad::$n", true) }
    }

    // no matches - has, missing, get, getAll, getQualified
    verifySame(x.get("bad", false), null)
    verifyErr(UnknownSpecErr#) { x.get("bad") }
    verifyErr(UnknownSpecErr#) { x.get("bad", true) }
    verifySame(x.getAll("bad"), Spec#.emptyList)

    // each
    list := Spec[,]
    x.each |s, n|
    {
      verifySame(s, expect[n])
      list.add(s)
    }

    // list
    verifyEq(x.list, list)

    // eachList - these maps never have collisions, so always list of one
    listOfList := Spec[,]
    x.eachList |specs, n|
    {
      verifyEq(specs.size, 1)
      verifySame(specs.first, expect[n])
      listOfList.add(specs.first)
    }
    verifyEq(listOfList, list)

    // toStr, names (tests order)
    verifyEq(x.toStr, str)
    names := x.names
    verifyEq("{" + names.join(", ") + "}", str)

    // eachWhile
    if (!names.isEmpty)
    {
      partial := names[0..< (0..<names.size).random]
      actual := Str[,]
      count := 0
      r := x.eachWhile |s, n|
      {
        if (actual.size == partial.size) return "b"
        actual.add(n)
        return null
      }
      verifyEq(actual, partial)
      verifyEq(r, "b")
    }

    // toDict
    verifyDictEq(x.toDict, expect)
    return x
  }

  Void verifyCollisionsSpecMap(Namespace ns)
  {
    a := ns.sysLib.spec("Str")
    b := ns.sysLib.spec("Number")
    c := ns.sysLib.spec("Date")
    d := ns.sysLib.spec("Time")
    e := ns.sysLib.spec("DateTime")
    f := ns.sysLib.spec("Ref")
    g := ns.sysLib.spec("Marker")

    map := Str:Obj[:]
    map.ordered = true
    map["Str"]   = a
    map["Date"] = Spec[b, c]
    map["Bar"]  = Spec[d, e, f]
    map["Foo"]  = g

    verifySame(SpecMap.makeCollisions(Str:Obj[:]), SpecMap.empty)

    x := SpecMap.makeCollisions(map)
    verifyEq(x.isEmpty, false)

    // single - has, missing, get, getAll, getQualified
    verifyEq(x.has("Str"), true)
    verifyEq(x.missing("Str"), false)
    verifyEq(x.get("Str"), a)
    verifyEq(x.getAll("Str"), Spec[a])
    verifyEq(x.getQualified("sys::Str"), a)

    // multiple - has, missing, get, getAll, getQualified
    verifyEq(x.has("Date"), true)
    verifyEq(x.missing("Date"), false)
    verifyErr(AmbiguousSpecErr#) { x.get("Date") }
    verifyErr(AmbiguousSpecErr#) { x.get("Date", false) }
    verifyErr(AmbiguousSpecErr#) { x.get("Date", true) }
    verifyEq(x.getAll("Date"), Spec[b, c])
    verifyEq(x.getAll("Date"), Spec[b, c])
    verifyEq(x.getQualified("sys::Date"), c)
    verifyEq(x.getQualified("bad::Date", false), null)
    verifyErr(UnknownSpecErr#) { x.getQualified("bad::Date") }
    verifyErr(UnknownSpecErr#) { x.getQualified("bad::Date", true) }

    // no match
    verifySame(x.get("Bad", false), null)
    verifyErr(UnknownSpecErr#) { x.get("Bad") }
    verifyErr(UnknownSpecErr#) { x.get("Bad", true) }
    verifySame(x.getAll("Bad"), Spec#.emptyList)

    // names, toStr
    verifyEq(x.names.join(", "), "Str, Date, Bar, Foo")
    verifyEq(x.toStr, "{Str, Date, Bar, Foo}")

    // each
    names := Str[,]
    vals := Spec[,]
    x.each |v, n| { names.add(n); vals.add(v) }
    verifyEq(names, ["Str", "Date", "Date", "Bar", "Bar", "Bar", "Foo"])
    verifyEq(vals,  Spec[a, b, c, d, e, f, g])

    // list
    verifyEq(x.list, vals)

    // eachWhile
    names.clear
    vals.clear
    x.eachWhile |v, n|
    {
      names.add(n); vals.add(v)
      return v == e ? "break": null
    }
    verifyEq(names, ["Str", "Date", "Date", "Bar", "Bar"])
    verifyEq(vals,  Spec[a, b, c, d, e])

    // eachList - one callback per name with all its collisions
    names.clear
    acc := Spec[][,]
    x.eachList |specs, n| { names.add(n); acc.add(specs.dup) }
    verifyEq(names, ["Str", "Date", "Bar", "Foo"])
    verifyEq(acc, [Spec[a], Spec[b, c], Spec[d, e, f], Spec[g]])

    // eachList reuses the single item list, so callers must dup to retain
    Spec[]? prevSingle := null
    x.eachList |specs, n|
    {
      if (specs.size > 1) return
      if (prevSingle != null) verifySame(specs, prevSingle)
      prevSingle = specs
    }
  }

//////////////////////////////////////////////////////////////////////////
// Reflect
//////////////////////////////////////////////////////////////////////////

  Void testReflect()
  {
    ns := createNamespace(["sys", "ph", "hx.test.xeto"])

    id   := Ref("s")
    spec := ns.spec("hx.test.xeto::TestSite")
    mod  := DateTime.nowUtc
    site := ["id":id, "spec":spec.id, "dis":"A", "site":m, "geoCity":"Richmond", "geoState":"VA",
      "geoCountry":"US", "tz":"New_York", "area":n(1000), "foo":m,
      "qux":"!", "mod":mod, "dark":m, "blue":m,
      "fuelOilHeating":m, "elecHeating":m]
    rec := Etc.makeDict(site)

    r := ns.reflect(rec)
    // r.dump
    verifyReflectSlot(r, "id",         "sys::Entity.id", id)
    verifyReflectSlot(r, "spec",       "sys::Entity.spec", spec.id)
    verifyReflectSlot(r, "dis",        "ph::PhEntity.dis", "A")
    verifyReflectSlot(r, "site",       "ph::Site.site", m)
    verifyReflectSlot(r, "geoCity",    "ph::GeoPlace.geoCity", "Richmond")
    verifyReflectSlot(r, "geoState",   "ph::GeoPlace.geoState", "VA")
    verifyReflectSlot(r, "geoCountry", "ph::GeoPlace.geoCountry", "US")
    verifyReflectSlot(r, "tz",         "ph::Site.tz", "New_York")
    verifyReflectSlot(r, "area",       "ph::Site.area", Number(1000))
    verifyReflectSlot(r, "foo",        "sys::Marker", m)
    verifyReflectSlot(r, "qux",        "sys::Str", "!")
    verifyReflectSlot(r, "mod",        "sys::DateTime", mod)
    verifyReflectSlot(r, "color",      "hx.test.xeto::TestSite.color", Ref[Ref("hx.test.xeto::DarkBlue")])
    verifyReflectSlot(r, "heatProc",   "hx.test.xeto::TestSite.heatProc", Ref[Ref("ph::ElecHeatingProcess"), Ref("ph::FuelOilHeatingProcess")])
    verifyReflectSlot(r, "primaryFunction",   "ph::Site.primaryFunction", null)
    verifyReflectSlot(r, "yearBuilt",         "ph::Site.yearBuilt", null)
    verifyReflectSlot(r, "weatherStationRef", "ph::Site.weatherStationRef", null)
    verifyReflectSlot(r, "geoAddr",           "ph::GeoPlace.geoAddr", null)
    verifyReflectSlot(r, "geoCoord",          "ph::GeoPlace.geoCoord", null)
    verifyReflectSlot(r, "geoCounty",         "ph::GeoPlace.geoCounty", null)
    verifyReflectSlot(r, "geoElevation",      "ph::GeoPlace.geoElevation", null)
    verifyReflectSlot(r, "geoPostalCode",     "ph::GeoPlace.geoPostalCode", null)
    verifyReflectSlot(r, "geoStreet",         "ph::GeoPlace.geoStreet", null)
    verifyReflectSlot(r, "metro",             "hx.test.xeto::TestSite.metro", null)
  }

  Void verifyReflectSlot(ReflectDict r, Str n, Str qname, Obj? v)
  {
    s := r.member(n)
    verifyEq(r.members.contains(s), true)
    verifyEq(s.name, n)
    verifyEq(s.spec.qname, qname)
    verifyEq(s.val, v)
  }

//////////////////////////////////////////////////////////////////////////
// IsLibName
//////////////////////////////////////////////////////////////////////////

  Void testLibName()
  {
    verifyIsLibName("x", null)
    verifyIsLibName("xy", null)
    verifyIsLibName("xyz", null)
    verifyIsLibName("x987", null)
    verifyIsLibName("x_y", null)
    verifyIsLibName("x_76", null)
    verifyIsLibName("x.y", null)
    verifyIsLibName("xy.ab", null)
    verifyIsLibName("x_y.a123", null)
    verifyIsLibName("x_y.a_123", null)

    verifyIsLibName("", "Lib name cannot be the empty string")
    verifyIsLibName("Q", "Lib name must start with lowercase letter")
    verifyIsLibName("_", "Lib name must start with lowercase letter")
    verifyIsLibName("4", "Lib name must start with lowercase letter")
    verifyIsLibName(".", "Lib name must start with lowercase letter")
    verifyIsLibName("#", "Lib name must start with lowercase letter")
    verifyIsLibName("_xyx", "Lib name must start with lowercase letter")
    verifyIsLibName(".x", "Lib name must start with lowercase letter")
    verifyIsLibName("x#", "Lib name must end with lowercase letter or digit")
    verifyIsLibName("x!",  "Lib name must end with lowercase letter or digit")
    verifyIsLibName("xyx_", "Lib name must end with lowercase letter or digit")
    verifyIsLibName("xyx.", "Lib name must end with lowercase letter or digit")
    verifyIsLibName("x.", "Lib name must end with lowercase letter or digit")
    verifyIsLibName("x_.y", "Invalid adjacent chars at pos 2")
    verifyIsLibName("xy__y", "Invalid adjacent chars at pos 3")
    verifyIsLibName("x._y", "Lib dotted name sections must begin with lowercase letter")
    verifyIsLibName("x..y", "Lib dotted name sections must begin with lowercase letter")
    verifyIsLibName("xyz.123", "Lib dotted name sections must begin with lowercase letter")
    verifyIsLibName("xyz.Qpr", "Lib name must be all lowercase")
    verifyIsLibName("xyz.fooBar", "Lib name must be all lowercase")
  }

  Void verifyIsLibName(Str n, Str? expect)
  {
    // echo("-- $n = " + XetoUtil.libNameErr(n))
    verifyEq(XetoUtil.isLibName(n), expect == null)
    verifyEq(XetoUtil.libNameErr(n), expect)
  }

//////////////////////////////////////////////////////////////////////////
// IsFileName
//////////////////////////////////////////////////////////////////////////

  Void testFileName()
  {
    verifyIsFileName("a", null)
    verifyIsFileName("Readme.md", null)
    verifyIsFileName("ChapterA.md", null)
    verifyIsFileName("res", null)
    verifyIsFileName("a.txt", null)
    verifyIsFileName("foo-bar.txt", null)
    verifyIsFileName("foo_bar.txt", null)
    verifyIsFileName("Foo123.txt", null)
    verifyIsFileName("foo.bar.baz.txt", null)
    verifyIsFileName("-", null)
    verifyIsFileName("_", null)
    verifyIsFileName(".", null)

    verifyIsFileName("", "File name cannot be the empty string")
    verifyIsFileName("a b.txt", "File name cannot contain spaces")
    verifyIsFileName(" ", "File name cannot contain spaces")
    verifyIsFileName("a~b.txt", "File name cannot contain reserved char '~'")
    verifyIsFileName("~", "File name cannot contain reserved char '~'")
    verifyIsFileName("café.txt", "File name cannot contain non-ASCII char 'é' 0xe9")
    verifyIsFileName("é", "File name cannot contain non-ASCII char 'é' 0xe9")
    verifyIsFileName("a#b.txt", "Invalid file name char '#' 0x23")
    verifyIsFileName("a?b.txt", "Invalid file name char '?' 0x3f")
    verifyIsFileName("a%b.txt", "Invalid file name char '%' 0x25")
    verifyIsFileName("a+b.txt", "Invalid file name char '+' 0x2b")
    verifyIsFileName("a:b.txt", "Invalid file name char ':' 0x3a")
    verifyIsFileName("a/b.txt", "Invalid file name char '/' 0x2f")

    // no lib file may use the reserved prefix; the system files are not
    // lib files, so even their exact names are invalid here
    verifyIsFileName("xetodoc.md", null)  // prefix requires the dash
    reservedErr := "File name cannot use reserved prefix 'xeto-'"
    verifyIsFileName(XetoUtil.xetoMetaPropsUri.name, reservedErr)
    verifyIsFileName(XetoUtil.xetoBuildPropsUri.name, reservedErr)
    verifyIsFileName("xeto-foo.txt", reservedErr)
    verifyIsFileName("xeto-", reservedErr)
    verifyIsFileName("xeto-lib", reservedErr)  // applies to dir names too
  }

  Void verifyIsFileName(Str n, Str? expect)
  {
    verifyEq(XetoUtil.isPublishFileName(n), expect == null)
    verifyEq(XetoUtil.publishFileNameErr(n), expect)
  }

//////////////////////////////////////////////////////////////////////////
// BuildVars
//////////////////////////////////////////////////////////////////////////

  Void testBuildVars()
  {
    // empty
    verifyBuildVarsEmpty(BuildVars.empty)
    verifyBuildVarsEmpty(BuildVars(Str:Str[:]))
    verifyBuildVarsEmpty(BuildVars.read(tempDir + `nope.props`))
    verifyBuildVarsEmpty(BuildVars.load(File[,]))

    // get sees reserved names, vars does not
    v := BuildVars(["ph.version":"5.0.0", "xeto.other":"a", "sys.foo":"bar"])
    verifyEq(v.isEmpty, false)
    verifyEq(v.props.size, 3)
    verifyEq(v.get("ph.version"), "5.0.0")
    verifyEq(v.get("xeto.other"), "a")
    verifyEq(v.get("bad"), null)
    verifyEq(v.vars, ["ph.version":"5.0.0"])
  }

  Void verifyBuildVarsEmpty(BuildVars v)
  {
    verifyEq(v.isEmpty, true)
    verifyEq(v.props, Str:Str[:])
    verifyEq(v.vars, Str:Str[:])

    verifyEq(v.get("foo"), null)
  }

  Void testBuildVarsReserved()
  {
    verifyBuildVarReserved("xeto.other", true)
    verifyBuildVarReserved("xeto.foo", true)
    verifyBuildVarReserved("sys.foo", true)

    verifyBuildVarReserved("ph.version", false)
    verifyBuildVarReserved("xetobase.version", false)
    verifyBuildVarReserved("system.foo", false)
    verifyBuildVarReserved("myxeto.foo", false)
    verifyBuildVarReserved("xeto", false)
    verifyBuildVarReserved("sys", false)
    verifyBuildVarReserved("Xeto.foo", false)
    verifyBuildVarReserved("SYS.foo", false)
  }

  Void verifyBuildVarReserved(Str n, Bool expect)
  {
    verifyEq(BuildVars.isReserved(n), expect, n)
  }

//////////////////////////////////////////////////////////////////////////
// LibFilePattern
//////////////////////////////////////////////////////////////////////////

  Void testLibFilePatternForms()
  {
    // directory: every file in the subtree.  A plain pattern is a dir or
    // a file depending on the tree, so the bare path matches as the file
    // form - it is the source tree which decides, not the pattern.
    verifyPattern("/doc",
      [`/doc/a.md`, `/doc/sub/b.md`, `/doc/sub/deep/c.txt`, `/doc`],
      [`/a.md`, `/docs/a.md`, `/docx`])

    // nested directory
    verifyPattern("/res/icons",
      [`/res/icons/a.svg`, `/res/icons/sub/b.svg`],
      [`/res/a.svg`, `/res/iconsx/a.svg`])

    // file: exactly one file
    verifyPattern("/logo.svg", [`/logo.svg`],
      [`/img/logo.svg`, `/logo.svgx`, `/Logo.svg`])

    // nested file
    verifyPattern("/doc/index.md", [`/doc/index.md`],
      [`/index.md`, `/doc/sub/index.md`])

    // extension at the lib root: non-recursive
    verifyPattern("/*.svg", [`/a.svg`, `/b.svg`],
      [`/img/a.svg`, `/a.png`, `/a.svg.txt`])

    // extension in a named directory: non-recursive
    verifyPattern("/doc/*.svg", [`/doc/a.svg`],
      [`/a.svg`, `/doc/sub/a.svg`, `/doc/a.png`])

    // packaging is opt-in, so a dot-prefixed name is a deliberate choice
    // rather than something which could be swept in by accident
    verifyPattern("/.well-known", [`/.well-known/x.json`], [`/well-known/x.json`])
    verifyPattern("/.npmrc", [`/.npmrc`], [`/npmrc`])

    // the uri is addressed the same way the pattern is written, so an
    // unrooted uri is a caller bug
    verifyErr(ArgErr#) { LibFilePattern("/doc").matches(`doc/a.md`) }
    verifyErr(ArgErr#) { LibFilePattern("/*.svg").matches(`a.svg`) }

    // the pattern is kept as authored
    verifyEq(LibFilePattern("/doc").pattern, "/doc")
    verifyEq(LibFilePattern("/doc/*.svg").toStr, "/doc/*.svg")

    // equality is by pattern string
    verifyEq(LibFilePattern("/doc"), LibFilePattern("/doc"))
    verifyNotEq(LibFilePattern("/doc"), LibFilePattern("/res"))
    verifyEq(LibFilePattern("/doc").hash, LibFilePattern("/doc").hash)
  }

  Void testLibFilePatternErrs()
  {
    verifyPatternErr("", "pattern cannot be the empty string")
    verifyPatternErr("doc", "pattern must start with '/'")
    verifyPatternErr("*.svg", "pattern must start with '/'")
    verifyPatternErr("/", "pattern cannot be just '/'")
    verifyPatternErr("/doc/", "pattern cannot end with '/'")
    verifyPatternErr("/doc\\a", "pattern cannot contain '\\'")

    // semicolon is the list separator in a props file, so it can never
    // appear in a pattern at any position
    verifyPatternErr("/a;b.txt", "pattern cannot contain ';'")
    verifyPatternErr("/dir;x/a.txt", "pattern cannot contain ';'")
    verifyPatternErr("/*.tx;t", "pattern cannot contain ';'")
    verifyPatternErr("/doc;", "pattern cannot contain ';'")
    verifyPatternErr("/doc//a", "pattern cannot contain an empty path section")
    verifyPatternErr("/../doc", "pattern cannot contain '..'")
    verifyPatternErr("/doc/../a", "pattern cannot contain '..'")

    // wildcard is only allowed as the whole final section
    verifyPatternErr("/*/a.svg", "wildcard is only allowed in the final path section")
    verifyPatternErr("/*.svg/a", "wildcard is only allowed in the final path section")
    verifyPatternErr("/a*.svg", "wildcard must be the whole final section as '*.ext'")
    verifyPatternErr("/*", "wildcard must be the whole final section as '*.ext'")
    verifyPatternErr("/*.", "wildcard must be the whole final section as '*.ext'")
    verifyPatternErr("/*a.svg", "wildcard must be the whole final section as '*.ext'")
    verifyPatternErr("/*.sv*g", "pattern cannot contain more than one wildcard")

    // checked flag
    verifyNull(LibFilePattern("doc", false))
    verifyErr(ParseErr#) { x := LibFilePattern("doc") }
    verifyErr(ParseErr#) { x := LibFilePattern("doc", true) }
  }

  ** A lib may publish a list of patterns, which crosses the xeto-meta.props
  ** boundary as a single semicolon separated string
  Void testLibFilePatternStrList()
  {
    // empty and null both yield no patterns, which is the common case
    // since most libs publish nothing at all
    verifyEq(LibFilePattern.parseFromStrList(null), LibFilePattern[,])
    verifyEq(LibFilePattern.parseFromStrList(""), LibFilePattern[,])

    // single pattern
    verifyEq(LibFilePattern.parseFromStrList("/res").join(";"), "/res")

    // every pattern in the list selects independently
    list := LibFilePattern.parseFromStrList("/res;/pub-root.txt;/img/*.svg")
    verifyEq(list.join(";"), "/res;/pub-root.txt;/img/*.svg")
    verifyEq(list.any { it.matches(`/res/a.txt`) }, true)
    verifyEq(list.any { it.matches(`/res/subdir/b.txt`) }, true)
    verifyEq(list.any { it.matches(`/pub-root.txt`) }, true)
    verifyEq(list.any { it.matches(`/img/logo.svg`) }, true)
    verifyEq(list.any { it.matches(`/other.txt`) }, false)

    // round trip the form written into xeto-meta.props
    verifyEq(LibFilePattern.parseFromStrList(list.join(";")).join(";"), list.join(";"))
  }

  Void verifyPattern(Str pattern, Uri[] hits, Uri[] misses)
  {
    verifyEq(LibFilePattern.isPattern(pattern), true, pattern)
    p := LibFilePattern(pattern)
    verifyEq(p.pattern, pattern)
    hits.each |uri| { verifyEq(p.matches(uri), true, "$pattern => $uri") }
    misses.each |uri| { verifyEq(p.matches(uri), false, "$pattern => $uri") }
  }

  Void verifyPatternErr(Str pattern, Str expect)
  {
    verifyEq(LibFilePattern.patternErr(pattern), expect, pattern)
    verifyEq(LibFilePattern.isPattern(pattern), false, pattern)
  }

  ** Path entries earlier in the list override those later
  Void testBuildVarsLoad()
  {
    a := writeBuildProps(`a`, "x.version=1.0.0\nx.a=a\n")
    b := writeBuildProps(`b`, "x.version=2.0.0\nx.b=b\n")

    v := BuildVars.load([b, a])
    verifyEq(v.get("x.version"), "2.0.0")
    verifyEq(v.get("x.a"), "a")
    verifyEq(v.get("x.b"), "b")

    verifyEq(BuildVars.load([a, b]).get("x.version"), "1.0.0")

    // dirs without a xeto-build.props are skipped
    verifyEq(BuildVars.load([tempDir + `none/`, a]).get("x.version"), "1.0.0")
  }

  ** Write xeto-build.props under dir and return the env dir which contains it
  File writeBuildProps(Uri dir, Str content)
  {
    envDir := tempDir + dir.plusSlash
    f := envDir + BuildVars.propsFileName
    f.out.print(content).close
    return envDir
  }

//////////////////////////////////////////////////////////////////////////
// NameUtils
//////////////////////////////////////////////////////////////////////////

  Void testNameUtils()
  {

    // dotted -> camel
    verifyEq(XetoUtil.dottedToCamel("x"), "x")
    verifyEq(XetoUtil.dottedToCamel("foo"), "foo")
    verifyEq(XetoUtil.dottedToCamel("x.y"), "xY")
    verifyEq(XetoUtil.dottedToCamel("foo.bar"), "fooBar")
    verifyEq(XetoUtil.dottedToCamel("foo.bar.baz"), "fooBarBaz")
    verifyEq(XetoUtil.dottedToCamel("foo.bar.baz."), "fooBarBaz")
    verifyEq(XetoUtil.dottedToCamel(".foo.bar.baz."), "FooBarBaz")
    verifyEq(XetoUtil.dottedToCamel("a.b.c.d"), "aBCD")
    verifyEq(XetoUtil.dottedToCamel("foo-bar-baz", '-'), "fooBarBaz")
    verifyEq(XetoUtil.dashedToCamel("foo-bar-baz"), "fooBarBaz")

    // camel -> dotted
    verifyEq(XetoUtil.camelToDotted("x"), "x")
    verifyEq(XetoUtil.camelToDotted("foo"), "foo")
    verifyEq(XetoUtil.camelToDotted("xY"), "x.y")
    verifyEq(XetoUtil.camelToDotted("fooBar"), "foo.bar")
    verifyEq(XetoUtil.camelToDotted("fooBarBaz"), "foo.bar.baz")
    verifyEq(XetoUtil.camelToDotted("aBCD"), "a.b.c.d")
    verifyEq(XetoUtil.camelToDotted("FooBar"), "foo.bar")
    verifyEq(XetoUtil.camelToDotted("FooBar", '-'), "foo-bar")
    verifyEq(XetoUtil.camelToDashed("FooBar"), "foo-bar")

    // xeto slot name <-> fantom slot name
    verifyFantomSlotName("foo",      "foo")
    verifyFantomSlotName("readonly", "ro")
    verifyFantomSlotName("new",      "_new")
    verifyFantomSlotName("is",       "_is")
    verifyFantomSlotName("default",  "def")
    verifyFantomSlotName("switch",   "_switch")
    verifyFantomSlotName("equals",   "_equals")
    verifyFantomSlotName("toStr",    "_toStr")
    verifyFantomSlotName("echo",     "_echo")
    verifyEq(XetoUtil.fromFantomSlotName("_foo"), "_foo")

    // isQname
    verifyEq(XetoUtil.isQname("foo::Bar"), true)
    verifyEq(XetoUtil.isQname("foo.bar::Baz"), true)
    verifyEq(XetoUtil.isQname("foo.bar::x"), true)
    verifyEq(XetoUtil.isQname("foo.bar::Bar.x.y"), true)
    verifyEq(XetoUtil.isQname("x::Y"), true)
    verifyEq(XetoUtil.isQname("foo.bar::file:csv"), true)
    verifyEq(XetoUtil.isQname(Ref("foo.bar::baz")), true)
    verifyEq(XetoUtil.isQname(""), false)
    verifyEq(XetoUtil.isQname("foo"), false)
    verifyEq(XetoUtil.isQname("foo.bar"), false)
    verifyEq(XetoUtil.isQname("foo.bar:"), false)
    verifyEq(XetoUtil.isQname("foo.bar::"), false)
    verifyEq(XetoUtil.isQname("foo.bar:Baz"), false)
    verifyEq(XetoUtil.isQname(":Y"), false)
    verifyEq(XetoUtil.isQname("::Y"), false)
    verifyEq(XetoUtil.isQname("::"), false)
    verifyEq(XetoUtil.isQname(Ref("baz")), false)

    // qnameToName
    verifyEq(XetoUtil.qnameToName("foo::Bar"), "Bar")
    verifyEq(XetoUtil.qnameToName("foo.bar::Baz"), "Baz")
    verifyEq(XetoUtil.qnameToName("foo.bar::x"), "x")
    verifyEq(XetoUtil.qnameToName("foo.bar"), null)
    verifyEq(XetoUtil.qnameToName("foo.bar:"), null)
    verifyEq(XetoUtil.qnameToName("foo.bar::"), null)
    verifyEq(XetoUtil.qnameToName("foo.bar:Baz"), null)
    verifyEq(XetoUtil.qnameToName(":Y"), null)
    verifyEq(XetoUtil.qnameToName("::Y"), null)
    verifyEq(XetoUtil.qnameToName("x::Y"), "Y")
    verifyEq(XetoUtil.qnameToName("foo.bar::file:csv"), "file:csv")

    // qnameToLib
    verifyEq(XetoUtil.qnameToLib("foo::Bar"), "foo")
    verifyEq(XetoUtil.qnameToLib("foo.bar::Baz"), "foo.bar")
    verifyEq(XetoUtil.qnameToLib("foo.bar::x"), "foo.bar")
    verifyEq(XetoUtil.qnameToLib("foo.bar"), null)
    verifyEq(XetoUtil.qnameToLib("foo.bar:"), null)
    verifyEq(XetoUtil.qnameToLib("foo.bar::"), null)
    verifyEq(XetoUtil.qnameToLib("foo.bar:Baz"), null)
    verifyEq(XetoUtil.qnameToLib(":Y"), null)
    verifyEq(XetoUtil.qnameToLib("::Y"), null)
    verifyEq(XetoUtil.qnameToLib("x::Y"), "x")
    verifyEq(XetoUtil.qnameToLib("foo.bar::file:csv"), "foo.bar")

    // qnameToSlotPath
    verifyEq(XetoUtil.qnameToSlotPath("foo.bar"), null)
    verifyEq(XetoUtil.qnameToSlotPath("foo.bar::Bar"), null)
    verifyEq(XetoUtil.qnameToSlotPath("foo.bar::Bar.x"), "x")
    verifyEq(XetoUtil.qnameToSlotPath("foo.bar::Bar.x.y"), "x.y")
    verifyEq(XetoUtil.qnameToSlotPath("foo.bar::Bar.x.y.z"), "x.y.z")
  }

  Void verifyFantomSlotName(Str xeto, Str fantom)
  {
    verifyEq(XetoUtil.toFantomSlotName(xeto), fantom)
    verifyEq(XetoUtil.fromFantomSlotName(fantom), xeto)
  }

//////////////////////////////////////////////////////////////////////////
// NameTable
//////////////////////////////////////////////////////////////////////////

  /*
  Void testNameTable()
  {
    t := NameTable();
    verifySame(t.typeof, NameTable#)
    start := 2
    verifyEq(t.size, start)
    verifyEq(t.size, 2)
    verifyEq(NameTable.initSize, 2)
    verifyEq(t.toCode(""), 1)
    verifyEq(t.toCode("id"), 2)
    verifyEq(t.toCode("foo"), 0)

    a := verifyAdd(t, "alpha", start+1)
    b := verifyAdd(t, "beta",  start+2)
    c := verifyAdd(t, "gamma", start+3)
    verifyEq(t.size, start+3)
    verifyEq(t.maxCode, start+3)

    names := Str:Int[:]
    /*
    Tags.tags.each |name|
    {
      code := verifyAdd(t, name)
      names[name] = code
    }
    */
    10_000.times |i|
    {
      name := Buf.random(8).toHex
      code := verifyAdd(t, name, start+4+i)
      names[name] = code
    }
    // t.dump(Env.cur.out)

    verifyEq(t.toCode("alpha"), a)
    verifyEq(t.toCode("beta"),  b)
    verifyEq(t.toCode("gamma"), c)
    names.each |code, name|
    {
      verifyEq(t.toCode(name), code)
      verifyEq(t.toName(code), name)
    }

    oldSize := t.size
    setCode := oldSize + 100_000

    // set
    verifyEq(t.isSparse, false)
    verifyEq(t.toCode("foo_bar"), 0)
    t.set(setCode, "foo_bar")
    verifyEq(t.isSparse, true)
    verifyEq(t.toCode("foo_bar"), setCode)
    verifyEq(t.size, oldSize+1)
    verifyEq(t.maxCode, oldSize+1)
    verifyEq(t.toCode("foo_bar"), setCode)

    // cannot use add once we have called set
    verifyErr(Err#) { t.add("foo_bar_2") }
    verifyEq(t.toCode("foo_bar_2"), 0)
    verifyEq(t.size, oldSize+1)
  }

  Int verifyAdd(NameTable t, Str name, Int expect)
  {
    oldSize := t.size
    verifyEq(t.toCode(name), 0)
    code := t.add(name)
    verifyEq(t.size, oldSize+1)
    verifyEq(code, expect)
    verifyEq(t.toName(code), name)
    verifyEq(t.toCode(name), code)
    verifyEq(t.add(name), code)
    return code
  }

//////////////////////////////////////////////////////////////////////////
// NameDict
//////////////////////////////////////////////////////////////////////////

  Void testNameDict()
  {
    t := NameTable()
    id := Ref.gen
    Spec? spec := null
    if (Env.cur.runtime != "js")
      spec = createNamespace(["sys", "ph"]).spec("ph::Site")

    verifyDict(t, 0, NameDict.empty,
      Str:Obj[:])

    verifyDict(t, 1, t.dict1("site", "marker"),
      Str:Obj["site":"marker"])

    verifyDict(t, 1, t.dict1("site", "marker"),
      Str:Obj["site":"marker"])

    verifyDict(t, 2, t.dict2("site", "marker", "dis", "Site"),
      Str:Obj["site":"marker", "dis":"Site"])

    verifyDict(t, 3, t.dict3("site", "marker", "dis", "Site", "int", 123),
      Str:Obj["site":"marker", "dis":"Site", "int":123])

    verifyDict(t, 4, t.dict4("site", "marker", "dis", "Site", "int", 123, "id", id),
      Str:Obj["site":"marker", "dis":"Site", "int":123, "id":id])

    verifyDict(t, 5, t.dict5("site", "marker", "dis", "Site", "int", 123, "dur", 10sec, "a", "A"),
      Str:Obj["site":"marker", "dis":"Site", "int":123, "dur":10sec, "a":"A"])

    verifyDict(t, 6, t.dict6("site", "marker", "dis", "Site", "int", 123, "dur", 10sec, "a", "A", "b", "B"),
      Str:Obj["site":"marker", "dis":"Site", "int":123, "dur":10sec, "a":"A", "b":"B"])

    verifyDict(t, 7, t.dict7("site", "marker", "dis", "Site", "int", 123, "dur", 10sec, "a", "A", "b", "B", "c", "C"),
      Str:Obj["site":"marker", "dis":"Site", "int":123, "dur":10sec, "a":"A", "b":"B", "c":"C"])

    verifyDict(t, 8, t.dict8("site", "marker", "dis", "Site", "int", 123, "dur", 10sec, "a", "A", "b", "B", "c", "C", "d", "D"),
      Str:Obj["site":"marker", "dis":"Site", "int":123, "dur":10sec, "a":"A", "b":"B", "c":"C", "d":"D"])

    verifyDict(t, 8, t.dict8("site", "marker", "dis", "Site", "int", 123, "dur", 10sec, "a", "A", "b", "B", "c", "C", "d", "D"),
      Str:Obj["site":"marker", "dis":"Site", "int":123, "dur":10sec, "a":"A", "b":"B", "c":"C", "d":"D"])

    verifyDict(t, -1, t.dictMap(Str:Obj["site":"marker", "dis":"Site", "int":123, "dur":10sec, "a":"A", "b":"B", "c":"C", "d":"D", "id":id]),
      Str:Obj["site":"marker", "dis":"Site", "int":123, "dur":10sec, "a":"A", "b":"B", "c":"C", "d":"D", "id":id])

    verifyDict(t, -1, t.dictMap(Str:Obj["site":"marker", "dis":"Site", "int":123, "dur":10sec, "a":"A", "b":"B", "c":"C", "d":"D", "id":id]),
      Str:Obj["site":"marker", "dis":"Site", "int":123, "dur":10sec, "a":"A", "b":"B", "c":"C", "d":"D", "id":id])

    big := Str:Obj[:]
    100.times |i| { big["n" + i] = "val " + i }
    verifyDict(t, -1, t.dictMap(big), big)
    verifyDict(t, -1, t.dictDict(Etc.makeDict(big)), big)

    verifyErr(NotImmutableErr#) { t.dict1("a", this) }
    verifyErr(NotImmutableErr#) { t.dict2("a", "x", "b", this) }
    verifyErr(NotImmutableErr#) { t.dict3("a", "x", "b", "x", "c", this) }
    verifyErr(NotImmutableErr#) { t.dict4("a", "x", "b", "x", "c", "x", "d", this) }
    verifyErr(NotImmutableErr#) { t.dict5("a", "x", "b", "x", "c", "x", "d", "x", "e", this) }
    verifyErr(NotImmutableErr#) { t.dict6("a", "x", "b", "x", "c", "x", "d", "x", "e", "x", "f", this) }
    verifyErr(NotImmutableErr#) { t.dict7("a", "x", "b", "x", "c", "x", "d", "x", "e", "x", "f", "x", "g", this) }
    verifyErr(NotImmutableErr#) { t.dict8("a", "x", "b", "x", "c", "x", "d", "x", "e", "x", "f", "x", "g", "x", "h", this) }
    verifyErr(NotImmutableErr#) { t.dictMap(["a":this]) }
    verifyErr(NotImmutableErr#) { t.dictMap(big.dup.set("foo", this)) }
    verifyErr(NotImmutableErr#) { t.dict1("foo", "bar").map |v, n| { this } }
    verifyErr(NotImmutableErr#) { t.dictMap(big).map |v, n| { this } }
  }

  Void verifyDict(NameTable t, Int fixed, NameDict d, Str:Obj expect)
  {
    // size
    verifyEq(d.isEmpty, d.size == 0)
    verifyEq(d.size, expect.size)
    verifyEq(d.fixedSize, fixed)

    // construct back from map
    x := t.dictMap(expect)
    verifyEq(x.fixedSize, fixed)

    // id
    if (expect["id"] != null)
    {
      verifySame(d.id, expect["id"])
    }
    else
    {
      verifyErr(UnresolvedErr#) { d.id }
    }

    // get, getByCode, has, missing, trap
    key := null
    expect.each |v, n|
    {
      verifyEq(d.get(n), v)
      verifyEq(x.get(n), v)
      verifyEq(d.has(n), true)
      verifyEq(d.missing(n), false)
      verifyEq(d.trap(n), v)
      verifyEq(t.toCode(n) > 0, true)
      verifyEq(v, d.getByCode(t.toCode(n)))
      key = n
    }

    // nameAt/valAt
    i := 0
    d.each |v, n|
    {
      verifyEq(d.nameAt(i), t.toCode(n))
      verifyEq(d.valAt(i), v)
      i++
    }

    // each
    acc := Str:Obj[:]
    d.each |v, n|
    {
      acc[n] = v
      key = n
    }
    verifyEq(acc, expect)

    // eachWhile
    if (key != null)
    {
      expectWhile := expect.dup { remove(key) }
      acc.clear
      r := d.eachWhile |v, n|
      {
        if (n == key) return "break"
        acc[n] = v
        return null
      }
      verifyEq(r, "break")
      verifyEq(acc, expectWhile)
    }

    // missing
    verifyEq(d.get("bad"), null)
    verifyEq(d.has("bad"), false)
    verifyEq(d.missing("bad"), true)

    // make from dict
    verifySame(t.dictDict(d), d)
    x = t.dictDict(Etc.makeDict(expect))

    // readDict
    names := Int[,]
    vals := Obj[,]
    d.each |v, n|
    {
      names.add(t.toCode(n))
      vals.add(v)
    }
    x = t.readDict(d.size, TestNameDictReader(names, vals))
    verifyEq(x.size, d.size)
    verifyEq(x.fixedSize, fixed)
    x.each |v, n| { verifyEq(d.get(n), v) }

    // map
    x = d.map |v, n| { n.upper }
    verifyEq(x.size, d.size)
    verifyEq(x.fixedSize, fixed)
    x.each |v, n| { verifyEq(v, n.upper) }
  }
  */

//////////////////////////////////////////////////////////////////////////
// Dict <-> Props
//////////////////////////////////////////////////////////////////////////

  Void testDictToProps()
  {
    verifyDictToProps(Etc.dict0)
    verifyDictToProps(Etc.dict1("foo", m))
    verifyDictToProps(Etc.dict1("foo", "str"))
    verifyDictToProps(Etc.dict1("foo", Date.today))
    verifyDictToProps(Etc.dict1("foo", Etc.dict2("id",Ref.gen, "mod",DateTime.now)))
    verifyDictToProps(Etc.dictx("a", m, "b", "str", "c", n(123), "d", DateTime.now, "e", Ref("x")))

    verifyErr(ArgErr#)
    {
      verifyDictToProps(Etc.dict1("foo", Etc.makeListGrid(null, "val",  null, ["a", "b", "c"])))
    }
  }

  Void verifyDictToProps(Dict d)
  {
    prefix := "something."
    props := XetoUtil.dictToProps(prefix, d)
    x := XetoUtil.propsToDict(prefix, props)
    verifyDictEq(d, x)
  }

//////////////////////////////////////////////////////////////////////////
// LibVersion
//////////////////////////////////////////////////////////////////////////

  Void testLibVersion()
  {
    verifyLibVersion(XetoEnv.cur.repo.lib("sys"))
    verifyLibVersion(RemoteLibVersion("foo.bar", Version("1.2.3"), "", LibDepend[,]))
  }

  Void verifyLibVersion(LibVersion x)
  {
    verifyEq(x.toStr, "$x.name-$x.version")
    verifySame(x.toStr, x.toStr)
  }

//////////////////////////////////////////////////////////////////////////
// DependLibVersions
//////////////////////////////////////////////////////////////////////////

  Void testDependLibVersions()
  {
    verifyDependLibVersions("2.3.4", "2.3.3", false)
    verifyDependLibVersions("2.3.4", "2.3.4", true)
    verifyDependLibVersions("2.3.4", "2.3.5", false)
    verifyDependLibVersions("2.3.4", "2.7.4", false)
    verifyDependLibVersions("2.3.4", "1.3.4", false)
    verifyDependLibVersions("2.3.4", "2.3", false)
    verifyDependLibVersions("2.3.4", "2", false)

    verifyDependLibVersions("2.3.x", "2.3.3", true)
    verifyDependLibVersions("2.3.x", "2.3.1", true)
    verifyDependLibVersions("2.3.x", "2.3.22", true)
    verifyDependLibVersions("2.3.x", "2.4.0", false)
    verifyDependLibVersions("2.3.x", "3.3.0", false)

    verifyDependLibVersions("10.x.x", "10.300.400", true)
    verifyDependLibVersions("10.x.x", "9.300.400", false)
    verifyDependLibVersions("10.x.x", "11.0.0.123", false)

    verifyDependLibVersions("3.107.0 - 3.107.10", "2.107.0",  false)
    verifyDependLibVersions("3.107.0 - 3.107.10", "3.106.1",  false)
    verifyDependLibVersions("3.107.0 - 3.107.10", "3.107.0",  true)
    verifyDependLibVersions("3.107.0 - 3.107.10", "3.107.9",  true)
    verifyDependLibVersions("3.107.0 - 3.107.10", "3.107.10", true)
    verifyDependLibVersions("3.107.0 - 3.107.10", "3.107.11", false)
    verifyDependLibVersions("3.107.0 - 3.107.10", "3.108.2",  false)
    verifyDependLibVersions("3.107.0 - 3.107.10", "4.107.0",  false)

    verifyDependLibVersions("3.4.5 - 4.10.20",  "2.4.5",   false)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "3.3.5",   false)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "3.4.4",   false)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "3.4.5",   true)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "4.1.2",   true)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "4.0.0",   true)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "4.1.2",   true)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "4.10.20", true)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "4.10.21", false)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "4.11.20", false)
    verifyDependLibVersions("3.4.5 - 4.10.20",  "5.10.20", false)

    verifyDependLibVersions("3.107.2 - 3.107.x", "2.107.2",   false)
    verifyDependLibVersions("3.107.2 - 3.107.x", "3.106.2",   false)
    verifyDependLibVersions("3.107.2 - 3.107.x", "3.107.1",   false)
    verifyDependLibVersions("3.107.2 - 3.107.x", "3.107.2",   true)
    verifyDependLibVersions("3.107.2 - 3.107.x", "3.107.999", true)
    verifyDependLibVersions("3.107.2 - 3.107.x", "3.108.0",   false)
    verifyDependLibVersions("3.107.2 - 3.107.x", "4.107.0",   false)

    verifyDependLibVersions("3.107.2 - 4.x.x", "2.107.2",   false)
    verifyDependLibVersions("3.107.2 - 4.x.x", "3.100.2",   false)
    verifyDependLibVersions("3.107.2 - 4.x.x", "3.107.1",   false)
    verifyDependLibVersions("3.107.2 - 4.x.x", "3.107.1",   false)
    verifyDependLibVersions("3.107.2 - 4.x.x", "3.107.2",   true)
    verifyDependLibVersions("3.107.2 - 4.x.x", "3.107.99",  true)
    verifyDependLibVersions("3.107.2 - 4.x.x", "3.199.99",  true)
    verifyDependLibVersions("3.107.2 - 4.x.x", "4.0.0",     true)
    verifyDependLibVersions("3.107.2 - 4.x.x", "4.8.9",     true)
    verifyDependLibVersions("3.107.2 - 4.x.x", "5.0.0",     false)

    verifyDependLibVersions("3.107.2 - x.x.x", "2.107.2",   false)
    verifyDependLibVersions("3.107.2 - x.x.x", "3.100.2",   false)
    verifyDependLibVersions("3.107.2 - x.x.x", "3.107.1",   false)
    verifyDependLibVersions("3.107.2 - x.x.x", "3.107.1",   false)
    verifyDependLibVersions("3.107.2 - x.x.x", "3.107.2",   true)
    verifyDependLibVersions("3.107.2 - x.x.x", "3.107.99",  true)
    verifyDependLibVersions("3.107.2 - x.x.x", "3.199.99",  true)
    verifyDependLibVersions("3.107.2 - x.x.x", "4.0.0",     true)
    verifyDependLibVersions("3.107.2 - x.x.x", "4.8.9",     true)
    verifyDependLibVersions("3.107.2 - x.x.x", "5.0.0",     true)
    verifyDependLibVersions("3.107.2 - x.x.x", "99.100.3",  true)

    verifyDependLibVersions("3.107.x - 3.x.x", "2.107.2",   false)
    verifyDependLibVersions("3.107.x - 3.x.x", "3.106.2",   false)
    verifyDependLibVersions("3.107.x - 3.x.x", "3.107.0",   true)
    verifyDependLibVersions("3.107.x - 3.x.x", "3.107.99",  true)
    verifyDependLibVersions("3.107.x - 3.x.x", "3.109.0",   true)
    verifyDependLibVersions("3.107.x - 3.x.x", "3.999.8",   true)
    verifyDependLibVersions("3.107.x - 3.x.x", "4.0.0",     false)

    v := Version("1.2.3")
    d := LibDependVersions(v)
    verifyEq(d.toStr, v.toStr)
    verifyEq(d.contains(v), true)
    verifyEq(d.isExact, true)

    // isExact: single version with no wildcards nor range
    verifyEq(LibDependVersions("1.2.3").isExact,       true)
    verifyEq(LibDependVersions("1.2.x").isExact,       false)
    verifyEq(LibDependVersions("1.x.x").isExact,       false)
    verifyEq(LibDependVersions("x.x.x").isExact,       false)
    verifyEq(LibDependVersions.wildcard.isExact,       false)
    verifyEq(LibDependVersions("1.0.0-2.0.0").isExact, false)
    verifyEq(LibDependVersions("1.0.0-1.0.0").isExact, false)
  }

  Void verifyDependLibVersions(Str s, Str v, Bool expect)
  {
    c := LibDependVersions(s)
    // echo("--> $c " + v + " = " + c.contains(Version(v)))
    verifyEq(c.toStr, s.replace(" ", ""))
    verifyEq(c.contains(Version(v)), expect)
  }


//////////////////////////////////////////////////////////////////////////
// CompLayout
//////////////////////////////////////////////////////////////////////////

  Void testCompLayout()
  {
    // Etc.compLayout
    verifyCompLayout(CompLayout("2,3,4"), 2, 3, 4)
    verifyCompLayout(CompLayout("2, 3, 4"), 2, 3, 4)
    verifyCompLayout(CompLayout(" 2,   3,  4 "), 2, 3, 4)
    verifyCompLayout(CompLayout(2, 3, 4), 2, 3, 4)
    verifyCompLayout(CompLayout("2,3,4,more"), 2, 3, 4)
  }

  Void verifyCompLayout(CompLayout c, Int x, Int y, Int w)
  {
    verifyEq(c.x, x)
    verifyEq(c.y, y)
    verifyEq(c.w, w)
    verifyEq(c, CompLayout(x, y, w))
  }

//////////////////////////////////////////////////////////////////////////
// LibDepend
//////////////////////////////////////////////////////////////////////////

  Void testLibDepend()
  {
    verifyLibDepend("foo", LibDependVersions("3.x.x"))
  }

  Void verifyLibDepend(Str name, LibDependVersions vers)
  {
    x := LibDepend(name, vers)
    verifySame(x->lib, name)
    verifySame(x->versions, vers)
    verifyEq(x->spec, Ref("sys::LibDepend"))
    verifySame(x->spec, x.get("spec"))
    verifyDictEq((Dict)x, ["lib":name, "versions":vers, "spec":Ref("sys::LibDepend")])
  }

  Void testLibDependParse()
  {
    // space separator (default)
    verifyLibDependParse("foo 3.x.x",        ' ', "foo", "3.x.x")
    verifyLibDependParse("foo.bar 1.2.3",    ' ', "foo.bar", "1.2.3")
    verifyLibDependParse("foo 1.0.0-2.0.0",  ' ', "foo", "1.0.0-2.0.0")
    verifyLibDependParse("  foo   3.x.x  ",  ' ', "foo", "3.x.x")

    // dash separator; versions may itself contain a range dash
    verifyLibDependParse("foo-3.x.x",        '-', "foo", "3.x.x")
    verifyLibDependParse("foo.bar-1.2.3",    '-', "foo.bar", "1.2.3")
    verifyLibDependParse("foo-1.0.0-2.0.0",  '-', "foo", "1.0.0-2.0.0")

    // missing separator uses defVers, which defaults to wildcard
    verifyLibDependParse("foo",              ' ', "foo", "x.x.x")
    verifyLibDependParse("foo",              '-', "foo", "x.x.x")
    verifyEq(LibDepend.parse("foo", ' ', LibDependVersions("1.2.x")).toStr, "foo 1.2.x")

    // missing separator is an error when defVers is null
    verifyErr(ParseErr#) { LibDepend.parse("foo", ' ', null) }
    verifyErr(ParseErr#) { LibDepend.parse("foo", '-', null) }

    // invalid regardless of defVers
    verifyErr(ParseErr#) { LibDepend.parse("") }
    verifyErr(ParseErr#) { LibDepend.parse("foo bad") }
    verifyErr(ParseErr#) { LibDepend.parse("foo 1.2") }
    verifyErr(ParseErr#) { LibDepend.parse("not a libName 1.2.3") }
  }

  Void verifyLibDependParse(Str s, Int sep, Str name, Str vers)
  {
    x := LibDepend.parse(s, sep)
    verifyEq(x.name, name)
    verifyEq(x.versions, LibDependVersions(vers))
    verifyEq(x.toStr, "$name $vers")
    verifyDictEq((Dict)x, (Dict)LibDepend(name, LibDependVersions(vers)))
  }

  Void testLibVersionAsDepend()
  {
    v := RemoteLibVersion("foo.bar", Version("1.2.3"), "", LibDepend[,])
    d := v.asDepend
    verifyEq(d.name, "foo.bar")
    verifyEq(d.versions, LibDependVersions("1.2.3"))
    verifyEq(d.versions.contains(Version("1.2.3")), true)
    verifyEq(d.versions.contains(Version("1.2.4")), false)
    verifyEq(d.toStr, "foo.bar 1.2.3")
  }

//////////////////////////////////////////////////////////////////////////
// Etc.link
//////////////////////////////////////////////////////////////////////////

  Void testLink()
  {
    // empty
    verifyLink(Etc.linkWrap(Etc.dict0), Ref.nullRef, "-")

    // Etc.linkWrap (without spec)
    tags := ["fromRef":Ref("foo.bar"), "fromSlot":"baz"]
    verifyLink(Etc.linkWrap(Etc.makeDict(tags)), Ref("foo.bar"), "baz")

    // Etc.linkWrap (with spec)
    tags = ["fromRef":Ref("foo.bar"), "fromSlot":"baz", "spec":Ref("sys.comp::Link")]
    verifyLink(Etc.linkWrap(Etc.makeDict(tags)), Ref("foo.bar"), "baz")

    //  Etc.link
    verifyLink(Etc.link(Ref("foo.bar"), "baz"), Ref("foo.bar"), "baz")
  }

  Void verifyLink(Link link, Ref fromRef, Str fromSlot)
  {
    // echo("---> $link")

    verifyEq(link.fromRef,  fromRef)
    verifyEq(link.fromSlot, fromSlot)
    verifyEq(link["spec"],  Ref("sys.comp::Link"))

    tags := Str:Obj[:]
    tags["spec"] = link->spec
    if (!fromRef.isNull) tags["fromRef"]  = fromRef
    if (fromSlot != "-") tags["fromSlot"] = fromSlot
    verifyDictEq((Dict)link, tags)

    // verify Link.map returns same instance
    mapped := link.map |v, n| { v }
    verifySame(mapped.typeof, link.typeof)
  }

//////////////////////////////////////////////////////////////////////////
// Etc.links
//////////////////////////////////////////////////////////////////////////

  Void testLinks()
  {
    a := Etc.link(Ref("add-a"), "out")
    b := Etc.link(Ref("add-b"), "out")
    c := Etc.link(Ref("add-c"), "out")
    d := Etc.link(Ref("add-d"), "out")

    // empty
    verifyLinks(Etc.links(null), [:])

    // single
    w := Etc.makeDict(["in1":a])
    verifyLinks(Etc.links(w), ["in1":[a]])

    // list of single
    w = Etc.makeDict(["in1":[a]])
    verifyLinks(Etc.links(w), ["in1":[a]])

    // list of two
    w = Etc.makeDict(["spec":Ref("sys.comp::Links"), "in1":[a, b]])
    verifyLinks(Etc.links(w), ["in1":[a, b]])

    // combo
    w = Etc.makeDict(["in1":[a, b], "in2":c])
    verifyLinks(Etc.links(w), ["in1":[a, b], "in2":[c]])

    // test add (null)
    k := Etc.links(null)
    verifyLinks(k, [:])
    k = k.add("in3", a)
    verifyLinks(k, ["in3":[a]])

    // add dup single
    verifySame(k.add("in3", a), k)

    // add single
    k = k.add("in3", b)
    verifyLinks(k, ["in3":[a, b]])

    // add list dup
    verifySame(k.add("in3", a), k)
    verifySame(k.add("in3", b), k)

    // add list
    k = k.add("in3", c)
    verifyLinks(k, ["in3":[a, b, c]])

    // add new toSlot
    k = k.add("in4", c)
    verifyLinks(k, ["in3":[a, b, c], "in4":[c]])

    // remove not found
    verifySame(k.remove("bad", a), k)
    verifySame(k.remove("in3", d), k)
    verifySame(k.remove("in4", a), k)

    // remove list (middle)
    k = k.remove("in3", b)
    verifyLinks(k, ["in3":[a, c], "in4":[c]])

    // remove single
    k = k.remove("in4", c)
    verifyLinks(k, ["in3":[a, c]])

    // remove list again
    k = k.remove("in3", a)
    verifyLinks(k, ["in3":[c]])

    // remove list again down to zero
    k = k.remove("in3", c)
    verifyLinks(k, [:])
    verifySame(k, Etc.links(null))
  }

  Void verifyLinks(Links links, Str:Link[] expect)
  {
    verifyEq(links["spec"], Ref("sys.comp::Links"))

    // Links.each
    all := Link[,]
    expect.each |v, n| { all.addAll(v) }

    // Links.eachLink
    acc := Link[,]
    links.eachLink |n, x| { acc.add(x) }
    verifyEq(acc, all)

    // Links.on
    expect.each |v, n|
    {
      verifyEq(links.listOn(n), v)
    }

    // verify Links.map returns same instance
    mapped := links.map |v, n| { v }
    verifySame(mapped.typeof, links.typeof)
  }

//////////////////////////////////////////////////////////////////////////
// Common Supertype
//////////////////////////////////////////////////////////////////////////

  Void testCommonSuper()
  {
    ns := createNamespace(["ph", "ph.points", "ph.points.x"])

    verifyCommonSuper(ns, ["sys::Date", "sys::Str"], "sys::Scalar")
    verifyCommonSuper(ns, ["sys::Dict", "sys::List"], "sys::Collection")
    verifyCommonSuper(ns, ["sys::Unit", "ph::CurStatus"], "sys::Enum")
    verifyCommonSuper(ns, ["sys::Unit", "ph::Meter"], "sys::Obj")

    verifyCommonSuper(ns, ["ph::Meter", "ph::Meter"], "ph::Meter")
    verifyCommonSuper(ns, ["ph::ElecMeter", "ph::Meter"], "ph::Meter")
    verifyCommonSuper(ns, ["ph::AcElecMeter", "ph::Meter"], "ph::Meter")
    verifyCommonSuper(ns, ["ph::AcElecMeter", "ph::Equip"], "ph::Equip")
    verifyCommonSuper(ns, ["ph::AcElecMeter", "ph::Ahu"], "ph::Equip")
    verifyCommonSuper(ns, ["ph::AcElecMeter", "ph::Room"], "ph::PhEntity")

    verifyCommonSuper(ns, ["ph.points.x::DischargeAirTempSensor",
                           "ph.points.x::ReturnAirTempSensor"],
                           "ph.points::DuctAirTempSensor")

    verifyCommonSuper(ns, ["ph.points.x::DischargeAirTempSensor",
                           "ph.points.x::ReturnAirPressureSensor"],
                           "ph::NumberPoint")
  }

  Void verifyCommonSuper(Namespace ns, Str[] qnames, Str expect)
  {
    specs := qnames.map |qname->Spec| { ns.spec(qname) }
    // echo("==> $specs")
    actual := XetoUtil.commonSupertype(specs)
    // echo("  > $actual ?= $expect")
    verifyEq(actual.qname, expect)

    specs.reverse
    // echo("==> $specs")
    actual = XetoUtil.commonSupertype(specs)
    // echo("  > $actual ?= $expect")
    verifyEq(actual.qname, expect)
  }

//////////////////////////////////////////////////////////////////////////
// AutoName
//////////////////////////////////////////////////////////////////////////

  Void testAutoName()
  {
    1000.times |i| { verifyAutoName(i, "_$i") }
    verifyErr(ArgErr#) { XetoUtil.autoName(1001) }
  }

  Void verifyAutoName(Int i, Str expect)
  {
    actual := XetoUtil.autoName(i)
    verifyEq(actual, expect)
    verifySame(actual, XetoUtil.autoName(i))
  }

//////////////////////////////////////////////////////////////////////////
// Tags
//////////////////////////////////////////////////////////////////////////

  /*
  static Str[] tags()
  {
    s :=
     """absorption
        ac
        ac-elec
        ac-elec-meter
        ac-freq
        accumulate
        active
        active-energy
        active-power
        actuator
        ahu
        ahuZoneDelivery
        air
        air-conditioning-system
        air-exhaust-system
        air-input
        air-output
        air-system
        air-temp
        air-velocity
        air-ventilation-system
        airCooling
        airHandlingEquip
        airQuality
        airQualityZonePoints
        airRef
        airTerminalUnit
        airVolumeAdjustability
        alarm
        angle
        apparent
        apparent-energy
        apparent-power
        area
        assembly
        association
        ates
        atesClosedLoop
        atesDesign
        atesDoublet
        atesDoubletPaired
        atesMono
        atesUnidirectional
        atmospheric
        atmospheric-pressure
        avg
        bacnet
        barometric
        baseUri
        battery
        biomass
        biomassHeating
        blowdown
        blowdown-water
        blowdown-water-input
        blowdown-water-output
        blowdownWaterRef
        bluetooth
        boiler
        bool
        branchSelector
        bypass
        cable
        cav
        centrifugal
        ch2o
        ch2o-concentration
        ch4
        ch4-emission
        children
        childrenFlatten
        chilled
        chilled-water
        chilled-water-input
        chilled-water-output
        chilled-water-plant
        chilled-water-system
        chilledBeam
        chilledBeamZone
        chilledWaterCooling
        chilledWaterRef
        chiller
        chiller-absorption
        chiller-centrifugal
        chiller-reciprocal
        chiller-rotaryScrew
        chillerMechanism
        choice
        circ
        circuit
        cloudage
        cmd
        co
        co-concentration
        co2
        co2-concentration
        co2-emission
        co2e
        coal
        coalHeating
        coap
        coil
        cold
        cold-water
        coldDeck
        compressor
        computed
        computer
        concentration
        condensate
        condensate-input
        condensate-output
        condensateRef
        condenser
        condenser-water
        condenser-water-input
        condenser-water-output
        condenser-water-system
        condenserClosedLoop
        condenserCooling
        condenserLoop
        condenserOpenLoop
        condenserWaterRef
        conditioning
        conduit
        constantAirVolume
        containedBy
        contains
        controller
        controls
        controls-panel
        cool
        cool-water
        cooling
        coolingCapacity
        coolingCoil
        coolingOnly
        coolingProcess
        coolingTower
        coord
        crac
        cur
        cur-point
        curErr
        curStatus
        curVal
        current
        current-angle
        current-imbalance
        current-magnitude
        current-thd
        dali
        damper
        damper-actuator
        dataCenter
        date
        dateTime
        daytime
        dc
        dc-elec
        dc-elec-meter
        deadband
        def
        defx
        delta
        demand
        depends
        deprecated
        design
        dessicantDehumidifier
        device
        deviceRef
        dewPoint
        dict
        diesel
        directZone
        direction
        dis
        discharge
        diverting
        doas
        doc
        docAssociations
        docTaxonomy
        domestic
        domestic-cold-water-system
        domestic-hot-water-system
        domestic-water
        domestic-water-input
        domestic-water-output
        domestic-water-system
        domesticWaterRef
        dualDuct
        duct
        ductArea
        ductConfig
        ductDeck
        ductSection
        duration
        dxCooling
        dxHeating
        economizer
        economizing
        effective
        efficiency
        elec
        elec-current
        elec-demand
        elec-energy
        elec-input
        elec-meter
        elec-output
        elec-panel
        elec-power
        elec-system
        elec-volt
        elecHeating
        elecRef
        elevator
        emission
        enable
        energy
        entering
        enthalpy
        entity
        enum
        equip
        equipRef
        escalator
        evaporator
        evse
        evse-assembly
        evse-cable
        evse-equip
        evse-port
        evse-system
        exhaust
        export
        extraction
        faceBypass
        fan
        fan-motor
        fanPowered
        fcu
        feature
        feelsLike
        fileExt
        filetype
        filetype:csv
        filetype:json
        filetype:jsonld
        filetype:trio
        filetype:turtle
        filetype:zinc
        filter
        filterStr
        floor
        floorNum
        flow
        flow-meter
        flowInverter
        flue
        fluid
        flux
        freezeStat
        freq
        ftp
        fuelOil
        fuelOil-input
        fuelOil-output
        fuelOilHeating
        fuelOilRef
        fumeHood
        gas
        gasoline
        gasoline-input
        gasoline-output
        gasolineRef
        geoAddr
        geoCity
        geoCoord
        geoCountry
        geoCounty
        geoElevation
        geoPlace
        geoPostalCode
        geoState
        geoStreet
        grid
        ground
        ground-floor
        ground-water
        haystack
        header
        heat
        heatExchanger
        heatPump
        heatRecovery
        heatWheel
        heating
        heatingCoil
        heatingOnly
        heatingProcess
        hfc
        hfc-emission
        his
        his-point
        hisErr
        hisMode
        hisStatus
        hisTotalized
        hot
        hot-water
        hot-water-boiler
        hot-water-input
        hot-water-output
        hot-water-plant
        hot-water-system
        hotDeck
        hotWaterHeating
        hotWaterRef
        http
        humidifier
        humidifier-equip
        humidity
        hvac
        hvac-zone-space
        hvacMode
        hvacZonePoints
        ice
        id
        illuminance
        imap
        imbalance
        import
        indoorUnit
        infiltration
        inlet
        input
        inputs
        int
        intensity
        irradiance
        is
        isolation
        kind
        knx
        laptop
        leaving
        level
        lib
        lib:ph
        lib:phIct
        lib:phIoT
        lib:phScience
        light
        light-level
        lighting
        lighting-system
        lighting-zone-space
        lightingZonePoints
        liquid
        list
        load
        luminaire
        luminance
        luminous
        luminous-flux
        luminous-intensity
        magnitude
        makeup
        makeup-water
        makeup-water-input
        makeup-water-output
        makeupWaterRef
        mandatory
        marker
        mau
        max
        maxVal
        mech
        meter
        meterScope
        mime
        min
        minVal
        mixed
        mixing
        mobile
        mobile-phone
        modbus
        motor
        movingWalkway
        mqtt
        multiZone
        n2o
        n2o-emission
        na
        naturalGas
        naturalGas-input
        naturalGas-output
        naturalGasHeating
        naturalGasRef
        net
        network
        networkRef
        networking
        networking-device
        networking-router
        networking-switch
        neutralDeck
        nf3
        nf3-emission
        nh3
        nh3-concentration
        no2
        no2-concentration
        noSideEffects
        nodoc
        nosrc
        notInherited
        number
        o2
        o3
        o3-concentration
        obix
        occ
        occupancy
        occupants
        occupied
        of
        op
        op:about
        op:close
        op:defs
        op:filetypes
        op:hisRead
        op:hisWrite
        op:invokeAction
        op:libs
        op:nav
        op:ops
        op:pointWrite
        op:read
        op:watchPoll
        op:watchSub
        op:watchUnsub
        openEnum
        outdoorUnit
        output
        outputs
        outside
        panel
        parallel
        perimeterHeat
        pf
        pfc
        pfc-emission
        phase
        phaseCount
        phenomenon
        phone
        pipe
        pipeFluid
        pipeSection
        plant
        plantLoop
        pm01
        pm01-concentration
        pm10
        pm10-concentration
        pm25
        pm25-concentration
        point
        pointFunction
        pointGroup
        pointQuantity
        pointSubject
        pop3
        port
        power
        precipitation
        prefUnit
        pressure
        pressureDependent
        pressureIndependent
        primaryFunction
        primaryLoop
        process
        propane
        propaneHeating
        protocol
        pump
        pump-motor
        purge
        purge-water
        quality
        quantities
        quantity
        quantityOf
        rack
        radiantEquip
        radiantFloor
        radiator
        rated
        reactive
        reactive-energy
        reactive-power
        reciprocal
        reciprocalOf
        ref
        refrig
        refrig-input
        refrig-output
        refrig-system
        refrigRef
        reheat
        relationship
        remove
        return
        roof
        roof-floor
        room
        rotaryScrew
        router
        rtu
        run
        scalar
        secondaryLoop
        sensor
        series
        server
        server-computer
        serviceFactor
        sf6
        sf6-emission
        singleDuct
        singlePhase
        site
        siteMeter
        siteRef
        smtp
        snmp
        solar
        solar-irradiance
        solid
        sox
        sp
        space
        spaceRef
        span
        speed
        stage
        standby
        steam
        steam-boiler
        steam-input
        steam-output
        steam-plant
        steam-system
        steamHeating
        steamRef
        str
        submeter
        submeterOf
        substance
        subterranean
        subterranean-floor
        switch
        symbol
        system
        systemRef
        tablet
        tagOn
        tags
        tank
        tankSubstance
        temp
        tertiaryLoop
        thd
        thermal
        thermostat
        threePhase
        time
        total
        transient
        transitive
        tripleDuct
        tvoc
        tvoc-concentration
        tz
        unit
        unitVent
        unocc
        ups
        uri
        val
        valve
        valve-actuator
        variableAirVolume
        vav
        vav-parallel
        vav-series
        vavAirCircuit
        vavModulation
        vavZone
        velocity
        ventilation
        version
        verticalTransport
        vfd
        vfd-freq
        vfd-speed
        visibility
        volt
        volt-angle
        volt-imbalance
        volt-magnitude
        volume
        vrf
        vrf-coolingOnly-system
        vrf-equip
        vrf-heatPump-system
        vrf-heatRecovery-system
        vrf-indoorUnit
        vrf-indoorUnit-fcu
        vrf-outdoorUnit
        vrf-refrig-plant
        vrf-system
        warm
        warm-water
        water
        water-system
        waterCooling
        weather
        weather-point
        weatherCond
        weatherStation
        weatherStationRef
        well
        wetBulb
        wikipedia
        wind
        wind-direction
        wind-speed
        wire
        writable
        writable-point
        writeErr
        writeLevel
        writeStatus
        writeVal
        xstr
        yearBuilt
        zigbee
        zone
        zone-space
        zwave"""
    return s.splitLines
  }
  */
}

**************************************************************************
** TestNameDictReader
**************************************************************************

/*
@Js
internal class TestNameDictReader : NameDictReader
{
  new make(Int[] names, Obj[] vals)
  {
    this.names = names
    this.vals = vals
  }

  override Int readName() { names[i] }

  override Obj? readVal() { vals[i++] }

  Int[] names
  Obj[] vals
  Int i
}
