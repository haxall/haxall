//
// Copyright (c) 2026, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   22 Jul 2026  Brian Frank  Creation
//

using xeto
using xetom
using haystack

**
** Generate Fantom source for each @Gen type as file line edits
**
internal class GenEdits : Step
{
  override Void run()
  {
    info("GenEdits")
    pods.each |pod| { pod.eachType |t| { genType(t) } }
    bombIfErr
  }

  private Void genType(AType t)
  {
    if (t.kind.isFuncs) return genFuncs(t)
    if (!t.kind.isSettings) genTypeDoc(t)  // ext spec doc is the ext's
    if (t.kind.isScalar) return  // scalars have no slots to mirror
    if (t.kind.isEnum) return genEnumItems(t)
    genSlots(t)
    genDeletes(t)
  }

//////////////////////////////////////////////////////////////////////////
// Funcs
//////////////////////////////////////////////////////////////////////////

  ** Funcs mode aligns the @Api static methods with the lib's Funcs
  ** specs: sync each method's doc from its spec, verify parameter
  ** counts match, and stub out new spec funcs.  Types of existing
  ** methods are hand-maintained and never rewritten.
  private Void genFuncs(AType t)
  {
    inserts := Str[][,]
    t.spec.slotsOwn.each |x|
    {
      if (isSkipped(t, x)) return
      if (x.meta.has("axon")) return  // implemented in axon source
      existing := findFunc(t, x.name)
      if (existing == null) { inserts.add(funcStub(t, x)); return }
      genFuncDoc(t, x, existing)
      checkFuncParams(t, x, existing)
    }
    genInserts(t, inserts)

    // extra @Api methods with no spec
    t.slots.each |s|
    {
      if (specSlot(t, s.name) == null)
        err("No spec func for @Api method: $s.name", t.loc)
    }
  }

  ** Generate stub for a new spec func with no Fantom method yet
  private Str[] funcStub(AType t, Spec x)
  {
    acc := t.gen.meta.has("omitDocs") ? Str[,] : specDoc(x, 2)
    acc.add("  " + funcFacets(x))
    acc.add("  " + funcSig(x))
    acc.add("  {")
    acc.add("    throw Err(\"TODO\")")
    acc.add("  }")
    return acc
  }

  ** Facets line for func stub with flags from spec meta
  private Str funcFacets(Spec x)
  {
    s := StrBuf()
    if (x.has("nodoc")) s.add("@NoDoc ")
    s.add("@Api @Axon")
    flags := Str[,]
    if (x.meta.has("admin")) flags.add("admin = true")
    if (x.meta.has("su"))    flags.add("su = true")
    if (!flags.isEmpty) s.add(" { ").add(flags.join("; ")).add(" }")
    return s.toStr
  }

  ** Signature line for func stub; trailing maybe params default
  ** to null and checked defaults to true
  private Str funcSig(Spec x)
  {
    f := x.func
    s := StrBuf()
    s.add("static ").add(typeSig(f.returns)).add(" ").add(x.name).add("(")
    params := f.params
    defStart := params.size
    while (defStart > 0 && (params[defStart-1].isMaybe || params[defStart-1].name == "checked")) defStart--
    params.each |p, i|
    {
      if (i > 0) s.add(", ")
      s.add(typeSig(p)).add(" ").add(p.name)
      if (p.name == "checked") s.add(" := true")
      else if (i >= defStart) s.add(" := null")
    }
    s.add(")")
    return s.toStr
  }

  ** Fantom method of a func, such as _equals for a reserved name
  private ASlot? findFunc(AType t, Str name)
  {
    fanName := toFanBaseName(name)
    return t.slots.find |s| { s.name == fanName }
  }

  ** Sync func doc from spec doc; the omitDocs meta tag strips
  ** Fantom docs so they are mastered in the xeto only
  private Void genFuncDoc(AType t, Spec x, ASlot existing)
  {
    acc := t.gen.meta.has("omitDocs") ? Str[,] : specDoc(x, 2)
    if (existing.docLines != null)
      edit(t, existing.docLines.start, existing.docLines.end+1, acc)
    else if (!acc.isEmpty)
      edit(t, existing.lines.start, existing.lines.start, acc)
  }

  ** Verify Fantom parameter count matches the spec func arity
  private Void checkFuncParams(AType t, Spec x, ASlot existing)
  {
    arity := x.func.arity
    if (existing.paramCount != arity)
      err("Param count mismatch for func '$x.name': fantom has ${existing.paramCount}, spec has $arity", t.loc)
  }

//////////////////////////////////////////////////////////////////////////
// Enum Items
//////////////////////////////////////////////////////////////////////////

  ** Regenerate the enum item list preserving hand-written ctor
  ** args by item name.  An item whose key differs from its name is
  ** passed its key, which requires the type to be a KeyedEnum
  private Void genEnumItems(AType t)
  {
    args := enumItemArgs(t)
    acc := Str[,]
    last := t.spec.enum.keys.last
    isKeyed := false
    t.spec.enum.each |item, key|
    {
      if (!acc.isEmpty) acc.add("")
      acc.addAll(specDoc(item, 2))
      arg := args[item.name] ?: ""
      if (key != item.name) { isKeyed = true; arg = "(" + key.toCode + ")" }
      acc.add("  " + item.name + arg + (key == last ? "" : ","))
    }
    if (isKeyed && !isKeyedEnum(t))
      err("Enum with keys must implement KeyedEnum: $t.spec", t.loc)
    if (t.items != null)
      edit(t, t.items.start, t.items.end+1, acc)
    else
      edit(t, t.bodyOpen+1, t.bodyOpen+1, padInsert(t, t.bodyOpen+1, acc))
  }

  ** Follow inserted lines with a blank one when a member comes next
  private Str[] padInsert(AType t, Int at, Str[] acc)
  {
    next := t.file.lines.getSafe(at)?.trim
    if (next != null && !next.isEmpty && next != "}") acc.add("")
    return acc
  }

  ** Does the type header declare the KeyedEnum mixin
  private Bool isKeyedEnum(AType t)
  {
    t.file.lines[t.lines.start..t.bodyOpen].any |line| { line.contains("KeyedEnum") }
  }

  ** Map existing enum item names to their "(args)" text
  private Str:Str enumItemArgs(AType t)
  {
    acc := Str:Str[:]
    if (t.items == null) return acc
    for (i := t.items.start; i <= t.items.end; ++i)
    {
      line := t.file.lines[i].trim
      if (line.startsWith("**")) continue
      if (line.endsWith(",")) line = line[0..-2]
      paren := line.index("(")
      if (paren == null || paren == 0) continue
      name := line[0..<paren]
      if (!line.endsWith(")")) continue
      acc[name] = line[paren..-1]
    }
    return acc
  }

//////////////////////////////////////////////////////////////////////////
// Type Doc
//////////////////////////////////////////////////////////////////////////

  ** Sync the type fandoc from the spec doc
  private Void genTypeDoc(AType t)
  {
    acc := specDoc(t.spec, 0)
    if (acc.isEmpty) return
    if (t.docLines != null)
      edit(t, t.docLines.start, t.docLines.end+1, acc)
    else
      edit(t, t.lines.start, t.lines.start, acc)
  }

//////////////////////////////////////////////////////////////////////////
// Slots
//////////////////////////////////////////////////////////////////////////

  ** Update existing slots in place and insert missing slots
  private Void genSlots(AType t)
  {
    inserts := Str[][,]
    t.spec.slotsOwn.each |x|
    {
      if (isSkipped(t, x)) return
      existing := t.slots.find |s| { s.name == toFanName(x) }
      lines := genUnit(t, x, existing)
      if (existing != null)
        edit(t, existing.lines.start, existing.lines.end+1, lines)
      else if (!t.handSlots.contains(toFanName(x)))
        inserts.add(lines)  // never insert over a hand-written slot
    }
    genInserts(t, inserts)
  }

  ** Skip slots in the @Gen meta skip list.  Also auto-skip comp
  ** get/set field slots which covariantly narrow their base:
  ** Fantom cannot covariantly override a field, so refinements
  ** like Button's 'style: StyleButton?' are spec-side only.
  ** Getter shapes emit legal covariant method overrides.
  private Bool isSkipped(AType t, Spec x)
  {
    // a required marker is always present so it carries no
    // information; an optional marker generates a has check
    if (x.type.isMarker && !x.isMaybe) return true

    // func slots are behavior implemented by hand-written methods,
    // but the method of an interface is called thru a stub
    if ((t.kind.isComp || t.kind.isSettings) && x.isFunc) return !isMethodStub(t, x)
    if (t.kind.isComp && !isGetterOnly(x) && XetoUtil.isCovariantOverride(x)) return true
    skip := t.gen.meta["skip"] as Str
    if (skip == null) return false
    return skip.split(',').contains(x.name)
  }

  ** Is a func slot a method of an interface to stub out with a call:
  ** the func `foo` is the stub `foo`, and its body is `onFoo` or the
  ** axon of the slot.  The spec that declares the func has the stub.
  ** No stub for a callback named `onFoo`, an action, nor a func that
  ** takes an event: those are not called by name.
  private Bool isMethodStub(AType t, Spec x)
  {
    if (!t.kind.isComp || !t.spec.isInterface || isBaseSlot(x)) return false
    n := x.name
    if (n.size > 2 && n.startsWith("on") && n[2].isUpper) return false
    return x.meta.missing("action") && x.func.params.first?.name != "event"
  }

  ** Does this slot override a slot inherited from the base.
  ** An overriding slot's base is the inherited slot; a newly
  ** declared slot's base is its type.
  private Bool isBaseSlot(Spec x)
  {
    x.base != null && x.base.isSlot
  }

  ** Insert missing slots after the last slot, else after the
  ** constructors which lead the body, else at the body open brace
  private Void genInserts(AType t, Str[][] inserts)
  {
    if (inserts.isEmpty) return
    acc := Str[,]
    at := t.bodyOpen + 1
    if (!t.slots.isEmpty) at = t.slots.last.lines.end + 1
    else if (t.ctorEnd != null) at = t.ctorEnd + 1
    inserts.each |unit, i|
    {
      if (i > 0 || at != t.bodyOpen + 1) acc.add("")
      acc.addAll(unit)
    }
    edit(t, at, at, padInsert(t, at, acc))
  }

  ** Remove slots which are no longer declared by the spec or
  ** which are now skipped.  Swallow one adjacent blank line so
  ** surrounding slots are left separated by a single blank line.
  private Void genDeletes(AType t)
  {
    lines := t.file.lines
    t.slots.each |s|
    {
      x := specSlot(t, s.name)
      if (x != null && !isSkipped(t, x)) return
      start := s.lines.start
      endEx := s.lines.end + 1
      if (start-1 > t.bodyOpen && lines[start-1].trim.isEmpty) start--
      else if (endEx < t.lines.end && lines[endEx].trim.isEmpty) endEx++
      edit(t, start, endEx, Str[,])
    }
  }

//////////////////////////////////////////////////////////////////////////
// Slot Unit
//////////////////////////////////////////////////////////////////////////

  ** Generate machine owned unit for slot: doc lines and signature
  private Str[] genUnit(AType t, Spec x, ASlot? existing)
  {
    acc := specDoc(x, 2)
    if (t.kind.isSettings)
      acc.addAll(settingLines(t, x))
    else if (x.isFunc)
      acc.add("  " + methodStubSig(x))
    else if (!x.type.isMarker && existing != null && existing.isField)
      acc.addAll(fieldLines(t, x, existing))
    else
      acc.add("  " + sig(t, x, existing))
    return acc
  }

  ** Generate the slot signature line
  private Str sig(AType t, Spec x, ASlot? existing)
  {
    if (x.type.isMarker) return markerSig(t, x, existing)
    return t.kind.isComp ? compSig(t, x, existing) : dictSig(t, x, existing)
  }

  ** Optional markers generate a Bool has check under the marker's
  ** own name since presence is the only information they carry
  private Str markerSig(AType t, Spec x, ASlot? existing)
  {
    s := StrBuf()
    if (x.has("nodoc")) s.add("@NoDoc ")
    s.add("@Gen ")
    if (t.flags.isMixin && existing?.hasBody != true)
    {
      s.add("abstract ")
      if (isOverride(t, x, existing)) s.add("override ")
      s.add("Bool ").add(toFanName(x)).add("()")
    }
    else
    {
      s.add(isOverride(t, x, existing) ? "override " : "virtual ")
      s.add("Bool ").add(toFanName(x))
      s.add("() { has(").add(x.name.toCode).add(") }")
    }
    return s.toStr
  }

  ** The author owns a field's implementation, so only retype it
  ** in place leaving facets, modifiers, name, and initializer alone
  private Str[] fieldLines(AType t, Spec x, ASlot existing)
  {
    start := existing.docLines == null ? existing.lines.start : existing.docLines.end + 1
    lines := t.file.lines[start..existing.lines.end]
    k := existing.nameLine - start
    line := lines[k]
    i := existing.nameCol
    j := line[0..<i].trimEnd.indexr(" ")
    if (j != null) lines[k] = line[0..j] + typeSig(x) + line[i-1..-1]
    return lines
  }

  ** Method stub of an interface func calls the func by name with
  ** its params by name
  private Str methodStubSig(Spec x)
  {
    params := x.func.params
    s := StrBuf()
    if (x.has("nodoc")) s.add("@NoDoc ")
    s.add("@Gen ").add(typeSig(x.func.returns)).add(" ").add(toFanName(x)).add("(")
    s.add(params.join(", ") |p| { typeSig(p) + " " + p.name })
    s.add(") { call(").add(x.name.toCode)
    if (!params.isEmpty) s.add(", [").add(params.join(", ") |p| { p.name.toCode + ":" + p.name }).add("]")
    return s.add(") }").toStr
  }

  ** Comp slots are fields backed by the comp get/set methods
  private Str compSig(AType t, Spec x, ASlot? existing)
  {
    n := toFanName(x)
    s := StrBuf()
    if (x.has("nodoc")) s.add("@NoDoc ")
    s.add("@Gen ").add(isOverride(t, x, existing) ? "override" : "virtual")
    s.add(" ").add(typeSig(x)).add(" ").add(n)
    if (isGetterOnly(x))
      s.add("() { get(").add(x.name.toCode).add(") }")
    else
      s.add(" { get {get(").add(x.name.toCode).add(")} set {setUnchecked(").add(x.name.toCode).add(", it)} }")
    return s.toStr
  }

  ** Dict slots are getters.  On a mixin the author picks the style
  ** which we preserve: abstract implemented by the wrapper class, or
  ** concrete backed by get.  A concrete class which is its own
  ** wrapper always uses concrete getters.  New mixin slots default
  ** to abstract.
  private Str dictSig(AType t, Spec x, ASlot? existing)
  {
    s := StrBuf()
    if (x.has("nodoc")) s.add("@NoDoc ")
    s.add("@Gen ")
    concrete := !t.flags.isMixin || existing?.hasBody == true
    if (!concrete)
    {
      s.add("abstract ")
      if (isOverride(t, x, existing)) s.add("override ")
      s.add(typeSig(x)).add(" ").add(toFanName(x)).add("()")
    }
    else
    {
      s.add(isOverride(t, x, existing) ? "override " : "virtual ")
      s.add(typeSig(x)).add(" ").add(toFanName(x))
      s.add("() { get(").add(x.name.toCode).add(") }")
    }
    return s.toStr
  }

  ** Settings slots are const fields that Settings.create sets from
  ** the ext rec.  The spec owns the whole field: an optional marker
  ** is a Bool, the facet is from the spec meta, and the default is
  ** the spec's.  The facets are one line and the field the next.
  private Str[] settingLines(AType t, Spec x)
  {
    facets := (x.has("nodoc") ? "  @NoDoc " : "  ") + "@Gen @Setting" + settingFacet(x)
    if (x.type.isMarker) return [facets, "  const Bool " + toFanName(x) + " := false"]
    type := x.type.isEnum ? (x.isMaybe ? "Str?" : "Str") : typeSig(x)  // enums are stored as Str tags
    s := StrBuf().add("  const ").add(type).add(" ").add(toFanName(x))
    def := settingDef(t, x)
    if (def != null) s.add(" := ").add(def)
    return [facets, s.toStr]
  }

  ** Setting facet from the spec meta.  The facet meta is a trio
  ** string of the tags the SkySpark settings form uses.
  private Str settingFacet(Spec x)
  {
    meta := Str[,]
    if (x.has("restart")) meta.add("restart")
    placeholder := x.meta["placeholder"]?.toStr
    if (placeholder != null) meta.add("placeholder: " + placeholder.toCode)
    ["minVal", "maxVal", "unit"].each |n| { if (x.meta.has(n)) meta.add("$n: " + x.meta[n]) }
    if (x.has("multiLine")) meta.add("multiLine")
    if (x.has("readonly")) meta.add("ro")
    if (x.type.isEnum) meta.add("enum: " + x.type.enum.keys.join(", ").toCode)
    of := x.type.isRef ? XetoUtil.ofType(x, false) : null
    if (of != null) meta.add("of: @$of.qname")
    return meta.isEmpty ? "" : " { meta = " + meta.join("\n").toCode + " }"
  }

  ** Fantom literal of a setting's default or null if it has none.
  ** A maybe slot has a default only if it declares one.
  private Str? settingDef(AType t, Spec x)
  {
    if (x.isMaybe && x.metaOwn["val"] == null) return null
    if (x.type.isEnum) return x.meta["val"]?.toStr?.toCode
    val := XetoUtil.fromHaystack(x, x.meta["val"])
    if (val == null && x.type.isList) val = Obj[,]
    if (val == null) return null
    if (val is Str) return ((Str)val).toCode
    if (val is Uri) return ((Uri)val).toCode
    if (val is Int || val is Float || val is Duration || val is Bool) return val.toStr
    if (val is Number) return numberDef(val)
    if (val is List) return listDef(t, x, val)
    err("Unsupported default for setting '$x.name': $val.typeof", t.loc)
    return null
  }

  ** Fantom expr for a Number default such as Number(10, Unit("min"))
  private Str numberDef(Number n)
  {
    s := StrBuf().add("Number(").add(n.isInt ? n.toInt.toStr : n.toFloat.toCode)
    if (n.unit != null) s.add(", Unit(").add(n.unit.symbol.toCode).add(")")
    return s.add(")").toStr
  }

  ** Fantom expr for a list default of Str, Int, or Uri items
  private Str? listDef(AType t, Spec x, List list)
  {
    if (list.isEmpty) return typeSig(x)[0..<-2] + "[,]"
    if (!list.all |v| { v is Str || v is Int || v is Uri })
    {
      err("Unsupported list default for setting '$x.name'", t.loc)
      return null
    }
    return "[" + list.join(", ") |v| { v is Str ? ((Str)v).toCode : (v is Uri ? ((Uri)v).toCode : v.toStr) } + "]"
  }

  ** Slots with readonly meta or in prefixed names are getter only
  private Bool isGetterOnly(Spec x)
  {
    x.meta.has("readonly") || isInSlot(x.name)
  }

  ** Match "in", "inFoo" but not names like "input" or "inversion"
  private Bool isInSlot(Str n)
  {
    n.startsWith("in") && (n.size == 2 || !n[2].isLower)
  }

  ** Override if existing code has override keyword or base declares slot
  private Bool isOverride(AType t, Spec x, ASlot? existing)
  {
    if (existing != null && existing.flags.isOverride) return true
    return isBaseSlot(x)
  }

  ** Fantom type signature via fantomName.  Or types and specs
  ** without a dedicated Fantom class map to Obj.
  private Str typeSig(Spec x)
  {
    Str? sig
    if (x.isOr) sig = "Obj"
    else if (x.type.isList)
    {
      of := XetoUtil.ofType(x, false)
      sig = (of == null ? "Obj?" : fantomName(of)) + "[]"
    }
    else sig = fantomName(x.type)
    if (sig == "Scalar") sig = "Obj"
    if (sig == "None") return "Void"
    if (x.isMaybe) sig += "?"
    return sig
  }

  ** Fantom type name of a spec: a scanned @Gen type wins since its
  ** pod may not be built yet, else the class from the spec binding
  private Str fantomName(Spec type)
  {
    ast.typeForSpec(type.qname)?.name ?: type.fantomType.name
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Map xeto slot name to Fantom slot name
  private Str toFanName(Spec x) { toFanBaseName(x.name) }

  ** Map xeto slot name to Fantom slot name
  private Str toFanBaseName(Str n) { XetoUtil.toFantomSlotName(n) }

  ** Spec slot of a Fantom slot name.  Two names may map to one
  ** Fantom name (`def` and `default`), so try the name itself first
  private Spec? specSlot(AType t, Str n)
  {
    t.spec.slotOwn(n, false) ?: t.spec.slotOwn(XetoUtil.fromFantomSlotName(n), false)
  }

  ** Spec doc formatted as fandoc comment lines with given indent.
  ** Type level indent zero wraps with leading/trailing bare ** lines.
  private Str[] specDoc(Spec spec, Int indent)
  {
    doc := spec.metaOwn["doc"] as Str
    if (doc == null) return Str[,]
    lines := doc.splitLines
    while (lines.size > 0 && lines.first.trim.isEmpty) lines.removeAt(0)
    while (lines.size > 0 && lines.last.trim.isEmpty) lines.removeAt(-1)
    if (lines.isEmpty) return Str[,]
    if (indent == 0) { lines.insert(0, ""); lines.add("") }
    return lines.map |s->Str| { (Str.spaces(indent) + "** $s").trimEnd }
  }

  ** Add edit to replace type's file lines [start, endEx) with new lines
  private Void edit(AType t, Int start, Int endEx, Str[] lines)
  {
    t.file.edits.add(AEdit(start, endEx, lines))
  }
}

