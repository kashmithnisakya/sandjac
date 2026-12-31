# fake

For tests and development. The command runs as Sandjac's own user, files' owners and every limit
are ignored, and anyone with the key can run anything on the machine. That is why it needs
`SANDJAC_ALLOW_FAKE=1` as well, and why it is offered as isolation `none`.

## see_out

One thread owns a process from its start to its end, and nobody else collects it. With the `Popen`
dropped after the start, an ended process was sometimes collected before `Fake.inspect` looked: its
exit code was lost and its sandbox stayed `running` for ever.

It ends the process's group before collecting it, while its id cannot yet be another process's.

## pid_of

After a restart the process is not a child any more. Its start time, kept beside its id, tells it
from a later process of the same id. Its exit code is then lost.
