# spec

## spec_digest

Tells one request from another under the same name. It leaves out file contents, environment values
and egress keys: they may be secrets, or made anew for a retry. So a retry that differs only in
those is answered with the sandbox that is there.

## copied

A thread may only be given a request nobody else holds.

## CAPABILITIES

What Flowline's sandbox needs. Add one only with a reason: each is a way to do more as root.
