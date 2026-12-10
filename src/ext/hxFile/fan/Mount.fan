//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   19 May 2026  Matthew Giannini Creation
//

using util
using xeto
using haystack
using hx

**
** A mount point in the virtual filesystem
**
const abstract class Mount
{
  new make(FileExt ext, Dict config)
  {
    this.ext = ext
    this.config = config
  }

  ** The file ext
  const FileExt ext

  ** Mount config
  const Dict config

//////////////////////////////////////////////////////////////////////////
// HxMount
//////////////////////////////////////////////////////////////////////////

  ** Get the current context
  protected virtual Context cx() { Context.cur }

  ** Get the ext runtime
  protected Runtime rt() { ext.rt }

  ** The full, absolute path of this mount in the virtual filesystem
  Uri mountPoint() { config["mountPoint"] ?: config["mountPath"] }

  ** The name of this mount
  Str name() { mountPoint.name }

  ** Display name
  virtual Str dis() { config["dis"] as Str ?: typeof.name[0..<-"Mount".size] }

  ** Get the absolute path through the virtual filesystem to the mount-relative uri
  Uri mountAbs(Uri mountRel)
  {
    if (mountRel.isAbs || mountRel.isPathAbs) throw ArgErr("Not relative: ${mountRel}")
    return mountPoint.plus(mountRel)
  }

  ** Cleanup any resources allocated by the mount because it is being closed/unmounted
  virtual Void close() { }

//////////////////////////////////////////////////////////////////////////////////
// File - all these methods have the same semantics as similarly
// named methods on sys::File except that they take a Uri (usually mount-relative
// except for the root). This allows for security checks and submount routing.
//////////////////////////////////////////////////////////////////////////////////

  protected static Bool isRoot(Uri uri) { uri.path.isEmpty || uri == `/` }

  virtual Bool exists(Uri uri) { false }

  virtual Int? size(Uri uri) { null }

  virtual Bool isEmpty(Uri uri) { throw ioErr("Unsupported", uri) }

  virtual DateTime? modified(Uri uri) { null }

  virtual Str:Obj? attrs(Uri uri)
  {
    ["hidden": false,
     "readable": true,
     "writable": false,
     "executable": false,]
  }

  virtual File[] list(Uri uri) { File[,] }

  virtual File? toLocal(Uri uri) { null }

  virtual File create(Uri uri) { throw ioErr("Read-only", uri) }

  virtual Void delete(Uri uri)
  {
    try
    {
      if (isRoot(uri)) throw ioErr("Cannot delete root of mount", uri)
      onDelete(uri)
    }
    catch (IOErr err) throw err
    catch (PermissionErr err) throw err
    catch (Err err) throw ioErr("Delete failed", uri, err)
  }

  protected virtual Void onDelete(Uri uri) { throw UnsupportedErr() }

  virtual InStream in(Uri uri, Int? bufferSize)
  {
    throw ioErr("Not supported. Use File.withIn() instead", uri)
  }

  virtual Obj? withIn(Uri uri, [Str:Obj]? opts, |InStream->Obj?| f)
  {
    throw ioErr("File.withIn() not supported", uri)
  }

  virtual OutStream out(Uri uri, Bool append, Int? bufferSize)
  {
    throw ioErr("Not supported. Use File.withOut() instead", uri)
  }

  virtual Void withOut(Uri uri, [Str:Obj]? opts, |OutStream| f)
  {
    throw ioErr("File.withOut() not supported", uri)
  }

  virtual File moveTo(Uri uri, File to)
  {
    if (to.exists) throw IOErr("'to' already exists: $to")

    // try to make this as efficient as possible

    // 1) determine which submounts ultimately handle this uri
    thisSubInfo := targetMount(mountAbs(uri))
    thatSubInfo := targetMount(to.uri)
    if (thatSubInfo == null) return nonAtomicMoveTo(uri, to)

    // 2) get backing files
    thisSub := thisSubInfo[0] as LocalMount
    thatSub := thatSubInfo[0] as LocalMount
    if (thisSub != null && thatSub != null)
    {
      File thisRaw := thisSub.resolve(uri, "rw")
      File thatRaw := thatSub.resolve(thatSubInfo[1], "rw")
      thisRaw.moveTo(thatRaw)
    }
    else
    {
      nonAtomicMoveTo(uri, to)
    }
    return to
  }

  ** Copy the file or directory designated by `uri` to the specified location.
  ** Then, delete the source file or directory
  protected File nonAtomicMoveTo(Uri uri, File to)
  {
    from := ext.resolve(mountAbs(uri))
    from.copyTo(to, ["overwrite": true])
    from.delete
    return to
  }

//////////////////////////////////////////////////////////////////////////
// Security
//////////////////////////////////////////////////////////////////////////

  ** Standard file access checks for this mount
  FileAccess fileAccess() { ext.fileAccess(this) }

  ** Can the user of the context access the mount relative uri.  The
  ** mode has "r" to read and "w" to write.  The default is the
  ** standard checks of `fileAccess`; a mount with a rule of its own
  ** overrides this.
  virtual Bool allowed(Uri uri, Str mode) { fileAccess.allowed(uri, mode) }

  ** Check access to the mount relative uri.  A refused read returns
  ** false so the file resolves as nonexistent and stays hidden, but a
  ** refused write is a PermissionErr
  protected Bool checkAccess(Uri uri, Str mode)
  {
    if (allowed(uri, mode)) return true
    if (mode.contains("w")) throw PermissionErr("Cannot write file: ${mountAbs(uri)}")
    return false
  }

//////////////////////////////////////////////////////////////////////////
// Util
//////////////////////////////////////////////////////////////////////////

  protected File nonexistent(Uri uri) { SyntheticFile(uri) }

  protected IOErr ioErr(Str msg, Uri uri, Err? cause := null)
  {
    IOErr("${msg}: ${mountAbs(uri)} [${mountPoint}]", cause)
  }

  private List? targetMount(Uri uri, DynamicMount dyn := ext.root)
  {
    m := dyn.resolveSubmount(uri)
    if (m == null) return null
    if (m isnot DynamicMount) return [m, dyn.submountRelUri(uri)]
    return targetMount(dyn.submountRelUri(uri), m)
  }
}
