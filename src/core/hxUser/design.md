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

## Security

Users are recs in the runtime folio, and an admin can commit any rec.
So an admin can add and edit users, set any password, and change any
`userRole`.  We don't guard user recs: admin equals su, and op is the
only boundary.  A platform that needs a real su boundary uses its own
ext that stores users outside the project database.

A disabled or expired user cannot login.  `UserExt.login` is the one
place a session is opened, so the check is there.  The commit observer
closes the sessions of a user when its rec is disabled or removed.

## Imports

Each runtime may swap in its own ext for `hx.user`, such as
`hxUserx::XUserExt` in SkySpark.  So only code that boots this ext
may import `hxUser`: hxd, `hx init`, and xs.  They use `UserUtil` to
seed users in a new database before the runtime exists.

Every other pod uses `IUserExt` from `sys.user`.
