//
// Copyright (c) 2024, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   6 Dec 2024  Brian Frank  Refactor from factory design
//

using concurrent
using util
using xeto
using pi
using haystack

**
** Registry of mapping between Xeto specs and Fantom types for the VM
**
@Js
const class SpecBindings
{
  ** Current bindings for the VM
  static SpecBindings cur()
  {
    cur := curRef.val as SpecBindings
    if (cur != null) return cur
    curRef.compareAndSet(null, make)
    return curRef.val
  }
  private static const AtomicRef curRef := AtomicRef()

  ** Constructor
  new make()
  {
    this.podToLibs = initLoaders
    initBindings
  }

  ** Build registry of lib name to loader type:
  **
  **     // use pod loader
  **     index = ["xeto.bindings": "libName"]
  **
  **     // use specific SpecBindingLoader class
  **     index = ["xeto.bindings": "libName ion::XetoBindingLoader"]
  **
  ** The loaderType is qname of SpecBindingLoader Fantom class
  ** or if is a pod name we load via PodBindingLoader
  private Str:Str initLoaders()
  {
    podToLibs := Str:Str[:]
    Env.cur.indexByPodName("xeto.bindings").each |list, podName|
    {
      list.each |str|
      {
        try
        {
          toks := str.split
          libName := toks[0]
          podToLibs[podName] = libName
          if (toks.size == 1)
          {
            // lib -> podName
            loaders.set(libName, podName)
          }
          else
          {
            // lib -> fantom type
            loaders.set(libName, toks[1])
          }
        }
        catch (Err e) echo("ERR: Cannot init BindingLoader: $podName: $str\n  $e")
      }
    }
    return podToLibs
  }

  ** Setup the builtin bindings for sys, sys.comp, and ph
  private Void initBindings()
  {
    sys  := Pod.find("sys")
    xeto := Pod.find("xeto")
    pi   := Pod.find("pi")
    hay  := Pod.find("haystack")

    // sys pod
    add(ObjBinding       ("sys::Obj", sys.type("Obj")))
    add(BoolBinding      (sys.type("Bool")))
    add(BufBinding       (sys.type("Buf")))
    add(FloatBinding     (sys.type("Float")))
    add(DateBinding      (sys.type("Date")))
    add(DateTimeBinding  (sys.type("DateTime")))
    add(DurationBinding  (sys.type("Duration")))
    add(IntBinding       (sys.type("Int")))
    add(StrBinding       (sys.type("Str")))
    add(TimeBinding      (sys.type("Time")))
    add(TimeZoneBinding  (sys.type("TimeZone")))
    add(UnitBinding      (sys.type("Unit")))
    add(UriBinding       (sys.type("Uri")))
    add(VersionBinding   (sys.type("Version")))

    // xeto pod
    add(CompLayoutBinding         (xeto.type("CompLayout")))
    add(LibDependBinding          (xeto.type("LibDepend")))
    add(LibDependVersionsBinding  (xeto.type("LibDependVersions")))
    add(LibFilePatternBinding     (xeto.type("LibFilePattern")))
    add(LibMaturityBinding        (xeto.type("LibMaturity")))
    add(LinkBinding               (xeto.type("Link")))
    add(LinksBinding              (xeto.type("Links")))
    add(MarkerBinding             (xeto.type("Marker")))
    add(NoneBinding               (xeto.type("None")))
    add(RefBinding                (xeto.type("Ref")))
    add(RepoLibAvailabilityBinding(xeto.type("RepoLibAvailability")))
    add(SpecDictBinding           (xeto.type("Spec")))
    add(UnitQuantityBinding       (xeto.type("UnitQuantity")))

    // pi pod
    add(FormatBinding     (pi.type("Format")))
    add(IconBinding       (pi.type("Icon")))
    add(SelectModeBinding (pi.type("SelectMode")))
    add(SniBinding        (pi.type("Sni")))
    add(TextBinding       (pi.type("Text")))

    // haystack pod
    add(CoordBinding     (hay.type("Coord")))
    add(FilterBinding    (hay.type("Filter")))
    add(NABinding        (hay.type("NA")))
    add(NumberBinding    (hay.type("Number")))
    add(SpanBinding      (hay.type("Span")))
    add(SpanModeBinding  (hay.type("SpanMode")))
    add(SymbolBinding    (hay.type("Symbol")))

    // fallbacks
    add(CompBinding("sys.comp::Comp", xeto.type("Comp")))
    add(ListBinding("sys::List"))
    add(dict)
  }

  ** Dict fallback
  const DictBinding dict := DictBinding("sys::Dict")

  ** Map pod name to lib name (we do not handle multiple lib bindings)
  Str? podToLib(Str podName)  { podToLibs.get(podName) }

  ** Map lib  name to pod name
  Str? libToPod(Str libName)
  {
    x := loaders[libName] as Str
    if (x == null) return x
    if (x.contains("::")) return XetoUtil.qnameToLib(x)
    return x
  }

  ** List all bindings installed
  SpecBinding[] list()
  {
    specMap.vals(SpecBinding#)
  }

  ** Lookup a binding for a spec qname
  SpecBinding? forSpec(Str qname)
  {
    specMap.get(qname)
  }

  ** Lookup a binding for a type
  SpecBinding? forType(Type type)
  {
    typeMap.get(type.qname)
  }

  ** Lookup a binding for a type and if found attempt to resolve to spec
  Spec? forTypeToSpec(Namespace ns, Type type)
  {
    binding := forType(type)
    if (binding == null) return null
    return ns.spec(binding.spec, false)
  }

  ** Map thunk for given spec or raise exception
  Thunk thunk(Spec spec)
  {
    loadLib(spec.lib).loadThunk(spec)
  }

  ** Add new spec binding
  SpecBinding add(SpecBinding b)
  {
    b = specMap.getOrAdd(b.spec, b)
    b = typeMap.getOrAdd(b.type.qname, b)
    return b
  }

  ** Load bindings for given library
  SpecBindingLoader loadLib(Lib lib)
  {
    load(lib.name)
  }

  ** Load bindings for given library and return the loader of its
  ** specs.  Called on every load of a lib and for every thunk, so the
  ** loader is made and its `loadLib` run once, then cached.  It is
  ** cached only after `loadLib` returns, so a caller never gets a
  ** loader whose lib bindings are still being added.  Racing callers
  ** may each run `loadLib`, which is safe since `add` keeps the first
  ** binding of each spec.  A loader which fails to load is not cached,
  ** so the next call tries again.
  SpecBindingLoader load(Str libName)
  {
    cached := loaded.get(libName) as SpecBindingLoader
    if (cached != null) return cached
    loader := makeLoader(libName)
    return loader == null ? noLoader : loaded.getOrAdd(libName, loader)
  }

  ** Make the loader of a library and load its library level bindings,
  ** or return null if it fails to load
  private SpecBindingLoader? makeLoader(Str libName)
  {
    // check if we have a loader
    loaderType := loaders.get(libName) as Str
    if (loaderType == null) return noLoader

    // create loader from SpecLoader qname or pod name
    SpecBindingLoader? loader
    try
    {
      if (loaderType.contains("::"))
      {
        loader = Type.find(loaderType).make
      }
      else
      {
        loader = PodBindingLoader(Pod.find(loaderType))
      }
    }
    catch (Err e)
    {
      if (!Env.cur.isBrowser) warn("SpecBindings cannot load xeto lib '$libName': $e")
      return null
    }

    // load at the library level
    loader.loadLib(this, libName)

    // return loader to caller to load individual specs
    return loader
  }

  ** Log warning
  private Void warn(Str msg)
  {
    Console.cur.warn(msg)
  }

  private const Str:Str podToLibs
  private const ConcurrentMap loaders := ConcurrentMap() // libName -> loader qname
  private const ConcurrentMap loaded  := ConcurrentMap() // libName -> SpecBindingLoader
  private static const SpecBindingLoader noLoader := SpecBindingLoader()
  private const ConcurrentMap specMap := ConcurrentMap() // qname -> qname
  private const ConcurrentMap typeMap := ConcurrentMap() // qname -> Type
}

**************************************************************************
** SpecBindingLoader
**************************************************************************

@Js
const class SpecBindingLoader
{
  ** Map Xeto to Fantom bindings for the given library
  virtual Void loadLib(SpecBindings acc, Str libName) {}

  ** Map Xeto to Fantom bindings for the spec if applicable
  virtual SpecBinding? loadSpec(SpecBindings acc, SpecBindingInfo spec) { null }

  ** Default behavior for loading spec via pod reflection
  SpecBinding? loadSpecReflect(SpecBindings acc, Pod pod, SpecBindingInfo spec)
  {
    // lookup Fantom type with same name
    type := pod.type(spec.name, false)
    if (type == null) return null

    // clone CompBindings with this spec/type
    compBase := spec.base.binding as CompBinding
    if (compBase != null) return acc.add(compBase.clone(spec.qname, type))

    // assume Dict mixins are MDictImpl
    if (type.fits(Dict#)) return acc.add(ImplDictBinding(spec.qname,type))

    // enums are scalars
    if (type.fits(Enum#)) return acc.add(EnumBinding(spec.qname, type))

    // interfaces like hx::Ext use generic obj
    if (spec.isInterface) return acc.add(makeInterfaceBinding(spec.qname, type))

    // no joy
    return null
  }

  ** Pod name if mapped to pod
  virtual Str? podName() { null }

  ** Resolve thunk for given spec
  virtual Thunk loadThunk(Spec spec)
  {
    ThunkFactory.cur.create(spec, null)
  }

  ** Create interface binding
  virtual SpecBinding makeInterfaceBinding(Str spec, Type type)
  {
    ObjBinding(spec, type)
  }
}

**************************************************************************
** SpecBindingInfo
**************************************************************************

** SpecBindingInfo is used between RSpec and ASpec to pass in
** information to resolve Fantom type bindings
@Js
mixin SpecBindingInfo
{
  abstract Str name()
  abstract Str qname()
  abstract Spec? base()
  abstract Bool isInterface()
}

**************************************************************************
** PodBindingLoader
**************************************************************************

@Js
const class PodBindingLoader : SpecBindingLoader
{
  new make(Pod pod)
  {
    this.pod = pod
  }

  override Str? podName() { pod.name }

  const Pod pod

  const Type? fantomFuncsType

  override SpecBinding? loadSpec(SpecBindings acc, SpecBindingInfo spec)
  {
    loadSpecReflect(acc, pod, spec)
  }

  override Thunk loadThunk(Spec spec)
  {
    ThunkFactory.cur.create(spec, pod)
  }
}

**************************************************************************
** Base and Special Bindings
**************************************************************************

@Js
internal const class ObjBinding : SpecBinding
{
  new make(Str spec, Type type) { this.spec = spec; this.type = type }
  const override Str spec
  const override Type type
  override Bool isScalar() { false }
  override Bool isDict() { false }
  override Dict decodeDict(Dict xeto) { throw UnsupportedErr("Obj") }
  override Obj? decodeScalar(Str xeto, Bool checked := true) { throw UnsupportedErr("Obj")  }
  override Str encodeScalar(Obj val) { throw UnsupportedErr("Obj") }
  override Bool isInheritable() { false }
}

**
** ListBinding binds a list spec to a Fantom list.  A spec which
** inherits from one is a list too.  The items are not decoded here:
** a list is built item by item by whatever reads it.
**
@Js
const class ListBinding : SpecBinding
{
  new make(Str spec) { this.spec = spec }
  const override Str spec
  override Type type() { List# }
  override Bool isScalar() { false }
  override Bool isDict() { false }
  override Dict decodeDict(Dict xeto) { throw UnsupportedErr(spec) }
  override Obj? decodeScalar(Str xeto, Bool checked := true) { throw UnsupportedErr(spec) }
  override Str encodeScalar(Obj val) { throw UnsupportedErr(spec) }
  override Bool isInheritable() { true }
}

@Js
const class DictBinding : SpecBinding
{
  new make(Str spec, Type type := Dict#) { this.spec = spec; this.type = type }
  const override Str spec
  const override Type type
  override Bool isScalar() { false }
  override Bool isDict() { true }
  override Dict decodeDict(Dict xeto) { xeto }
  override final Obj? decodeScalar(Str xeto, Bool checked := true) { throw UnsupportedErr(spec) }
  override final Str encodeScalar(Obj val) { throw UnsupportedErr(spec) }
  override Bool isInheritable() { true }
}

@Js
const class ScalarBinding : SpecBinding
{
  new make(Str spec, Type type) { this.spec = spec; this.type = type }
  const override Str spec
  const override Type type
  override Bool isScalar() { true }
  override Bool isDict() { false }
  override final Dict decodeDict(Dict xeto)  { throw UnsupportedErr(spec) }
  override Obj? decodeScalar(Str xeto, Bool checked := true)
  {
    type.method("fromStr", checked)?.call(xeto, checked)
  }
  override Str encodeScalar(Obj val) { val.toStr }
  override Bool isInheritable() { false }
}

**
** EnumBinding binds an enum spec to a Fantom enum by key: the key of
** an item is its `KeyedEnum.key` or else its name.
**
@Js
const class EnumBinding : ScalarBinding
{
  new make(Str spec, Type type) : super(spec, type) { this.isKeyed = type.fits(KeyedEnum#) }

  override Obj? decodeScalar(Str xeto, Bool checked := true)
  {
    isKeyed ? KeyedEnum.fromKey(type, xeto, checked) : super.decodeScalar(xeto, checked)
  }

  override Str encodeScalar(Obj val) { XetoUtil.enumKey(val) }

  private const Bool isKeyed
}

@Js
const class CompBinding : DictBinding
{
  new make(Str spec, Type type) : super(spec, type) {}
  virtual This clone(Str spec, Type type) { make(spec, type) }
}

@Js
const class ImplDictBinding : DictBinding
{
  new make(Str spec, Type type) : super(spec, type)
  {
    impl = type.pod.type("M" + type.name, false) ?: type.pod.type(type.name)
  }
  const Type impl
  override Dict decodeDict(Dict xeto) { impl.make([xeto]) }
}

@Js
internal const class SingletonBinding : ScalarBinding
{
  new make(Str spec, Type type, Obj val, Str? altStr := null) : super(spec, type)
  {
    this.val = val
    this.altStr = altStr
  }
  const Obj val
  const Str? altStr
  override Obj? decodeScalar(Str str, Bool checked := true)
  {
    if (str == val.toStr) return val
    if (str == altStr) return val
    if (checked) throw ParseErr(str)
    return null
  }
}

@Js
const class GenericScalarBinding : ScalarBinding
{
  new make(Str spec) : super(spec, Scalar#) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Scalar(spec, str) }
}

**************************************************************************
** Scalar Bindings
**************************************************************************

@Js
internal const class BoolBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Bool.fromStr(str, checked) }
}

@Js
internal const class BufBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Buf.fromBase64(str).toImmutable }
  override Str encodeScalar(Obj v) { ((Buf)v).toBase64Uri }
}

@Js
internal const class CompLayoutBinding : ScalarBinding
{
  new make(Type type) : super("sys.comp::CompLayout", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { CompLayout.fromStr(str, checked) }
}

@Js
internal const class CoordBinding : ScalarBinding
{
  new make(Type type) : super("ph::Coord", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Coord.fromStr(str, checked) }
}

@Js
internal const class DateBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Date.fromStr(str, checked) }
}

@Js
internal const class DateTimeBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true)
  {
    // allow UTC timezone to be omitted if "Z" offset
    if (str.endsWith("Z")) str += " UTC"
    return DateTime.fromStr(str, checked)
  }
}

@Js
internal const class DurationBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Duration.fromStr(str, checked) }
}

@Js
internal const class FilterBinding : ScalarBinding
{
  new make(Type type) : super("sys::Filter", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Filter.fromStr(str, checked) }
}

@Js
internal const class FloatBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Float.fromStr(str, checked) }
}

@Js
internal const class FormatBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Format.fromStr(str) }
}

@Js
internal const class IconBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Icon.fromStr(str, checked) }
}

@Js
internal const class IntBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Int.fromStr(str, 10, checked) }
}

@Js
internal const class LibDependVersionsBinding : ScalarBinding
{
  new make(Type type) : super("sys::LibDependVersions", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { LibDependVersions.fromStr(str, checked) }
}

@Js
internal const class LibFilePatternBinding : ScalarBinding
{
  new make(Type type) : super("sys::LibFilePattern", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { LibFilePattern.fromStr(str, checked) }
}

@Js
internal const class LibMaturityBinding : ScalarBinding
{
  new make(Type type) : super("sys::LibMaturity", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { LibMaturity.fromStr(str, checked) }
}

@Js
internal const class MarkerBinding : SingletonBinding
{
  new make(Type type) : super("sys::Marker", type, Marker.val) {}
}

@Js
internal const class NABinding : SingletonBinding
{
  new make(Type type) : super("sys::NA", type, NA.val, "na") {}
}

@Js
internal const class NoneBinding : SingletonBinding
{
  new make(Type type) : super("sys::None", type, None.val) {}
}

@Js
internal const class NumberBinding : ScalarBinding
{
  new make(Type type) : super("sys::Number", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Number.fromStrStrictUnit(str, checked) }
}

@Js
internal const class RefBinding : ScalarBinding
{
  new make(Type type) : super("sys::Ref", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Ref.fromStr(str, checked) }
  // subtypes such as sys.refs::ContainedByRef decode as Ref
  override Bool isInheritable() { true }
}

@Js
internal const class RepoLibAvailabilityBinding : ScalarBinding
{
  new make(Type type) : super("sys.repo::RepoLibAvailability", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { RepoLibAvailability.fromStr(str, checked) }
}

@Js
internal const class SelectModeBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { SelectMode.fromStr(str, checked) }
}

@Js
internal const class SniBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Sni.fromStr(str, checked) }
}

@Js
internal const class SpanBinding : ScalarBinding
{
  new make(Type type) : super("sys::Span", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Span.fromStr(str, TimeZone.cur, checked) }
}

@Js
internal const class SpanModeBinding : ScalarBinding
{
  new make(Type type) : super("sys::SpanMode", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { SpanMode.fromStr(str, checked) }
}

@Js
internal const class StrBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { str }
}

@Js
internal const class SymbolBinding : ScalarBinding
{
  new make(Type type) : super("ph::Symbol", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Symbol.fromStr(str) }
}

@Js
internal const class TextBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Text.fromStr(str) }
}

@Js
internal const class TimeBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Time.fromStr(str, checked) }
}

@Js
internal const class TimeZoneBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { TimeZone.fromStr(str, checked) }
}

@Js
internal const class UnitBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true)
  {
    // only the primary symbol is allowed
    unit := Unit.fromStr(str, false)
    if (unit != null && unit.symbol != str) unit = null
    if (unit != null) return unit
    if (checked) throw ParseErr("Invalid unit symbol: $str")
    return null
  }
}

@Js
internal const class UnitQuantityBinding : ScalarBinding
{
  new make(Type type) : super("sys::UnitQuantity", type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { UnitQuantity.fromStr(str, checked) }
}

@Js
internal const class UriBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Uri.fromStr(str, checked) }
}

@Js
internal const class VersionBinding : ScalarBinding
{
  new make(Type type) : super(type.qname, type) {}
  override Obj? decodeScalar(Str str, Bool checked := true) { Version.fromStr(str, checked) }
}

**************************************************************************
** Dict Bindings
**************************************************************************

@Js
internal const class LibDependBinding : DictBinding
{
  new make(Type type) : super("sys::LibDepend", type) {}
  override Dict decodeDict(Dict xeto) { MLibDepend(xeto) }
}

@Js
internal const class LinkBinding : DictBinding
{
  new make(Type type) : super("sys.comp::Link", type) {}
  override Dict decodeDict(Dict xeto) { Etc.linkWrap(xeto) }
}

@Js
internal const class LinksBinding : DictBinding
{
  new make(Type type) : super("sys.comp::Links", type) {}
  override Dict decodeDict(Dict xeto) { Etc.links(xeto) }
}

@Js
internal const class SpecDictBinding : DictBinding
{
  new make(Type type) : super("sys::Spec", type) {}
  override Dict decodeDict(Dict xeto) { xeto }
}

