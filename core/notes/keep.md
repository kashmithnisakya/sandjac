# keep

A driver can take seconds to answer, so it is only ever called from a thread of its own
(`do_start`, `do_look`, `do_stop`, `do_sweep`), never from a request or from `tick`. A thread
leaves what it saw in `WORK`, and `tick` applies it to the records.

## DOOR

Held by whatever reads or changes records. Nothing under it waits on a driver.

## WORK

What the threads are doing (`busy`, one at a time for a name) and what they saw (`said`). It is
in memory alone, so after a restart a record still `starting` has no thread: it is stopped.

## create

The record is written before the driver starts, so a kill between the two leaves a record to clean
up after, never a sandbox nobody knows.

## apply

A driver that does not answer changes nothing: only `gone` ends a sandbox.

## sweep

Removes what the driver has and no live record names.

## SandboxView

Times are seconds since 1970.
