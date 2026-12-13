//
// Copyright (c) 2023, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   25 Feb 2023  Brian Frank  Creation
//

using concurrent
using util
using xeto
using haystack
using crypto

**
** Utility functions
**
@Js
const class XetoUtil
{

//////////////////////////////////////////////////////////////////////////
// Naming
//////////////////////////////////////////////////////////////////////////

  ** Return if valid lib name
  static Bool isLibName(Str n)
  {
    libNameErr(n) == null
  }

  ** If the given lib is is not a valid name return an error message,
  ** otherwise if its valid return return null.
  static Str? libNameErr(Str n)
  {
    if (n.isEmpty) return "Lib name cannot be the empty string"
    if (!n[0].isLower) return "Lib name must start with lowercase letter"
    if (!n[-1].isLower && !n[-1].isDigit) return "Lib name must end with lowercase letter or digit"
    for (i := 0; i<n.size; ++i)
    {
      ch := n[i]
      prev := i == 0 ? 0 : n[i-1]
      if (ch.isUpper) return "Lib name must be all lowercase"
      if (prev == '.' && !ch.isLower) return "Lib dotted name sections must begin with lowercase letter"
      if (ch.isLower || ch.isDigit) continue
      if (ch == '_' || ch == '.')
      {
        if (prev.isLower || prev.isDigit) continue;
        return "Invalid adjacent chars at pos $i";
      }
      if (ch == ' ') return "Lib name cannot contain spaces"
      return "Invalid lib name char '$ch.toChar' 0x$ch.toHex"
    }
    return null
  }

  ** Return if valid top-level type (or mixin) name
  static Bool isTypeName(Str n)
  {
    isSpecName(n) && n[0].isUpper
  }

  ** Return if valid slot name
  static Bool isSlotName(Str n)
  {
    isSpecName(n) && n[0].isLower
  }

  ** Return if valid function name - same as isSlotName
  static Bool isFuncName(Str n)
  {
    isSlotName(n)
  }

  ** Return if valid spec name
  static Bool isSpecName(Str n)
  {
    if (n.isEmpty) return false
    ch := n[0]

    // _123
    if (ch == '_') return n.all |c, i| { i == 0 || c.isDigit }

    // Foo_Bar_123
    if (!ch.isAlpha) return false
    return n.all |c| { c.isAlphaNum || c == '_' }
  }

  ** Return if valid instance id/name (and must not start with uppercase)
  static Bool isInstanceName(Str n)
  {
    Ref.isId(n) && !n[0].isUpper && !n.contains(":")
  }

  ** Return if name is "_" + digits
  static Bool isAutoName(Str n)
  {
    if (n.size < 2 || n[0] != '_' || !n[1].isDigit) return false
    for (i:=2; i<n.size; ++i) if (!n[i].isDigit) return false
    return true
  }

  ** Fantom type the value of a slot must fit, which is the one
  ** place it is decided for a comp, a widget or any other object with
  ** typed slots.  It is the type the slot's spec is bound to, but for
  ** the two which have no one type: an or of types, and a scalar which
  ** is bound to no class.  Nullable is not considered
  static Type slotFantomType(Spec slot)
  {
    if (slot.isOr) return Obj#
    t := slot.type.fantomType
    return t === Scalar# ? Obj# : t
  }

  ** Item type of a collection/ref spec resolved to a named type.  An
  ** inline parameterized item such as "Ref<of:Foo>" compiles to an auto
  ** named spec which carries no binding and no useful name of its own,
  ** so walk to the named type it parameterizes.  A maybe item such as
  ** "Ref?" is also auto named but its nullability is the whole point,
  ** so it is returned as-is.  Use this instead of `Spec.of` whenever
  ** the answer is used as a type rather than inspected for its own meta.
  static Spec? ofType(Spec spec, Bool checked := true)
  {
    of := spec.of(false)
    while (of != null && isAutoName(of.name) && !of.isMaybe) of = of.base
    if (of != null) return of
    if (checked) throw UnresolvedErr("No 'of' type specified: $spec.qname")
    return null
  }

  ** Resolve spec within lib by dotted name path such as "Foo" or "Foo.bar"
  static Spec? libSpec(Lib lib, Str name)
  {
    names := name.split('.', false)
    spec := lib.spec(names.first, false)
    for (i:=1; spec != null && i<names.size; ++i) spec = spec.member(names[i], false)
    return spec
  }

  ** Map value to its spec: dicts by their spec tag, Fantom types thru
  ** their bindings, scalar wrappers by their qname.  All qnames funnel
  ** thru the given resolver so the compiler can overlay the lib under
  ** compile.  Returns null if the value cannot be mapped.
  static Spec? specOf(MSys sys, Obj? val, |Str->Spec?| resolve)
  {
    if (val == null) return sys.none

    // dict handling
    dict := val as Dict
    if (dict != null)
    {
      specRef := dict["spec"] as Ref
      if (specRef == null) return sys.dict
      return resolve(specRef.id)
    }

    // look in Fantom class hiearchy
    type := val as Type ?: val.typeof
    bindings := SpecBindings.cur
    for (Type? p := type; p.base != null; p = p.base)
    {
      binding := bindings.forType(p) ?: p.mixins.eachWhile |m->SpecBinding?| { bindings.forType(m) }
      if (binding != null) return resolve(((SpecBinding)binding).spec)
    }

    // fallbacks
    if (val is Scalar) return resolve(((Scalar)val).qname)
    if (type.fits(List#)) return sys.list
    if (type.fits(Grid#)) return sys.grid
    return null
  }

  ** Iterate the types of loaded libs that nominally are given type.  The
  ** namespace may still be under construction during lib compiles,
  ** so only touch libs that resolve as loaded.
  static Void eachLoadedTypeThatIs(MNamespace ns, Spec type, |Spec| f)
  {
    ns.versions.each |v|
    {
      lib := ns.lib(v.name, false)
      if (lib != null) lib.types.each |x| { if (x.isa(type)) f(x) }
    }
  }

  ** Generate an auto name of "_0", "_1", etc.
  ** This method must be called in incrementing order for a given thread
  static Str autoName(Int i)
  {
    // check cache
    autoNames := (Str[])autoNamesRef.val
    if (i < autoNames.size) return autoNames[i]

    // lock, try again, and add new one
    autoNameLock.lock
    try
    {
      // check again
      autoNames = (Str[])autoNamesRef.val
      if (i < autoNames.size) return autoNames[i]

      //  i should be size
      if (i != autoNames.size) throw ArgErr("Out of order: $i")

      // build new one and cache
      s := i.toStr
      n := StrBuf(1+s.size).addChar('_').add(s).toStr
      autoNamesRef.val = autoNames.dup.add(n).toImmutable
      return n
    }
    finally autoNameLock.unlock
  }
  private const static Lock autoNameLock := Lock.makeReentrant
  private const static AtomicRef autoNamesRef := AtomicRef(Str[,].toImmutable)

  ** Convert "fooBarBaz" or "FooBarBaz" to "foo.bar.baz".
  static Str camelToDotted(Str name, Int dot := '.')
  {
    s := StrBuf(name.size + 4)
    name.each |char|
    {
      if (char.isUpper)
      {
        if (!s.isEmpty) s.addChar(dot)
        s.addChar(char.lower)
      }
      else
      {
        s.addChar(char)
      }
    }
    return s.toStr
  }

  ** Convert "fooBarBaz" or "FooBarBaz" to "foo-bar-baz".
  static Str camelToDashed(Str name)
  {
    camelToDotted(name, '-')
  }

  ** Convert "fooBarBaz" or "FooBarBaz" to "foo_bar_baz".
  static Str camelToSnake(Str name)
  {
    camelToDotted(name, '_')
  }

  ** Convert "foo.bar.baz" to "fooBarBaz"
  static Str dottedToCamel(Str name, Int dot := '.')
  {
    s := StrBuf(name.size)
    capitalize := false
    name.each |char|
    {
      if (char == dot)
        capitalize = true
      else if (capitalize)
        { s.addChar(char.upper); capitalize = false }
      else
        s.addChar(char)
    }
    return s.toStr
  }

  ** Convert "foo-bar-baz" to "fooBarBaz"
  static Str dashedToCamel(Str name)
  {
    dottedToCamel(name, '-')
  }

  ** Build qname from optional lib and simple name
  static Str qname(Str? lib, Str name)
  {
    if (lib == null) return name
    return StrBuf(lib.size+2+name.size).add(lib).add("::").add(name).toStr
  }

  ** Return if string has a "::"
  static Bool isQname(Obj qname)
  {
    s := qname.toStr
    colon := s.index(":")
    if (colon == null || colon < 1 || colon+2 >= s.size || s[colon+1] != ':') return false
    return true
  }

  ** Convert "foo.bar::Baz" to simple name "Baz" or null if no "::"
  static Str? qnameToName(Obj qname)
  {
    s := qname.toStr
    colon := s.index(":")
    if (colon == null || colon < 1 || colon+2 >= s.size || s[colon+1] != ':') return null
    return s[colon+2..-1]
  }

  ** Convert "foo.bar::Baz" to lib name "foo.bar" or null if no "::"
  static Str? qnameToLib(Obj qname)
  {
    s := qname.toStr
    colon := s.index(":")
    if (colon == null || colon < 1 || colon+2 >= s.size || s[colon+1] != ':') return null
    return s[0..<colon]
  }

  ** Convert "foo.bar::Baz.x.y.z" to "x.y.z" or null.
  static Str? qnameToSlotPath(Obj qname)
  {
    s := qname.toStr
    colon := s.index(":")
    if (colon == null || colon < 1 || colon+2 >= s.size || s[colon+1] != ':') return null
    dot := s.index(".", colon+1)
    if (dot == null) return null
    return s[dot+1..-1]
  }

  ** Convert a list of Str or Ref qnames into the unique list of libraries
  static Str[] qnamesToLibs(Obj[] qnames)
  {
    if (qnames.isEmpty) return Str#.emptyList
    acc := Str:Str[:]
    qnames.each |qname|
    {
      lib := qnameToLib(qname)
      if (lib != null) acc[lib] = lib
    }
    return acc.vals
  }

  ** Convert a list of dicts with "spec" tag to unique lib names
  static Str[] dataToLibs(Dict[] recs)
  {
    // get all unique lib names
    acc := Str:Str[:]
    recs.each |row|
    {
      spec := row["spec"] as Ref
      if (spec == null) return
      libName := XetoUtil.qnameToLib(spec.toStr)
      if (libName == null) return
      acc[libName] = libName
    }
    return acc.keys
  }

  ** Convert a lib name like "foo.bar.baz" to "baz"
  static Str lastDottedName(Str n)
  {
    dot := n.indexr(".")
    if (dot == null) return n
    return n[dot+1..-1]
  }

  ** Project companion lib name
  static const Str companionLibName := "proj"

//////////////////////////////////////////////////////////////////////////
// Lib File Names
//////////////////////////////////////////////////////////////////////////

  ** Return if valid published file name in a lib; this applies to
  ** source files, resource file names, and the directory names
  static Bool isPublishFileName(Str n)
  {
    publishFileNameErr(n) == null
  }

  ** Return if valid published file path in a lib; this applies to
  ** source files, resource file names, and the directory names
  static Bool isPublishFilePath(Uri uri)
  {
    uri.path.all |n| { isPublishFileName(n) }
  }

  ** If the given lib file name is not valid published file return an error
  ** message, otherwise if its valid return null.  File names must map directly
  ** to a URI path section without any escaping, so we restrict them to ASCII
  ** alphanumerics plus "-", "_", and "." (the "~" char is unreserved in URIs,
  ** but we reserve it for infrastructure use).
  static Str? publishFileNameErr(Str n)
  {
    if (n.isEmpty) return "File name cannot be the empty string"
    for (i := 0; i<n.size; ++i)
    {
      ch := n[i]
      if (ch.isAlphaNum && ch < 128) continue
      if (ch == '-' || ch == '_' || ch == '.') continue
      if (ch == ' ') return "File name cannot contain spaces"
      if (ch == '~') return "File name cannot contain reserved char '~'"
      if (ch >= 128) return "File name cannot contain non-ASCII char '$ch.toChar' 0x$ch.toHex"
      return "Invalid file name char '$ch.toChar' 0x$ch.toHex"
    }
    if (isXetoSystemFile(n)) return "File name cannot use reserved prefix '$xetoSystemFilePrefix'"
    return null
  }

  ** Is given file auto-publish - xeto source files and chapters
  static Bool isPublishIntrinsic(Uri uri) { uri.ext == "xeto" || isChapter(uri) }

  ** Does the given lib file uri set the hasDist lib flag.  The "dist"
  ** directory is where a lib's client side build output is packaged:
  ** the JavaScript, the CSS, etc.  Files are matched by directory not by
  ** extension so a new output format needs no new convention.
  static Bool isDist(Uri uri) { uri.path.size == 2 && uri.path[0] == "dist" }

  ** Is the given lib file uri a documentation chapter.  Chapters are the
  ** markdown files at the lib root: they take a name in the lib's doc
  ** name space alongside the specs and instances, so they are the only
  ** files which can collide with them.  Markdown nested under a
  ** subdirectory is an ordinary resource file.
  static Bool isChapter(Uri uri) { uri.path.size == 1 && uri.ext == "md" }

  ** Is the given file name reserved by `xetoFilePrefix`.  We match the
  ** prefix rather than a fixed list so that a lib packaged by a newer
  ** build may carry system files this build does not know about.
  static Bool isXetoSystemFile(Str n) { n.startsWith(xetoSystemFilePrefix) }

  ** Does given filename start with "."
  static Bool isHiddenFile(Str n) { n.startsWith(".") }

  ** Prefix reserved for the system files the build packages into a
  ** xetolib zip root.  These are never lib files: they are written by the
  ** packager and read back by the system, so they are never parsed nor
  ** exposed via `xeto::LibFiles`
  const static Str xetoSystemFilePrefix := "xeto-"

  ** Zip entry uri of `xetoMetaPropsName`
  const static Uri xetoMetaPropsUri := `/xeto-meta.props`

  ** Zip entry uri of `xetoBuildPropsName`
  const static Uri xetoBuildPropsUri := `/xeto-build.props`

//////////////////////////////////////////////////////////////////////////
// Literals
//////////////////////////////////////////////////////////////////////////

  ** Return if string is a valid unquoted number literal
  static Bool isUnquotedNum(Str s)
  {
    if (s.isEmpty) return false
    if (!s[0].isDigit) return false
    return s.all |c| { isUnquotedNumChar(c) }
  }

  ** Return if string is a valid unquoted number literal char
  static Bool isUnquotedNumChar(Int c)
  {
    c.isAlphaNum || c == '-' || c == '.' || c == '$' || c == ':' || c == '/' || c == '%' || c > 128
  }

  ** Xeto quoted string (we don't escape $ like Fantom Str.toCode)
  static Str strToCode(Str s)
  {
    buf := StrBuf(2 + s.size)
    buf.addChar('"')
    s.each |ch|
    {
      esc := ch < 127 ? strEscapes.get(ch) : null
      if (esc != null) buf.add(esc); else buf.addChar(ch)
    }
    return buf.addChar('"').toStr
  }

  ** Xeto quoted lookup table
  const static Str?[] strEscapes
  static
  {
    acc := Str?[,]
    acc.size = 127
    (0 ..< ' ').each |i| { acc[i] = "\\u{" + i.toHex + "}" }
    acc['\n'] = Str<|\n|>
    acc['\r'] = Str<|\r|>
    acc['\f'] = Str<|\f|>
    acc['\t'] = Str<|\t|>
    acc['\\'] = Str<|\\|>
    acc['"']  = Str<|\"|>
    strEscapes = acc
  }

//////////////////////////////////////////////////////////////////////////
// Reserved Names
//////////////////////////////////////////////////////////////////////////

  ** Is the given spec name reserved
  static Bool isReservedSpecName(Str n)
  {
    if (n == "Pragma") return true
    return false
  }

  ** Is the given instance name reserved
  static Bool isReservedInstanceName(Str n)
  {
    if (n == "pragma") return true
    if (n.startsWith("doc-")) return true
    if (n.startsWith("_")) return true
    if (n.startsWith("~")) return true
    return false
  }

//////////////////////////////////////////////////////////////////////////
// Spec Dict Representation
//////////////////////////////////////////////////////////////////////////

  const static Ref specSpecRef := Ref("sys::Spec")

  static Obj? specGet(Spec x, Str name)
  {
    if (name == "id")   return x.id
    if (name == "name") return x.name
    if (name == "spec") return specSpecRef
    if (x.isType)
    {
      if (name == "base") return x.base?.id
    }
    else
    {
      if (name == "type") return x.type.id
    }
    return x.meta.get(name)
  }

  static Bool specHas(Spec x, Str name)
  {
    if (name == "id")    return true
    if (name == "name")  return true
    if (name == "spec")  return true
    if (name == "base")  return x.isType && x.base != null
    if (name == "type")  return !x.isType
    return x.meta.has(name)
  }

  static Bool specMissing(Spec x, Str name)
  {
    if (name == "id")   return false
    if (name == "name") return false
    if (name == "spec") return false
    if (name == "base") return !x.isType || x.base == null
    if (name == "type") return x.isType
    return x.meta.missing(name)
  }

  static Void specEach(Spec x, |Obj val, Str name| f)
  {
    f(x.id, "id")
    f(x.name, "name")
    f(specSpecRef, "spec")
    if (x.isType)
    {
      if (x.base != null) f(x.base.id, "base")
    }
    else
    {
      f(x.type.id, "type")
    }
    x.meta.each(f)
  }

  static Obj? specEachWhile(Spec x, |Obj val, Str name->Obj?| f)
  {
    r := f(x.id, "id");          if (r != null) return r
    r  = f(x.name, "name");      if (r != null) return r
    r  = f(specSpecRef, "spec"); if (r != null) return r
    if (x.isType)
    {
      if (x.base != null) { r = f(x.base.id, "base"); if (r != null) return r }
    }
    else
    {
      r = f(x.type.id, "type"); if (r != null) return r
    }
    return x.meta.eachWhile(f)
  }

  static Obj? specTrap(Spec x, Str name, Obj?[]? args := null)
  {
    val := specGet(x, name)
    if (val != null) return val
    return x.meta.trap(name, args)
  }

  ** Is the given spec a slot that covariantly narrows its base's type.
  ** Works for both AST specs and assembled specs.
  static Bool isCovariantOverride(Spec x)
  {
    if (!x.isMember) return false
    base := x.base
    if (base == null || base.isEnum) return false
    return base.type !== x.type
  }

  ** Map a xeto slot name to the name of its Fantom slot: a value
  ** slot is a field and a func slot is a method.
  **  - `readonly` is `ro` and `default` is `def`
  **  - any other Fantom keyword or a slot of `sys::Obj` has a
  **    leading underbar: `_new`, `_is`, `_equals`
  **  - any other name is itself
  static Str toFantomSlotName(Str name)
  {
    if (name == "readonly") return "ro"
    if (name == "default") return "def"
    return fantomReserved.containsKey(name) ? "_" + name : name
  }

  ** Map the name of a Fantom slot to the xeto slot name which is
  ** mapped to it.  A Fantom `def` is `default` here, but may also be a
  ** xeto slot named `def`, so check for that name first.
  static Str fromFantomSlotName(Str name)
  {
    if (name == "ro") return "readonly"
    if (name == "def") return "default"
    return name.startsWith("_") && fantomReserved.containsKey(name[1..-1]) ? name[1..-1] : name
  }

  ** Fantom keywords and the slots of sys::Obj
  private static const Str:Str fantomReserved := Str:Str[:].setList(
    ("abstract as assert break case catch class const continue default do else false final " +
     "finally for foreach if internal is isnot it mixin native new null once override private " +
     "protected public readonly return static super switch this throw true try using virtual " +
     "volatile void while " +
     "compare echo equals hash isImmutable make toImmutable toStr trap typeof with").split)

  ** Map lib to the candidate type names for its Fantom funcs class
  ** in priority order.  If the lib declares libExt then that spec name
  ** minus its Ext suffix is the only candidate.  Otherwise try the full
  ** dotted lib name camel cased, then just its last name; for example
  ** "sys.api" maps to ["SysApiFuncs", "ApiFuncs"].
  static Str[] fantomFuncTypeNames(Lib lib)
  {
    libExt := lib.meta["libExt"]?.toStr
    if (libExt != null)
    {
      name := qnameToName(libExt)
      if (name.endsWith("Ext")) name = name[0..-4]
      return [name + "Funcs"]
    }

    names := lib.name.split('.')
    tail  := names.last.capitalize + "Funcs"
    if (names.size == 1) return [tail]
    return [names.join("") |n| { n.capitalize } + "Funcs", tail]
  }

//////////////////////////////////////////////////////////////////////////
// Dirs
//////////////////////////////////////////////////////////////////////////

  ** Return "{work}" for source path of "{work}/src/xeto/{name}".
  static File? srcToWorkDir(LibVersion v)
  {
    srcPath := v.file.path
    if (srcPath.size < 4 || srcPath[-3] != "src" || srcPath[-2] != "xeto" || srcPath[-1] != v.name)
      throw Err("Non-standard src dir: $v [$v.file]")
    return (v.file + `../../../`).normalize
  }

  ** Return "{work}/lib/xeto/{name}.xetolib" for zip path.
  static File? srcToLibZip(LibVersion v)
  {
    srcToWorkDir(v) + `lib/xeto/${v.name}.xetolib`
  }

//////////////////////////////////////////////////////////////////////////
// Coercion
//////////////////////////////////////////////////////////////////////////

  ** To floating point number
  static Float? toFloat(Obj? x)
  {
    if (x == null) return x
    if (x is Number) return ((Number)x).toFloat
    if (x is Num) return ((Num)x).toFloat
    return null
  }

//////////////////////////////////////////////////////////////////////////
// CLI
//////////////////////////////////////////////////////////////////////////

  ** Print unicode X and msg/trace.  Return 1
  static Int printErr(Str msg, Err? err := null )
  {
    echo("\u274C $msg")
    if (err != null) err.trace
    return 1
  }

  ** Print unicode check and msg.  Return 0
  static Int printOk(Str msg)
  {
    echo("\u2705 $msg")
    return 0
  }

  ** Encode dict to Fantom props syntax, one prop per tag encoded as zinc val
  static Str:Str dictToProps(Str prefix, Dict d)
  {
    if (!prefix.endsWith(".")) throw ArgErr("prefix must end with dot")
    acc := Str:Str[:]
    acc.ordered = true
    d.each |v, n|
    {
      zinc := ZincWriter.valToStr(v)
      if (zinc.contains("\n")) throw ArgErr("Cannot encode value: $v [v.typeof]")
      acc[prefix+n] = zinc
    }
    return acc
  }

  ** Decode Fantom props file back to zinc
  static Dict propsToDict(Str prefix, Str:Str props, Str[]? skip := null)
  {
    acc := Str:Obj[:]
    acc.ordered = true
    props.each |pv, pn|
    {
      if (!pn.startsWith(prefix)) return

      dn := pn[prefix.size..-1]
      if (skip != null && skip.contains(dn)) return

      dv := ZincReader(pv.in).readVal
      acc[dn] = dv
    }
    return Etc.dictFromMap(acc)
  }

//////////////////////////////////////////////////////////////////////////
// Opts
//////////////////////////////////////////////////////////////////////////

  ** Boolean option
  static Bool optBool(Dict? opts, Str name, Bool def)
  {
    v := opts?.get(name)
    if (v === Marker.val) return true
    if (v is Bool) return v
    return def
  }

  ** Integer option
  static Int optInt(Dict? opts, Str name, Int def)
  {
    v := opts?.get(name)
    if (v is Int) return v
    if (v is Number) return ((Number)v).toInt
    return def
  }

  ** Get logging function from options
  static |XetoLogRec|? optLog(Dict? opts, Str name)
  {
    if (opts == null) return null
    x := opts.get(name)
    if (x == null) return null
    if (x is Unsafe) x = ((Unsafe)x).val
    if (x is Func) return x
    throw Err("Expecting |XetoLogRec| func for $name.toCode [$x.typeof]")
  }

  ** Standard option to fidellity level mapping
  static XetoFidelity optFidelity(Dict? opts)
  {
    if (optBool(opts, "haystack", false)) return XetoFidelity.haystack
    return XetoFidelity.full
  }

  ** Standard option for JSON boxing mode.  Defaults to auto so that an
  ** encoding is lossless unless the caller opts out: at none a Date reads
  ** back as Str and a bare JSON number as Int.  A producer which writes
  ** for a schema must pin none explicitly - see `JsonExporter`.
  static JsonBoxMode optBox(Dict? opts)
  {
    x := opts?.get("box")
    if (x is Str) x = JsonBoxMode.fromStr(x.toStr, false)
    if (x is JsonBoxMode) return x
    return JsonBoxMode.auto
  }

  ** Get the key "versions" as LibDependVersions
  static LibDependVersions? optVersionConstraints(Dict? opts)
  {
    v := opts?.get("versions")
    if (v == null) return null
    if (v is Str) return LibDependVersions.fromStr(v.toStr)
    return v
  }

//////////////////////////////////////////////////////////////////////////
// Meta
//////////////////////////////////////////////////////////////////////////

  ** Merge in own meta with special handling for Remove
  static Void addOwnMeta(Str:Obj acc, Dict own)
  {
    if (own.isEmpty) return
    own.each |v, n|
    {
      if (v === None.val)
        acc.remove(n)
      else
        acc[n] = v
    }
  }

  ** Choke point to map grid to its spec ref
  static Ref gridSpecRef(Grid grid)
  {
    grid.meta["spec"] as Ref ?: Ref("sys::Grid")
  }

  ** Choke point to map grid column to its spec ref
  static Ref? gridColSpecRef(Col col)
  {
    col.meta["of"] as Ref
  }

  ** Choke point to map grid to its default row spec ref
  static Ref? gridOfSpecRef(Grid grid)
  {
    grid.meta["of"] as Ref
  }

//////////////////////////////////////////////////////////////////////////
// Inheritance
//////////////////////////////////////////////////////////////////////////

  static Spec[] bases(Spec x)
  {
    if (x.isCompound) return x.ofs
    if (x.base == null) return Spec#.emptyList
    return Spec[x.base].ro
  }

  static Void eachBase(Spec x, |Spec| f)
  {
    if (x.isCompound)
    {
      x.ofs.each(f)
    }
    else if (x.base != null)
    {
      f(x.base)
    }
  }

  static Void eachInherited(Spec x, |Spec| f)
  {
    f(x)
    if (x.isCompound && x.isAnd)
      x.ofs.each |of| { eachInherited(of, f) }
    else if (x.base != null)
      eachInherited(x.base, f)
  }

  static SpecMap globals(Spec base)
  {
    acc := SpecMap[,]
    eachInherited(base) |x|
    {
      g := x.globalsOwn
      if (g.isEmpty) return
      if (acc.containsSame(g)) return
      acc.add(g)
    }
    return SpecMap(acc)
  }

  static Spec? member(Spec base, Str name, Bool checked := true)
  {
    x := base.members.get(name, checked)
    if (x != null) return x
    if (checked) throw UnknownSpecErr("Member not found: ${base.qname}.${name}")
    return null
  }

//////////////////////////////////////////////////////////////////////////
// Is-A
//////////////////////////////////////////////////////////////////////////

  ** Return if a is a direct subtype of b
  static Bool isDirectSubtype(Spec a, Spec b)
  {
    if (a.base === b) return true
    if (a.isAnd) return a.bases.any |x| { x === b }
    return false
  }

  ** Return if a is-a b by nominal typing
  static Bool isa(Spec a, Spec b) { walk(a, b, true, false) }

  ** Return if a fits b: nominal is-a or computed sugar fits
  static Bool fits(Spec a, Spec b) { walk(a, b, true, true) }

  ** Shared is-a walk; fits adds computed sugar fits at the top
  private static Bool walk(Spec a, Spec b, Bool isTop, Bool fits)
  {
    // check if a and b are the same
    if (same(a, b)) return true

    // if A is "maybe" type, then it also matches None
    if (b.isNone && a.isMaybe && isTop) return true

    // if A is sys::And type, then check any of A.ofs is B
    if (a.isAnd)
    {
      ofs := a.ofs(false)
      if (ofs != null && ofs.any |x| { fits ? x.fits(b) : x.isa(b) }) return true
    }

    // if A is sys::Or type, then check all of A.ofs is B
    if (a.isOr)
    {
      ofs := a.ofs(false)
      if (ofs != null && ofs.all |x| { fits ? x.fits(b) : x.isa(b) }) return true
    }

    // if B is sys::Or type, then check if A is any of B.ofs
    if (b.isOr)
    {
      ofs := b.ofs(false)
      if (ofs != null && ofs.any |x| { fits ? a.fits(x) : a.isa(x) }) return true
    }

    // check a's base type
    if (a.base != null && walk(a.base, b, false, fits)) return true

    // sugar fits is computed from anchor and constraints
    if (fits && isTop && a.isSugar && b.isSugar && !a.isAst && !b.isAst) return MSugar.fits(a.sugar, b.sugar)

    return false
  }

  ** Same spec by identity; an extended spec is the same as the spec it
  ** wraps, and an AST spec is the same as its compiled peer in a
  ** dependency or the namespace overlay
  private static Bool same(Spec a, Spec b)
  {
    if (a === b) return true
    if ((a is WrapSpec || b is WrapSpec) && unwrap(a) === unwrap(b)) return true
    return (a.isAst || b.isAst) && a.qname == b.qname
  }

  private static Spec unwrap(Spec x) { (x as WrapSpec)?.m ?: x }

  ** Map enum value to its string key or null: Str key, Scalar,
  ** or Fantom value bound to an enum spec such as Enum, Unit, TimeZone
  static Str? enumKey(Obj? val)
  {
    if (val is Str)       return val
    if (val is Scalar)    return ((Scalar)val).val
    if (val is KeyedEnum) return ((KeyedEnum)val).key
    if (val is Enum)      return ((Enum)val).name
    if (val is Unit)      return ((Unit)val).symbol
    if (val is TimeZone)  return ((TimeZone)val).name
    return null
  }

  ** Return if val whose spec is t fits spec: t fits spec including
  ** computed sugar fits, or for sugar a dict whose spec is-a the
  ** nominal anchor and whose tags satisfy the constraints
  static Bool fitsVal(Spec t, Obj? val, Spec spec)
  {
    if (t.fits(spec)) return true
    dict := val as Dict
    if (dict == null || !spec.isSugar) return false
    MSugar sugar := spec.sugar
    return t.isa(sugar.anchor) && sugar.matches(dict)
  }

  ** Given a list of specs, remove any specs that are
  ** supertypes of other specs in this same list:
  **
  **     [Equip, Meter, ElecMeter, Vav]  => ElecMeter, Vav
  static Spec[] excludeSupertypes(Spec[] list)
  {
    if (list.size <= 1) return list.dup

    acc := List(list.of, list.size)
    list.each |spec|
    {
      // check if this type has subtypes in our match list
      hasSubtypes := list.any |x| { x !== spec && x.isa(spec) }

      // add it to our best accumulator only if no subtypes
      if (!hasSubtypes) acc.add(spec)
    }
    return acc
  }

  ** Given a list of specs, find the most specific common
  ** supertype they all share.
  static Spec commonSupertype(Spec[] specs)
  {
    if (specs.isEmpty) throw ArgErr("Must pass at least one spec")
    if (specs.size == 1) return specs[0]
    best := specs.first
    specs.eachRange(1..-1) |spec|
    {
      best = commonSupertypeBetween(best, spec)
    }
    return best
  }

  ** Find the most common supertype between two specs.
  ** In the case of and/or types we only work first ofs
  static Spec commonSupertypeBetween(Spec a, Spec b)
  {
    if (a === b) return a
    if (a.isa(b)) return b
    if (b.isa(a)) return a
    if (a.base == null) return a
    if (b.base == null) return b
    return commonSupertypeBetween(a.bases.first, b.bases.first)
  }

//////////////////////////////////////////////////////////////////////////
// Fidelity
//////////////////////////////////////////////////////////////////////////

  ** Convert Xeto full level fidelity to a Haystack fidelity
  static Obj? toHaystack(Obj? x)
  {
    if (x == null) return x
    kind := Kind.fromVal(x, false)
    if (kind != null)
    {
      if (kind.isDict) return toHaystackDict(x)
      if (kind.isList) return toHaystackList(x)
      return x
    }
    if (x is Num) return Number.makeNum(x)
    if (x is Duration) return Number.makeDuration(x, null)
    return x.toStr
  }

  ** Convert one scalar from Haystack fidelity to the full fidelity
  ** of its spec: the inverse of `toHaystack`.  A Str becomes the
  ** scalar type of the spec, such as a TimeZone or an enum, and a
  ** Number becomes an Int, Float or Duration.  A value which does
  ** not convert is returned as it is.
  static Obj? fromHaystack(Spec spec, Obj? x)
  {
    type := spec.type
    if (x == null || type.isHaystack || !type.isScalar) return x
    if (x is Str) return type.binding.decodeScalar(x, false) ?: x
    num := x as Number
    if (num == null) return x
    switch (type.binding.type)
    {
      case Int#:      return num.toInt
      case Float#:    return num.toFloat
      case Duration#: return num.toDuration(false) ?: x
    }
    return x
  }

  ** Convert Xeto full level fidelity to a Haystack fidelity
  static Dict toHaystackDict(Dict x)
  {
    x.map |v, n| { toHaystack(v) }
  }

  ** Convert Xeto full level fidelity to a Haystack fidelity
  static List toHaystackList(List x)
  {
    of := Obj#
    if (x.of.isNullable) of = of.toNullable
    acc := List(of, x.size)
    x.each |v| { acc.add(toHaystack(v)) }
    return acc
  }

//////////////////////////////////////////////////////////////////////////
// Misc
//////////////////////////////////////////////////////////////////////////

  ** Return if lib name `d` is under lib `x` name's dependency graph
  static Bool isInDepends(Namespace ns, Str x, Str d)
  {
    if (x == d) return true

    lib := ns.version(x, false)
    if (lib == null) return false

    return lib.depends.any |q| { isInDepends(ns, q.name, d) }
  }

  static Bool isDictList(Obj x)
  {
    list := x as List
    if (list == null || list.isEmpty) return false
    if (list.of.fits(Dict#)) return true
    return list.all { it is Dict }
  }

}

