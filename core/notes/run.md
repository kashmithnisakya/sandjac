# run

## begun

A driver is only called from a thread of its own. The request waits on the queue, which holds
`PIECES_WAITING` pieces: a reader that stops makes the thread stop, then give up.

## command_check

Takes one of `SLOTS` when it finds no problem. `do_run` gives it back, so `begun` must follow.

## WRITE

Writes beside the file and renames it, once all of it has arrived.
