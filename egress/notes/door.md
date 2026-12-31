# door

Taken from Flowline's bridge, whose licence is in `LICENSES/flowline-MIT.txt`.

## NEVER

Cloud metadata addresses that count as private, so a rule marked `private` would reach them.

## may_reach

Asked of what a name resolves to, not of the name, so a public name for a private address is refused.
The connection goes to the address that was checked: a second look-up could answer another.
