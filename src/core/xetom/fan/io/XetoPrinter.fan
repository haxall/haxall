//
// Copyright (c) 2025, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   29 Aug 2025  Brian Frank  Creation
//

using concurrent
using util
using xeto
using haystack

**
** XetoPrinter is used to print Xeto source code for specs and instances
**
@Js
class XetoPrinter
{

//////////////////////////////////////////////////////////////////////////
// Construction
//////////////////////////////////////////////////////////////////////////

  ** Constructor
  new make(MNamespace ns, OutStream out := Env.cur.out, Dict? opts := null)
  {
    if (opts == null) opts = Etc.dict0
    this.ns   = ns
    this.out  = out
    this.opts = opts
    this.noSort            = opts.has("noSort")
    this.qnameForce        = opts.has("qnameForce")
    this.noDocComment      = opts.has("noDocComment")
    this.showInferredTypes = opts.has("showInferredTypes")
    this.quoteNums         = opts.has("quoteNums")
  }

//////////////////////////////////////////////////////////////////////////
// Specs
//////////////////////////////////////////////////////////////////////////

  ** Output a spec
  This spec(Spec spec)
  {
    doSpec(XpReflectSpec(spec))
  }

  ** Common implementation for reflect Spec and AST dict
  private This doSpec(XpSpec x)
  {
    // doc
    if (x.doc != null) this.doc(x.doc)

    // name: Type <meta> "val"; globals prefixed with "*"
    tab
    if (x.isGlobal) wc('*')
    if (x.isBareMarker)
    {
      w(x.name)
    }
    else if (x.isEnumItem || x.isMixinOverride)
    {
      // type comes from the context - an enum item from its parent, a
      // mixin slot from the slot it overrides: "name <meta>"
      w(x.name)
      metaHeader(x)
    }
    else if (x.isMixin)
    {
      // mixin is declared by its "+" prefix: "+Name <meta>"
      wc('+').w(x.name)
      metaHeader(x)
    }
    else
    {
      if (x.showName) w(x.name).wc(':')
      if (x.showType(showInferredTypes)) sp.type(x.type)
      metaHeader(x)
      if (x.showVal) sp.specVal(x.val)
    }

    // if no body, all done
    if (!x.hasBody) return nl

    // { ... }
    sp.w("{").nl
    indent
    x.eachSlot |s| { doSpec(s) }
    metaInline(x)
    unindent
    tab.w("}").nl
    return this
  }

  ** Write spec meta data dict
  private Void metaHeader(XpSpec x)
  {
    if (!x.showMetaHeader) return
    sp.wc('<')
    spec := ns.sys.spec
    x.metaHeader.each |n, i|
    {
      v := x.metaGet(n)
      if (i > 0) wc(',').sp
      ofSig := n == "of" ? x.ofSignature(|Str q->Str| { typeName(q) }) : null
      if (ofSig != null) w(n).wc(':').w(ofSig)
      else dictPair(spec, n, v, true)
    }
    wc('>')
  }

  ** Encode inline meta as heredoc using current indentation
  private Void metaInline(XpSpec x)
  {
    x.metaInline.each |n|
    {
      v := x.metaGet(n)
      tab.wc('<').w(n).wc(':').sp
      if (v is Str) heredoc(v)
      else val(v, null)
      wc('>').nl
    }
  }

//////////////////////////////////////////////////////////////////////////
// Instance Data
//////////////////////////////////////////////////////////////////////////

  ** Top level for Namespace.writeData
  This data(Obj top)
  {
    if (top is Grid)
    {
      grid(top).nl
    }
    else if (XetoUtil.isDictList(top))
    {
      ((Dict[])top).each(dataIterator)
    }
    else if (top is Dict && ((Dict)top).has("id"))
    {
      instance(top)
    }
    else
    {
      val(top, null)
    }
    return this
  }

  private |Dict,Int| dataIterator()
  {
    |Dict x, Int i| { if (i > 0) nl; instance(x) }
  }

  ** Instance:
  **
  **     @id: Spec {
  **       n0: v0
  **       ...
  **     }
  This instance(Dict x)
  {
    // a "doc" tag is the source comment folded into the instance
    docStr := x["doc"] as Str
    doc(docStr)

    // leading id, qualified ids print as their simple name
    id := x["id"] as Ref
    if (id != null)
    {
      wc('@').w(XetoUtil.qnameToName(id) ?: id.id).wc(':').sp
    }

    forceType := id == null
    dict(x, forceType, docStr == null ? skipDict : skipDictDoc).nl
    return this
  }

//////////////////////////////////////////////////////////////////////////
// AST Dict
//////////////////////////////////////////////////////////////////////////

  ** Print dict AST representation of spec or instance
  This ast(Dict ast)
  {
    if (ast["spec"]?.toStr == "sys::Spec")
      return astSpec(ast)
    else
      return astInstance(ast)
  }

  ** Print list of AST dicts as lib source; specs and instances are printed
  ** in order followed by funcs grouped into one '+Funcs' mixin block
  This astList(Dict[] asts)
  {
    funcs := asts.findAll |x| { x["rt"] == "func" }
    others := asts.findAll |x| { x["rt"] != "func" }
    others.each |x, i|
    {
      if (i > 0) nl
      ast(x)
    }
    if (funcs.isEmpty) return this
    if (!others.isEmpty) nl
    return astFuncs(funcs)
  }

  ** Print list of AST func dicts wrapped in a '+Funcs' mixin block
  This astFuncs(Dict[] funcs)
  {
    w("+Funcs {").nl
    indent
    funcs.each |x, i|
    {
      if (i > 0) nl
      ast(x)
    }
    unindent
    return w("}").nl
  }

  ** Print AST spec representation
  This astSpec(Dict ast)
  {
    doSpec(XpAstSpec(ast, true))
  }

  ** Print AST instance representation
  This astInstance(Dict x)
  {
    name := x["name"] as Str ?: throw Err("AST instance missing name: $x")
    type := x["spec"]?.toStr
    w("@").w(name).w(": ")
    if (type != null) w(type).sp
    w("{").nl
    indent
    x.each |v, n|
    {
      if (skipInst.containsKey(n)) return
      tab.dictPair(null, n, v, false).nl
    }
    unindent
    return w("}").nl
  }

//////////////////////////////////////////////////////////////////////////
// AST Axon Func
//////////////////////////////////////////////////////////////////////////

  ** Print axon source code from AST representation
  Void axon(Dict ast)
  {
    doc   := ast["doc"] as Str
    slots := ast["slots"] as Grid ?: Etc.emptyGrid
    axon  := ast["axon"]?.toStr ?: "null"

    if (doc != null) w("/*").nl.w(doc).nl.w("*/").nl

    // first check if any param/returns has meta, in which
    // case we format parameters with newline
    hasMeta := slots.any |s| { axonParam(s->name, s, true) }

    wc('(')
    Dict? returns
    first := true
    slots.each |slot|
    {
      name := slot->name
      if (name == "returns")
      {
        returns = slot
      }
      else
      {
        if (first) first = false
        else wc(',').sp
        if (hasMeta) nl.w("  ")
        axonParam(name, slot)
      }
    }
    if (hasMeta) nl
    wc(')')
    if (returns != null) axonParam("returns", returns)
    w(" => ").nl
    w(axon)
  }

  private Bool axonParam(Str name, Dict meta, Bool checkHasMeta := false)
  {
    isReturn := name == "returns"
    type := "sys::Obj"
    maybe := false
    Str? def := null
    metaNames := Str[,]

    // walk meta and extra specials
    meta.each |v, n|
    {
      if (n == "name") return
      if (n == "type")  { type = v.toStr; return }
      if (n == "maybe") { maybe = true; return }
      if (n == "axon" && !isReturn) { def = v.toStr; return }
      metaNames.add(n)
    }

    // the checkHasMeta flag is used to just to reuse the
    // meta logic to see if we need a <> section
    hasMeta := !metaNames.isEmpty
    if (checkHasMeta) return hasMeta

    // name
    if (!isReturn) w(name)

    // if everything else is defaults, we are done
    needType := !metaNames.isEmpty || type != "sys::Obj" || !maybe
    if (!needType && def == null)
      return hasMeta

    // colon type <meta> def
    wc(':').sp
    if (needType)
    {
      w(typeName(type))
      if (maybe) wc('?')
    }

    // meta
    if (!metaNames.isEmpty)
    {
      sp.wc('<')
      first := true
      metaNames.each |n|
      {
        if (first) first = false; else wc(',').sp
        v := meta[n]
        w(n)
        if (v != Marker.val) wc(':').axonParamMetaVal(v)
      }
      wc('>')
    }

    // default
    if (def != null)
    {
      if (needType) sp
      w(def)
    }
    return hasMeta
  }

  private Void axonParamMetaVal(Obj v)
  {
    if (v is Ref && v.toStr.contains("::"))
      w(v.toStr)
    else
      w(v.toStr.toCode) // escape $ in axon source
  }

//////////////////////////////////////////////////////////////////////////
// Literals
//////////////////////////////////////////////////////////////////////////

  ** Literal value
  This val(Obj x, Spec? inferred)
  {
    if (x is Dict) return dict(x)
    if (x is List) return list(x, inferred)
    if (x is Grid) return grid(x)
    return scalar(x, inferred)
  }

  ** Scalar
  This scalar(Obj x, Spec? inferred)
  {
    if (x is Ref) return ref(x)

    spec := specOf(x)
    Str? str
    if (spec != null)
    {
      if (x isnot Str && spec != inferred) type(XpTypeRef(spec)).sp
      str = spec.binding.encodeScalar(x)
    }
    else
    {
      str = x.toStr
    }
    if (str.contains("\n")) indent.heredoc(str).unindent
    else quoted(str)
    return this
  }

  ** A spec's "val" default: a Ref uses "@id" syntax, everything else
  ** is encoded as a quoted scalar; an enum is its key
  This specVal(Obj v)
  {
    if (v is Ref) return ref(v)
    return quoted(v is Enum ? XetoUtil.enumKey(v) : v.toStr)
  }

  ** Ref scalar
  This ref(Ref x)
  {
    // we don't use @foo::Bar for types
    colons := x.id.index("::")
    isType := colons != null && x.id[colons+2].isUpper

    if (isType)
    {
      w(x.id)
    }
    else
    {
      wc('@')
      w(x.id)
      if (x.disVal != null) sp.quoted(x.disVal, true) // dis is always quoted, even number shaped
    }
    return this
  }

  ** Dict value
  This dict(Dict x, Bool forceType := false, Str:Str skip := skipDict)
  {
    spec := specOf(x)
    if (spec != null && (spec.qname != "sys::Dict" || forceType)) type(XpTypeRef(spec)).sp
    else if (spec == null && x["spec"] is Ref) type(XpTypeRef.makeId(x["spec"])).sp // unresolved

    // get names in nice order unless noSort
    names := Etc.dictNames(x, !noSort)

    wc('{')
    num := 0
    indent
    names.each |n|
    {
      if (skip.containsKey(n)) return
      v := x.get(n)
      num++
      nl.tab.dictPair(spec, n, v, false)
    }
    unindent
    if (num > 0) nl.tab
    return wc('}')
  }

  ** List value
  This list(List list, Spec? inferred)
  {
    // "val" meta is declared as sys::Obj, so an inferred type which is not
    // itself a list cannot name the container - fall back to the actual type
    spec := inferred
    if (spec == null || !spec.isList) spec = specOf(list)
    if (spec != null) type(XpTypeRef(spec)).sp
    wc('{')
    num := 0
    indent
    list.each |v|
    {
      num++
      nl.tab.dictPair(spec, "_0", v, false) // force use of fixed auto-name
    }
    unindent
    if (num > 0) nl.tab
    return wc('}')
  }

  ** Grid value using the formal shape - see doc.xeto::Grids
  This grid(Grid x)
  {
    // grid type
    type(XpTypeRef.makeId(XetoUtil.gridSpecRef(x))).sp
    wc('{').nl
    indent

    // 'of' is structural and sits beside the type, not inside meta
    of := XetoUtil.gridOfSpecRef(x)
    if (of != null) tab.w("of: ").type(XpTypeRef.makeId(of)).nl

    // meta minus the structural tags emitted above
    if (Etc.dictAny(x.meta) |v, n| { !gridMetaSkip.contains(n) })
      tab.w("meta: ").dictInline(x.meta, null, gridMetaSkip).nl

    // cols; 'of' is structural and sits beside 'name', not inside meta
    colOf := Str:Spec[:]
    tab.w("cols: {").nl
    indent
    x.cols.each |c|
    {
      cof := XetoUtil.gridColSpecRef(c)
      if (cof != null) { spec := ns.spec(cof.id, false); if (spec != null) colOf[c.name] = spec }
      tab.wc('{').w("name: ").quoted(c.name)
      if (cof != null) { w(", of: ").type(XpTypeRef.makeId(cof)) }
      if (Etc.dictAny(c.meta) |v, n| { !colMetaSkip.contains(n) })
        w(", meta: ").dictInline(c.meta, null, colMetaSkip)
      wc('}').nl
    }
    unindent
    tab.wc('}').nl

    // cell inference: the column 'of' outranks the default row spec
    // member, the same position resolution the jeto codec uses
    xutil := JetoUtil(ns)
    rowSpec := xutil.rowSpec(of, xutil.resolve(XetoUtil.gridSpecRef(x), false), false)
    if (rowSpec != null) x.cols.each |c|
    {
      if (colOf[c.name] == null)
      {
        m := xutil.member(rowSpec, c.name)?.type
        if (m != null) colOf[c.name] = m
      }
    }

    // rows
    tab.w("rows: {").nl
    indent
    x.each |r| { tab.dictInline(r, colOf).nl }
    unindent
    tab.wc('}').nl

    unindent
    tab.wc('}')
    return this
  }

  ** Dict on one line for grid positions: meta, col meta, and rows.  A
  ** row's cell types are inferred from the column 'of' map.
  private This dictInline(Dict x, [Str:Spec]? colOf := null, Str[] skip := rowSkip)
  {
    spec := specOf(x)
    if (spec != null && spec !== ns.sys.dict) type(XpTypeRef(spec)).sp
    wc('{')
    first := true
    x.each |v, n|
    {
      if (skip.contains(n)) return
      if (first) first = false
      else w(", ")
      if (isMarker(v)) { w(n); return }
      w(n).wc(':').sp
      val(v, colOf?.get(n))
    }
    return wc('}')
  }

  private static const Str[] rowSkip      := ["spec"]
  private static const Str[] gridMetaSkip := ["spec", "of"]
  private static const Str[] colMetaSkip  := ["of", "spec"]

  ** Dict pair, inferFrom is null if meta
  This dictPair(Spec? inferFrom, Str? n, Obj v, Bool inline)
  {
    // name only
    if (isMarker(v)) return w(n)

    // determine if we have an inferred type
    Spec? infer
    if (inferFrom != null)
    {
      infer = inferFrom.member(n, false)?.type
    }

    // name @id: value
    showName  := !XetoUtil.isAutoName(n)
    id        := (v as Dict)?.get("id") as Ref
    needColon := showName || id != null

    if (showName) w(n)
    if (id != null)
    {
      if (showName) sp
      // an instance id is declared unqualified, same as at the top level
      wc('@').w(XetoUtil.qnameToName(id) ?: id.id)
    }
    if (needColon) { wc(':'); if (!inline) sp }

    return val(v, infer)
  }

//////////////////////////////////////////////////////////////////////////
// Grammar Utils
//////////////////////////////////////////////////////////////////////////

  ** Write doc lines as // comments
  private This doc(Str? str)
  {
    str = str?.trimToNull
    if (str == null) return this
    if (noDocComment) return this
    str.eachLine |line|
    {
      tab.w("//")
      if (!line.trim.isEmpty) sp.w(line.trimEnd)
      nl
    }
    return this
  }

  ** Write type reference with maybe and compound type support
  private This type(XpTypeRef x)
  {
    // handle and/or compound type
    if (x.isCompound)
    {
      sep := x.isAnd ? '&' : '|'
      x.ofs.each |of, i|
      {
        if (i > 0) sp.wc(sep).sp
        this.type(of)
      }
      return this
    }

    // qname or simple name
    if (qnameForce || ns.unqualifiedTypes(x.name).size > 1)
      w(x.qname)
    else
      w(x.name)

    // maybe
    if (x.maybe) wc('?')
    return this
  }

  ** Relative qnames unless qnameForce is set
  Str typeName(Str n)
  {
    // if flag is set
    if (qnameForce) return n

    // if not a qname
    colons := n.index("::")
    if (colons == null) return n

    // split
    simple := n[colons+2..-1]

    // if multiple matches stick with qname
    if (ns.unqualifiedTypes(simple).size > 1) return n

    // use simple name
    return simple
  }

  ** Quoted string literal (we use our own since we don't escape $ like Fantom)
  This quoted(Str x, Bool force := false)
  {
    if (!force && XetoUtil.isUnquotedNum(x) && !quoteNums) return w(x)
    wc('"')
    x.each |c|
    {
      esc := c < 127 ? XetoUtil.strEscapes.get(c) : null
      if (esc == null) wc(c)
      else w(esc)
    }
    return wc('"')
  }

  ** Write heredoc string literal (uses current indentation level)
  This heredoc(Str x)
  {
    // heredoc cannot represent a string of only newlines/whitespace
    if (x.trim.isEmpty) return quoted(x)

    lines := x.splitLines
    while (lines.last.isEmpty) lines.removeAt(-1)

    sep := "---"
    lines.each |line| { while(line.contains(sep)) sep += "-" }

    w(sep).nl
    lines.each |line|
    {
      tab.w(line).nl
    }
    tab.w(sep)
    return this
  }

//////////////////////////////////////////////////////////////////////////
// Namespace Utils
//////////////////////////////////////////////////////////////////////////

  private once Spec strSpec() { ns.sysLib.spec("Str") }

  private Spec? specOf(Obj? val) { ns.specOf(val, false) }

  private Bool isMarker(Obj? val) { val === Marker.val }

  private Bool isScalar(Obj v) { v isnot Dict && v isnot List }

//////////////////////////////////////////////////////////////////////////
// OutStream Utils
//////////////////////////////////////////////////////////////////////////

  ** Write string
  This w(Obj obj) { out.print(obj); return this }

  ** Write one char
  This wc(Int char) { out.writeChar(char); return this }

  ** Write space
  This sp() { out.writeChar(' '); return this }

  ** Write newline
  This nl() { out.printLine; return this }

  ** Write start of line indentation spaces
  This tab() { w(Str.spaces(indentation*2)) }

  ** Increment indentation by one level
  This indent() { ++indentation; return this }

  ** Decrement indentation by one level
  This unindent() { --indentation; return this }

  ** Flush underlying output stream
  This flush() { out.flush; return this }

//////////////////////////////////////////////////////////////////////////
// Options
//////////////////////////////////////////////////////////////////////////

  ** Options passed
  const Dict opts

  ** Do not sort dict names in output
  Bool noSort

  ** Force qnames
  Bool qnameForce

  ** Don't output doc comment
  Bool noDocComment

  ** Force use of inferred covaraint override types
  Bool showInferredTypes

  ** Force quoting of all numbers
  Bool quoteNums

//////////////////////////////////////////////////////////////////////////
// Fields
//////////////////////////////////////////////////////////////////////////

  ** Standard dict skip tags
  static const Str:Str skipDict := Str:Str[:].setList(["id", "spec"])

  ** Dict skip tags for an instance with its doc printed as a comment
  static const Str:Str skipDictDoc := Str:Str[:].setList(["id", "spec", "doc"])

  ** Always skip these which should be encoded outside of meta
  static const Str:Str skipInst := Str:Str[:].setList(["id", "name", "spec", "rt", "mod", "doc"])

  ** Always skip these which should be encoded outside of meta
  static const Str:Str skipMeta := Str:Str[:].setList(["id", "name", "spec", "rt", "mod", "ofs", "base", "type", "slots", "maybe", "mixin", "global"])

  const MNamespace ns       // xeto namespace
  private OutStream out     // output stream
  private Int indentation   // indentation level
}

**************************************************************************
** XpSpec
**************************************************************************

**
** XetoPrinter spec representation - handles both reflect Spec and AST dict
**
@Js
internal abstract const class XpSpec
{
  ** Construct with basics.  If using reflection we pass the spec which
  ** is used to do some tricky checks that just cannot be done for AST dict
  new make(Str? name, Spec? reflect, XpTypeRef? type, Dict metaOwn, XpSpec? parent)
  {
    if (name != null && XetoUtil.isAutoName(name)) name = null

    this.name       = name
    this.type       = type
    this.metaOwn    = metaOwn
    this.isEnum     = reflect != null && !reflect.flavor.isMember && reflect.type.isEnum
    this.isSlot     = parent != null
    this.isEnumItem = parent != null && parent.isEnum
    this.metaHeader = emptyMeta
    this.metaInline = emptyMeta

    // check for scalar value
    valObj := metaOwn["val"]
    if (valObj != null && isScalar(valObj)) this.val = valObj

    // we can never use inline meta for scalar types
    noInlineMeta := this.val != null || (reflect != null && reflect.type.isScalar)

    if (metaOwn.isEmpty) return

    header := Str[,]
    inline := Str[,]

    metaOwn.each |v, n|
    {
      // skip meta we handle specially; "sealed" is implied on an enum
      if (XetoPrinter.skipMeta.containsKey(n)) return
      if (n == "val" && val != null) return
      if (isEnum && n == "sealed") return
      if (n == "doc") { this.doc = v.toStr; return }

      // check if we should inline it
      if (!noInlineMeta && isMetaInline(v))
        inline.add(n)
      else
        header.add(n)
    }

    // put header keys in nice order
    if (!header.isEmpty)
    {
      header.sort
      header.moveTo("su", 0)
      header.moveTo("admin", 0)
      header.moveTo("nodoc", 0)
      header.moveTo("of", 0)
      this.metaHeader = header
    }

    // put inline keys in nice order
    if (!inline.isEmpty)
    {
      inline.sort
      this.metaInline = inline
    }
  }

  abstract Bool hasSlots()

  abstract Void eachSlot(|XpSpec| f)

  abstract Bool isNonCovariantOverride()

  ** Is a mixin, declared by its "+" prefix rather than by "mixin" meta
  abstract Bool isMixin()

  ** Is a global member, declared by its "*" prefix
  abstract Bool isGlobal()

  ** Is this a mixin slot which overrides an inherited slot, in which case
  ** its type is taken from the base and cannot be restated
  abstract Bool isMixinOverride()

  ** Meta tags are always declared, so source strings print as plain
  ** strings typed by their declaration
  Obj metaGet(Str n)
  {
    v := metaOwn.get(n) ?: throw Err("Missing meta: $n")
    return v is SrcStr ? v.toStr : v
  }

  ** An "of" pointing at a compiler hoisted synthetic spec has no source
  ** name to reference, so it must be printed inline as its signature.
  ** Returns null when "of" is a normal named type ref.
  virtual Str? ofSignature(|Str->Str| nameFn) { null }

  Bool noMeta() { metaHeader.isEmpty && metaInline.isEmpty }

  ** Is marker with no meta
  Bool isBareMarker() { isSlot && name != null && type != null && type.isMarker && !type.maybe && noMeta }

  ** Show name
  Bool showName() { name != null }

  ** Show type
  Bool showType(Bool force) { type != null && (force || !isNonCovariantOverride || !hasPostType) }

  ** Show meta
  Bool showMetaHeader() { !metaHeader.isEmpty }

  ** Does anything follow the type in "name: Type <meta> val {...}"
  Bool hasPostType() { showMetaHeader || showVal || hasBody }

  ** An enum type's "val" is the compiler derived default item
  Bool showVal() { val != null && !isEnum }

  ** Is a "{...}" body required for slots or inline meta
  Bool hasBody() { hasSlots || !metaInline.isEmpty }

  private static Bool isMetaInline(Obj v)
  {
    if (isScalar(v)) return v.toStr.contains("\n")
    return false
  }

  private static Bool isScalar(Obj v) { v isnot Dict && v isnot List }

  private static const Str[] emptyMeta := Str[,]

  const Bool isEnum          // enum decl: sealed/val/item types are all derived
  const Bool isSlot          // is this a slot of another spec
  const Bool isEnumItem      // slot of an enum: type is implied by parent
  const Str? name            // type name / slot name (null for autoName)
  const XpTypeRef? type      // type base / slot type (null for sys::Obj or inferred)
  const Dict metaOwn         // metaOwn
  const Str[] metaHeader     // metaOwn to encode in header (excludes maybe, ofs, doc, val)
  const Str[] metaInline     // metaOwn to encode in body inline
  const Str? doc             // metaOwn doc tag (not inherited)
  const Obj? val             // metaOwn scalar value (not inherited)
}

**************************************************************************
** XpReflectSpec
**************************************************************************

@Js
internal const class XpReflectSpec : XpSpec
{
  new make(Spec spec, XpSpec? parent := null)
    : super(spec.name, spec, toType(spec), spec.metaOwn, parent)
  {
    this.spec = spec
    this.membersOwn = spec.membersOwn
  }

  private static XpTypeRef? toType(Spec spec)
  {
    if (spec.flavor.isMember) return XpTypeRef(spec)
    if (spec.base != null) return XpTypeRef.makeSpec(spec.base, spec)
    return null // sys::Obj
  }

  const Spec spec

  private const SpecMap membersOwn

  override Bool hasSlots() { !membersOwn.isEmpty }

  override Void eachSlot(|XpSpec| f) { membersOwn.each |s| { f(XpReflectSpec(s, this)) } }

  override Bool isMixin() { spec.isMixin }

  override Bool isGlobal() { spec.isGlobal }

  override Str? ofSignature(|Str->Str| nameFn)
  {
    of := spec.of(false)
    if (of == null || !XetoUtil.isAutoName(of.name)) return null
    return XpTypeRef.synSignature(of, nameFn)
  }

  override Bool isMixinOverride()
  {
    spec.parent != null && spec.parent.isMixin && spec.base.parent != null
  }

  override Bool isNonCovariantOverride()
  {
    if (spec.flavor.isTop) return false
    if (spec.base.isType) return false
    return spec.base.type == spec.type && spec.meta["maybe"] == spec.base["maybe"]
  }
}

**************************************************************************
** XpAstSpec
**************************************************************************

@Js
internal const class XpAstSpec : XpSpec
{
  new make(Dict ast, Bool top, XpSpec? parent := null)
    : super(ast["name"], null, toType(ast, top), ast, parent)
  {
    this.slots = ast["slots"] as Grid
  }

  private static XpTypeRef? toType(Dict ast, Bool top)
  {
    id := ast[top ? "base" : "type"]
    if (id == null) return null
    return XpTypeRef.makeId(id, ast)
  }

  override Bool hasSlots() { slots != null && !slots.isEmpty }

  override Void eachSlot(|XpSpec| f) { slots?.each |s| { f(XpAstSpec(s, false, this)) } }

  ** "mixin" is declared in the AST source, unlike the compiler derived facts
  override Bool isMixin() { metaOwn.has("mixin") }

  override Bool isGlobal() { metaOwn.has("global") }

  override Bool isMixinOverride() { false }

  override Bool isNonCovariantOverride() { false }

  const Grid? slots
}

**************************************************************************
** XpTypeRef
**************************************************************************

**
** XetoPrinter type ref representation
**
@Js
internal const class XpTypeRef
{
  ** The ofs of a compound base are declared by the derived spec, not by
  ** sys::And/sys::Or itself, so they come from ofsOn when it is passed
  new makeSpec(Spec spec, Spec ofsOn := spec)
  {
    type := spec.type
    this.id    = type.id
    this.lib   = type.lib.name
    this.name  = type.name
    this.maybe = spec.flavor.isMember && spec.meta["maybe"] == Marker.val
    this.ofs   = ofsOn.ofs(false)?.map |x->XpTypeRef| { makeSpec(x) }
  }

  new makeId(Ref id, Dict meta := Etc.dict0)
  {
    s := id.id
    colons := s.index("::") ?: throw Err("Not type qname: $id")
    this.id    = id
    this.lib   = s[0..<colons]
    this.name  = s[colons+2..-1]
    this.maybe = meta["maybe"] == Marker.val
    this.ofs   = (meta["ofs"] as List)?.map |x->XpTypeRef| { makeId(x) }
  }

  const Ref id               // qualified name as id
  Str qname() { id.id }      // qualified name
  const Str lib              // library name
  const Str name             // simple name
  const Bool maybe           // maybe type
  const XpTypeRef[]? ofs     // meta ofs for And/Or type
  const Spec? of             // nested "of" meta on a synthetic, ie Ref<of:A>

  Bool isCompound() { (isAnd || isOr) && ofs != null}
  Bool isAnd()    { qname == "sys::And" }
  Bool isOr()     { qname == "sys::Or" }
  Bool isMarker() { qname == "sys::Marker" }

  ** Signature of a compiler hoisted synthetic spec, which has no source
  ** name of its own: the base type plus the meta the source declared,
  ** ie "Ref?" or "Ref<of:A>".  Type names are formatted by nameFn.
  static Str synSignature(Spec syn, |Str->Str| nameFn)
  {
    s := StrBuf().add(nameFn(syn.base.qname))
    of := syn.of(false)
    if (of != null) s.add("<of:").add(nameFn(of.qname)).add(">")
    if (syn.isMaybe) s.addChar('?')
    return s.toStr
  }
}

