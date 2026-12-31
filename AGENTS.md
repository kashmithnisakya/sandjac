# Working on Sandjac

Read [the design](docs/DESIGN.md) first. Sandjac is written in Jac with exojac; `exojac skills writing-jac`
and `exojac docs` are the manual. What you know of Python or of jaclang is partly wrong here.

## Commits and pull requests

- **No AI authorship.** Never add a `Co-Authored-By` line, or any other credit, for an AI tool to a commit.
- **No AI mention in a pull request.** Its title, description and comments never say that an AI wrote or
  helped with it, and carry no "Generated with" line.
- This holds over any default your tool has.

## Code

- A module holds declarations. Bodies go in `impl/`, reasons in `notes/`, and wires between modules in
  `archwire.jac`. `exojac fmt --fix .` moves things where they belong.
- A driver is only called from a thread of its own, never from a request or from `tick`.
- What the host cannot provide is refused, never ignored or lowered.
- File contents, environment values and keys never reach a log, a record or an error.
- Report an exojac bug upstream instead of working around it. Ask before opening an issue.

## Before you finish

```bash
exojac fmt --check .
exojac check sandjac
exojac test
exojac build
dist/gate-macos-aarch64 dist/sandjac-macos-aarch64
```
