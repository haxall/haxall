# hxUser

Haxall's implementation of the `hx.user` ext: users and passwords in
the runtime folio, login pages, and the auth pipeline.  It also binds
the `hx.user` funcs that every runtime shares.

## Funcs

`UserFuncs` runs on every runtime, so it uses only `Context` and
`IUserExt`, never `UserExt`.

The prefs of a user are one xeto dict in "/user/{username}/prefs.xeto"
of the file system.  The `/user/` mount allows only the owner and su,
so the funcs need no access checks of their own.

## Imports

Each runtime may swap in its own ext for `hx.user`, such as
`hxUserx::XUserExt` in SkySpark.  So only code that boots this ext
may import `hxUser`: hxd, `hx init`, and xs.  They use `UserUtil` to
seed users in a new database before the runtime exists.

Every other pod uses `IUserExt` from `sys.user`.
