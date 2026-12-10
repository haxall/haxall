# hxUser

Haxall's implementation of the `hx.user` ext: users and passwords in
the runtime folio, login pages, and the auth pipeline.

## Imports

Each runtime may swap in its own ext for `hx.user`, such as
`hxUserx::XUserExt` in SkySpark.  So only code that boots this ext
may import `hxUser`: hxd, `hx init`, and xs.  They use `UserUtil` to
seed users in a new database before the runtime exists.

Every other pod uses `IUserExt` from `sys.user`.
