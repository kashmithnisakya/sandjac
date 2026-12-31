# Working on Sandjac

Read [the architecture](docs/architecture/README.md) first. Sandjac is written in Jac with exojac; `exojac skills writing-jac`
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

## Documentation

A change to the code and the change to its docs and diagrams go in **the same commit**. Before you
finish, look at your diff and update every page in this table that it makes wrong:

| If you change | Update |
| --- | --- |
| A module, or a wire in `archwire.jac` | Both diagrams and the table in `docs/architecture/README.md` |
| A state, a reason, a time, or the order of checks in `create` | `docs/architecture/lifecycle.md` |
| A program, a port, where data is kept, or who is trusted | `docs/architecture/deployment.md` |
| A path, a field, a rule, a status or a code | `docs/api/README.md` |
| An environment variable | The table in `README.md` |
| A choice that is costly to undo | A new page in `docs/decisions/`, and its index |
| Something planned that is now built | Take it out of `docs/DESIGN.md`, and make its dashed parts solid |

- `docs/architecture/` and `docs/api/` say what the code does now, never what it will do. What is planned
  is dashed in a diagram and explained in `docs/DESIGN.md`.
- Diagrams are Mermaid blocks in the Markdown. Do not add image files of them.
- Look at each diagram you change, drawn by GitHub or a Mermaid preview. One that fails to parse shows an
  error to every reader.
- If no page needs a change, say so in the pull request.

## Before you finish

```bash
exojac fmt --check .
exojac check sandjac
exojac test
exojac build
dist/gate-macos-aarch64 dist/sandjac-macos-aarch64
```
