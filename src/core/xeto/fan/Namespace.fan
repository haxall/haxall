//
// Copyright (c) 2024, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   4 Apr 2024  Brian Frank  Creation
//

using concurrent

**
** Library namespace is a pinned manifest of specific library versions.
** Namespaces may lazily load their libs, in which case not all operations
** are supported. Create a new namespace via [XetoEnv.createNamespace].
**
@Js
const mixin Namespace
{

//////////////////////////////////////////////////////////////////////////
// Identity
//////////////////////////////////////////////////////////////////////////

  ** Environment used to create this namespace
  abstract XetoEnv env()

  ** Timestamp when this namespace was built
  abstract DateTime ts()

  ** Base64 digest for this namespace based on its lib versions
  ** Note: this digest only changes when the libs and/or versions are
  ** modified.  It is **not** a digest of the lib contents.
  abstract Str digest()

  ** Access I/O operations using this namespace
  abstract XetoIO io()

//////////////////////////////////////////////////////////////////////////
// Libs
//////////////////////////////////////////////////////////////////////////

  ** List the library name and versions in this namespace.
  abstract LibVersion[] versions()

  ** Lookup the version info for a library name in this namespace.
  abstract LibVersion? version(Str name, Bool checked :=true)

  ** Return if this namespace contains the given lib name.
  ** This is true if version will return non-null regardless of libStatus.
  abstract Bool hasLib(Str name)

  ** Return load status for the given library name:
  **   - `ok`: library is included and loaded successfully
  **   - `err`: library is included but could not be loaded
  **   - null/exception if library not included
  abstract LibStatus? libStatus(Str name, Bool checked := true)

  ** Exception for a library with lib status of `err`, or null otherwise.
  ** Return null/exception if library not included
  abstract Err? libErr(Str name, Bool checked := true)

  ** Get the given library by name.  If the library is not in the namesapce
  ** or could be compiled then raise an exception unless checked is false.
  abstract Lib? lib(Str name, Bool checked := true)

  ** List all libraries. Any libs which cannot be compiled are excluded.
  abstract Lib[] libs()

  ** Get the `sys` library
  @NoDoc abstract Lib sysLib()

//////////////////////////////////////////////////////////////////////////
// Lookups
//////////////////////////////////////////////////////////////////////////

  ** Get a spec by the given qualified name:
  **   - type/mixin: "foo.bar::Baz"
  **   - slot/global: "foo.bar::Baz.qux"
  abstract Spec? spec(Str qname, Bool checked := true)

  ** Get a type spec by the given qualified name.
  abstract Spec? type(Str qname, Bool checked := true)

  ** Get an instance by the given qualified name
  abstract Dict? instance(Str qname, Bool checked := true)

  ** Get all the mixins inherited into the given type.
  ** This operation can be expensive.
  abstract Spec[] mixinsFor(Spec type)

  ** Get only the mixins registered directly for the given type
  ** without walking the inheritance hierarchy.
  abstract Spec[] mixinsOwn(Spec type)

  ** Get the effective spec metadata slots.
  ** This is semantically equivalent to `specx(Spec).slots`.
  abstract SpecMap metas()

  ** Get the effective map of all functions.
  ** This is semantically equivalent to `specx(Funcs).slots`.
  abstract SpecMap funcs()

  ** Compute the extended type spec by merging all meta and slots from
  ** mixins.  This call can be quite expensive; so cache and reuse the
  ** result for your operation.
  abstract Spec specx(Spec type)

  ** Iterate all the top-level types in libs.
  abstract Void eachType(|Spec| f)

  ** Iterate all top-level types in libs until callback returns non-null.
  abstract Obj? eachTypeWhile(|Spec->Obj?| f)

  ** Iterate all the instances in libs
  abstract Void eachInstance(|Dict| f)

  ** Iterate all the direct subtypes of given type
  abstract Void eachSubtype(Spec base, |Spec| f)

  ** Iterate each type that returns true for `isa(type)`: the type
  ** itself and all its direct and indirect subtypes
  abstract Void eachTypeThatIs(Spec type, |Spec| f)

  ** Return if given type has at least one direct subtype.
  abstract Bool hasSubtypes(Spec base)

  ** Iterate instances that are nominally typed by given spec.
  ** The callback function includes the resolve spec for the instance.
  @NoDoc abstract Void eachInstanceThatIs(Spec type, |Dict, Spec| f)

  ** Resolve unqualified type name against all libs:
  **   - one match return it
  **   - zero return null or raise exception based on checked flag
  **   - two or more raise exception regardless of checked flag
  @NoDoc abstract Spec? unqualifiedType(Str name, Bool checked := true)

  ** List all unqualified types against loaded libs.
  @NoDoc abstract Spec[] unqualifiedTypes(Str name)

  ** Resolve unqualified type name as the source of the given lib does:
  **   - type in the lib itself return it
  **   - one match in the lib's depends return it
  **   - zero return null or raise exception based on checked flag
  **   - two or more raise exception regardless of checked flag
  @NoDoc abstract Spec? unqualifiedTypeInLib(Lib lib, Str name, Bool checked := true)

  ** List unqualified types in the given lib, else in its depends.
  @NoDoc abstract Spec[] unqualifiedTypesInLib(Lib lib, Str name)

  ** Resolve a type by its qualified name such as "ph::Meter" or its
  ** unqualified name such as "Meter" using [unqualifiedType] rules:
  **   - one match return it
  **   - zero return null or raise exception based on checked flag
  **   - two or more raise exception regardless of checked flag
  @NoDoc abstract Spec? findType(Str name, Bool checked := true)

  ** Convenience for specForFileExt with support for directories
  @NoDoc abstract Spec specForFile(File file)

  ** Lookup the file spec for the given file extension.  File specs are
  ** subtypes of `sys::File` that declare a `fileExts` in their metadata.
  ** Returns `sys::File` if extension is null or no matches are found.
  @NoDoc abstract Spec specForFileExt(Str? ext)

/////////////////////////
/////////////////////////////////////////////////
// Reflection
//////////////////////////////////////////////////////////////////////////

  ** Spec for Fantom [sys::Type] or the typeof given object
  abstract Spec? specOf(Obj? val, Bool checked := true)

  ** Return if the value is a member of the spec.  A value fits if its
  ** spec fits the given spec via [Spec.fits].  A dict also fits a sugar
  ** spec if its spec is-a the sugar's nominal anchor and it has every
  ** constraint tag.
  ** Fits never checks required slots or queries; use [validate] for that.
  abstract Bool fits(Obj? val, Spec spec)

  ** Query a relationship using the given subject and query spec.
  ** Call given callback function until it returns non-null and return
  ** as overall result of the method.
  @NoDoc abstract Obj? queryWhile(Dict subject, Spec query, Dict? opts, |Dict->Obj?| f)

  ** Create default instance for the given spec.
  ** Raise exception if spec is abstract.
  **
  ** Options:
  **   - `genIds`: generate ids for entity and comp dicts
  **   - `graph`: marker tag to return Dict[] and generate child queries
  **   - `abstract`: marker to supress error if spec is abstract
  **   - `haystack`: marker tag to use Haystack level data fidelity
  abstract Obj? instantiate(Spec spec, Dict? opts := null)

  ** Return choice API for given spec. Callers should prefer the slot
  ** over the type since the slot determines maybe and multi-choice flags.
  ** Raise exception if [Spec.isChoice] is false.
  abstract SpecChoice choice(Spec spec)

  ** Analyze the subject dict and return its slot types. Use the given
  ** spec or if null, then use `spec` tag on dict itself.  Reflection
  ** performs the following normalization:
  **   - maps every name/value pair to a ReflectSlot
  **   - maps every slot from spec (even if not defined by dict)
  **   - normalizes choice slots into ReflectSlot and hides markers
  @NoDoc abstract ReflectDict reflect(Dict subject, Spec? spec := null)

//////////////////////////////////////////////////////////////////////////
// Validation
//////////////////////////////////////////////////////////////////////////

  ** Validate a single value against a spec.  If spec is null,
  ** then validate against `specOf(val)`. Should be called within an
  ** XetoContext context to verify external refs.
  ** Options:
  **   - `haystack`: marker tag to use Haystack level data fidelity
  **   - `ignoreRefs`: marker to skip checking ref targets
  **   - `ignoreMixins`: marker to not use mixins and specx
  **   - `ignoreMissingSlots`: marker to skip missing slot checks
  **   - `ignoreUnresolvedRefs`: marker to skip unresolved ref checks
  **   - `graph`: marker to check query graph such as required points
  abstract ValidateReport validate(Obj? val, Spec? spec := null, Dict? opts := null)

  ** Validate a graph of records using their configured `spec` tag.
  ** Should be called within an XetoContext context to verify external refs.
  ** Uses the same options as [validate].
  abstract ValidateReport validateAll(Dict[] subjects, Dict? opts := null)

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Compile Xeto source code into a temp library.  All dependencies are
  ** resolved against this namespace.  Raise exception if there are any
  ** syntax or semantic errors.
  @NoDoc abstract Lib compileTempLib(Str src, Dict? opts := null)

  ** Debug dump of libs and status
  @NoDoc abstract Void dump(OutStream out := Env.cur.out)
}

**************************************************************************
** LibStatus
**************************************************************************

@Js
enum class LibStatus
{
  ** The library was successfully loaded into namespace
  ok,

  ** Load was attempted, but failed due to compiler error
  err

  @NoDoc Bool isOk() { this === ok }
  @NoDoc Bool isErr() { this === err }
}

