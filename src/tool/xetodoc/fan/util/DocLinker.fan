//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   3 Jan 2026  Brian Frank  Creation
//

using markdown
using util
using xeto
using xetom

**
** DocLinker is use to resolve shortcut links against current location
**
class DocLinker
{
  ** Constructor with given location; doc is Spec/DocNamespaceChapter
  new make(DocNamespace ns, Lib? lib, Obj? doc)
  {
    this.ns  = ns
    this.lib = lib
    this.doc = doc
    this.uri = DocUtil.linkerToUri(lib, doc)
  }

  ** Resolve destination against current location or null if unresolved.
  ** A qualified link always resolves: when its target cannot be found,
  ** such as a lib not in the namespace, the uri is built from the name
  ** and flagged unverified.
  DocLinkUri? resolve(Str x)
  {
    // handle absolute URIs; unsafe schemes such as javascript: never resolve
    if (x.startsWith("/") || x.contains("//"))
    {
      safe := sanitizer.sanitizeLink(x)
      return safe.isEmpty ? null : DocLinkUri(safe.toUri)
    }

    // parse into libName::docName.slotName#frag
    orig := x
    Str? libName  := null
    Str  docName  := x
    Str? slotName := null
    Str? frag     := null

    colons := x.index("::")
    if (colons != null)
    {
      libName = x[0..<colons]
      docName = x = x[colons+2..-1]
    }

    pound := x.indexr("#")
    if (pound != null)
    {
      frag    = x[pound+1..-1]
      docName = x = x[0..<pound]
    }

    dot := x.index(".")
    if (dot != null)
    {
      slotName = x[dot+1..-1]
      docName  = x = x[0..<dot]
    }

    return doResolve(orig, libName, docName, slotName, frag) ?: unverified(libName, docName, slotName, frag)
  }

  ** Link built from the qualified name without checking the target
  ** exists, with the display text resolve gives each kind; null if not
  ** a well formed qualified name
  private static DocLinkUri? unverified(Str? libName, Str docName, Str? slotName, Str? frag)
  {
    if (libName == null || libName.isEmpty || docName.isEmpty) return null
    if (docName.endsWith("()") && (slotName != null || frag != null)) return null
    if (slotName != null && (slotName.isEmpty || slotName.endsWith("()"))) return null
    if (docName.endsWith("()"))
    {
      name := docName[0..-3]
      return DocLinkUri(DocUtil.qnameToUri("${libName}::Funcs", name), docName, false)
    }
    if (docName == "index") return DocLinkUri(DocUtil.libToUri(libName), libName, false)
    if (slotName != null) return DocLinkUri(DocUtil.qnameToUri("${libName}::${docName}", slotName), slotName, false)
    return DocLinkUri(DocUtil.qnameToUri("${libName}::${docName}", frag), docName, false)
  }

  ** Sanitizer for absolute links and hrefs which browsers could run as script
  internal static const DefaultUrlSanitizer sanitizer := DefaultUrlSanitizer()

  ** Subclass hook after parsing libName::docName.slotName#frag'
  virtual DocLinkUri? doResolve(Str orig, Str? libName, Str docName, Str? slotName, Str? frag)
  {
    // handle function()
    if (docName.endsWith("()"))
    {
      if (slotName != null || frag != null) return null
      name := docName[0..-3]
      Spec? func
      if (libName != null)
      {
        func = ns.lib(libName, false)?.spec("Funcs", false)?.slot(name, false)
      }
      else
      {
        func = ns.func(name, lib)
      }
      if (func == null) return null
      return DocLinkUri(DocUtil.specToUri(func), func.name + "()")
    }

    // handle #frag within chapter
    if (docName.isEmpty && doc is DocNamespaceChapter && frag != null)
    {
      chapter := (DocNamespaceChapter)doc
      if (chapter.headings[frag] == null) return null
      return DocLinkUri(`#${frag}`, frag)
    }

    // lib is required for everything else - resolve libName or use scope
    qualified := libName != null
    Lib? lib
    if (libName == null)
    {
      lib = this.lib
      libName = lib?.name
    }
    else
    {
      // documented libs first, then the rest of the namespace whose
      // pages are generated elsewhere such as when publishing one lib
      lib = ns.lib(libName, false) ?: ns.ns.lib(libName, false)
    }
    if (lib == null) return null

    // doc - index
    if (docName == "index")
    {
      if (slotName != null) return null
      if (frag != null) return null
      return DocLinkUri(DocUtil.libToUri(libName), libName)
    }

    // doc - spec
    spec := qualified ? lib.spec(docName, false) : resolveType(lib, docName)
    if (spec != null)
    {
      dis := spec.name
      if (frag != null) return null
      if (slotName != null)
      {
        // effective slot including those from mixins
        spec = (spec.isType ? ns.specx(spec) : spec).member(slotName, false)
        if (spec == null) return null
        dis = slotName
      }
      return DocLinkUri(DocUtil.specToUri(spec), dis)
    }

    // doc - instance
    inst := lib.instance(docName, false)
    if (inst != null)
    {
      if (slotName != null) return null
      if (frag != null) return null
      return DocLinkUri(DocUtil.toUri(libName, docName), docName)
    }

    // doc - chapter
    chapter := ns.chapters(lib).get(docName)
    if (chapter != null)
    {
      if (slotName != null && slotName != "md") return null
      if (frag != null && chapter.headings.get(frag) == null) return null
      dis := docName == "doc" ? libName : chapter.title
      return DocLinkUri(DocUtil.toUri(libName, docName, frag), dis)
    }

    /* handle images (we don't call DocLinker for Image/Video nodes
    if (slotName == "svg" || slotName == "png" || slotName == "jpeg")
    {
      uri := lib.files.list.find |uri| { uri.path.size == 1 && uri.name == orig }
      if (uri != null) return DocLinkUri(orig.toUri, orig)
      }
    }
    */

    return null
  }

  ** Unqualified type name in library or one of its depends
  private Spec? resolveType(Lib lib, Str name)
  {
    // if in library itself then it always wins
    type := lib.type(name, false)
    if (type != null) return type

    // find all types in lib's depends; search the whole namespace
    // since depends need not be documented libs such as when publishing
    // one lib, and skip nodoc libs which have no pages
    specs := Spec[,]
    ns.ns.libs.each |x|
    {
      if (x.meta.has("nodoc")) return
      spec := x.type(name, false)
      if (spec == null) return
      if (XetoUtil.isInDepends(ns.ns, lib.name, spec.lib.name)) specs.add(spec)
    }
    if (specs.size > 1) throw Err("Ambiguous spec link: $specs")
    return specs.first
  }

  ** File location based on current lib/spec location
  FileLoc loc(FileLoc? markdownLoc)
  {
    // spec use location where spec is defined
    if (doc is Spec) return ((Spec)doc).loc

    // chapter use line within markdown
    if (doc is DocNamespaceChapter)
    {
      loc := ((DocNamespaceChapter)doc).loc
      if (markdownLoc != null) return FileLoc(loc.file, markdownLoc.line)
      return loc
    }

    // if loc if file loc
    if (doc is FileLoc) return doc

    if (lib != null) return lib.loc
    return FileLoc.unknown
  }

  const DocNamespace ns    // namespace and cached chapter headings
  const Uri uri            // current location uri
  const Lib? lib           // current lib scope
  const Obj? doc           // current doc scope (Spec, DocNamespaceChapter)
}

**************************************************************************
** DocLinker
**************************************************************************

** CompilerDocLinker extends DocLinker to look for unresolved links
** in the extra pages (ie the fantom pages, etc)
class CompilerDocLinker : DocLinker
{
  new make(DocCompiler c, Lib? lib, Obj? doc) : super(c.docns, lib, doc)
  {
    this.compiler = c
  }

  override DocLinkUri? doResolve(Str orig, Str? libName, Str docName, Str? slotName, Str? frag)
  {
    // standard implementation
    res := super.doResolve(orig, libName, docName, slotName, frag)
    if (res != null) return res

    // lookup lib page for libName
    if (libName == null) return null
    page := compiler.pagesByUri.get(`/$libName/$docName`)
    if (page == null) return null

    // handle slot
    if (slotName != null)
    {
      specPage := page as DocSpec
      if (specPage == null) return null
      slot := specPage.slots.get(slotName)
      if (slot == null) return null
      return DocLinkUri(page.uri + `#${slotName}`, specPage.name + "." + slotName)
    }

    // handle frag
    if (frag != null)
    {
      // we don't handle this right now
      compiler.warn("Link to extra doc chapter anchor not supported [$orig]", loc(null))
      return null
    }

    return DocLinkUri(page.uri, page.title)
  }

  DocCompiler compiler
}

**************************************************************************
** DocLinkUri
**************************************************************************

** Result from DocLinker.resolve
const class DocLinkUri
{
  ** Constructor
  new make(Uri uri, Str dis := uri.toStr, Bool verified := true)
  {
    this.uri = uri
    this.dis = dis
    this.verified = verified
  }

  ** Normalized uri for the link
  const Uri uri

  ** Base display text to use if shortcut was used
  const Str dis

  ** False if the uri was built from a qualified name whose target was
  ** not found, which still renders but warns as unresolved
  const Bool verified

  ** Debug string
  override Str toStr() { "[$dis]($uri)" }
}

