# container

## container_of

`nproc` holds the caller's process limit inside gVisor, whose own threads Docker's limit counts too.
Reaching Docker's can end the whole sandbox, so that one is higher.

## open_way_out

Waits for the proxy to say it is ready, so the sandbox's first request is not lost. The proxy is given
to the sandbox by address: Docker's own names do not work in every runtime.

## Container.stop

A part that cannot be removed raises, and the stop is tried again: a sandbox is gone only when its
networks are too.

## Container.run

Docker cannot end an exec, so `timeout` does it from inside. A sandbox that replaced its `timeout`
holds the server for `LATE_SECONDS` more and no longer.
