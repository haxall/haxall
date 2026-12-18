<!--
title:      Security
author:     Brian Frank
created:    18 Dec 2026
copyright:  Copyright (c) 2026, SkyFoundry LLC
license:    Licensed under the Academic Free License version 3.0
-->

# Overview
Haxall defines the user model shared by every platform built on it:

  - **Users**: the [hx::User] spec for a user account
  - **Roles**: three roles of op, admin, and su
  - **Permissions**: checks of the role to commit records and call functions

How users are stored and managed is left to the platform.  The Haxall
daemon uses a simple design suited to an edge device.  Platforms such as
SkySpark plug in their own user management with stronger guarantees.

# Users
Every user account is modeled by the [hx::User] spec.  A request is
authenticated to a user before it is processed.  The user is then
available to check permissions for the duration of the request.

User management is implemented by the `hx.user` extension.  Each
platform provides its own implementation to define where users are
stored and how they login.

# Roles
Every user has one role defined by the `userRole` tag:

  - **op**: operator with read only access
  - **admin**: administrator of a project
  - **su**: superuser of the whole system

The roles are checked as follows:

  - Commits to the [Folio](Folio) database require admin
  - Functions marked `admin` require admin or su
  - Functions marked `su` require su

Functions that only read data are available to every role.  Functions
that modify a project are marked `admin`.  This includes functions such
as [commit()] and [passwordSet()].  Functions that modify the host or
the installation are marked `su`.  This includes functions to reboot,
install libs, and manage crypto keys.

# Haxall Daemon
The Haxall daemon is a single project with a single database.  It is
designed as a simple edge platform, not a multi-user or multi-tenant
system.

Users are stored as records in the same Folio database as every other
record.  The superuser is created by `hx init`.  Additional users are
created by committing a user record and setting its password with
[passwordSet()].

Because users are records and an admin can commit any record, an admin
can add and edit users, set their passwords, and change any role
including their own.  This means an admin has the same access as su.
The only security boundary is between op and admin.  Only give the admin
role to people you trust with the whole system.

# Platforms
Platforms built on Haxall such as SkySpark use the same roles and the
same permission checks.  But they store users outside of the project
database and only su may manage them.  This enforces the boundary
between admin and su.  These platforms also layer on their own access
control such as which projects a user may access.  See the docs of your
platform for details.

# Disabled Users
A user cannot login if either of these tags is configured:

  - `disabled`: marker to disable the account
  - `expires`: date the account is disabled

When a user record is disabled or removed, the open sessions of that
user are closed.
