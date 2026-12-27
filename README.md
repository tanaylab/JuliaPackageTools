# JuliaPackageTools

The development and CI scripts shared by the Tanay lab Julia packages.

Each package keeps a committed copy of these files in its `deps/` directory, so a plain `git clone` of the package
just works. The root of this repository mirrors that `deps/` directory. Only this `README.md`, the `Makefile`, the
`.gitignore`, `pin_tools.jl`, `fetch_all.sh` and `tools_users.sh` are not copied.

A package's `Makefile` includes `deps/common.mk`, then adds any rules of its own. The package name and the
documentation version are read from the package's `Project.toml`. `make -j ci` runs the independent stages in
parallel. Each stage writes its output to its own log, `deps/<stage>.log`, which grows while the stage runs. If a stage
fails, its log is printed next to make's error. The build goes on after a stage fails, so one run shows the errors of
every stage which can run. A package's `.gitignore` lists `deps/*.log`.

Everything package-specific about the documentation is in the package's `docs/metadata.toml`. Package-only
scripts stay in the package's own `deps/`, beside the shared ones.

`make docs` builds the package's manual into `docs/v<version>`, which the package's `.gitignore` lists (`docs/v*/`),
so no commit carries it. `make publish_docs`, after pushing a commit, publishes the manual its gate built to the
branch `gh-pages` of the remote `origin`. The repository's GitHub pages serve that branch from its root. It holds the
manual of each version in its own directory, `v<version>`, and an `index.html` which lists them. Each run replaces the
manual of its version, and pushes the branch as a single commit, so the repository holds one copy of each version. It
refuses a tree with changes, or a commit its upstream doesn't have as its head. The first run in a repository whose
commit still has manuals in `docs` copies them into the branch. `PUBLISH_DOCS_DRY_RUN=1` makes the commit and lists
its versions, without pushing it.

A package's `Project.toml` makes it a workspace with its tests and its tools:

```toml
[workspace]
projects = [
    "test",
    "deps/aqua_env",
    "deps/coverage_env",
    "deps/document_env",
    "deps/format_env",
    "deps/jet_env",
    "deps/lint_env",
]
```

Its `test/Project.toml` lists the package itself, from `..` (in `[sources]`). The package, its tests and its tools then
share one `Manifest.toml`, so every tool has one version, and the package and its dependencies are compiled once for
all of them. The first stage of the build, `make precompile`, resolves the workspace and compiles each of the
package's projects. The package and its tests are compiled for the plain flags and for the tests' `--check-bounds=yes`,
and the tools for the plain flags. An extension whose triggers come from 2 projects (e.g. PlotlyDocumenter's
PlotlyBaseExt, which the package's PlotlyBase triggers in the docs) is compiled by neither. So `make precompile` then
loads the package with each tool environment which loads it (`aqua_env`, `document_env` and `jet_env`), and with all
the environment's direct dependencies, which compiles these extensions. Every stage which loads the package runs after
it, with `--compiled-modules=strict`, so a stage which would compile anything fails instead. Only Aqua's persistent
tasks check compiles, a wrapper package of its own.

The other packages of the lab which a package uses are given in its `[sources]` by their relative paths (e.g.
`TanayLabUtilities = {path = "../TanayLabUtilities.jl"}`). These are used only when the package's own environment is
active, so a normal installation from a registry is not affected.

A package keeps the files it copies from another project in a top-level `vendored/` directory, and includes them
from its own module. Its `.gitattributes` marks them `linguist-generated` (`vendored/** linguist-generated`), so
`make ascii` skips them. The check of untested lines skips them too. The documentation doesn't require the docstrings
of the modules they define. A module which the package re-exports is the exception. The package re-exports a module
when it exports a name which the module exports. The documentation's module graph leaves all these modules out. Floss
counts their `using` and `import` statements when it looks for unused dependencies.

`make lint` checks the package's sources with JuliaWorkspaces, under the rules in `deps/JuliaLint.toml`: the `strict`
preset, without the style rules `bare_using` and `string_concat_style`. A `# NOLINT` comment on a line skips its
findings, and an unused `# NOLINT` is an error. An editor's language server looks for a `JuliaLint.toml` from the source
file upward instead, so it shows the default rules.

`make format` formats the Julia files with JuliaFormatter and `reflow.py`, which rewraps comments and docstrings. Then
it lists each line longer than 120 columns, in the Julia files and in the files which `make ascii` checks. A line may
be longer if it has a run of 80 non-space characters (a long name), or if only its trailing markers (e.g.
`# UNTESTED`) make it longer. So may a doctest's output line, and a table row. It is a stage of `make ci`.

`make ascii` lists each line with a non-ASCII character. It checks the tracked text files of `src`, `test` and
`docs/src`, in any language, and the top-level `.md` files. A generated file is exempt when the package's
`.gitattributes` marks it `linguist-generated` (e.g. `test/expected/** linguist-generated`). For each character, it
prints its code point and where it is. In a `.jl` file, that is `code`, a `string`, a `comment` or a `docstring`. In a
`.md` file, it is `markdown`, and in any other file, `text`. In a string, the character is replaced by an escape (e.g.
`\u2014`), which keeps what the code does. In code, it is an operator or a name, which is replaced by its ASCII form
(e.g. `isapprox`). Elsewhere it is prose, and is rewritten in ASCII. It is a stage of `make ci`.

`make test` runs the tests in `TEST_RUNNERS` processes, each with `TEST_THREADS` threads (4 by default). By default,
`TEST_RUNNERS` is the number of CPUs the caller may use, divided by `TEST_THREADS`. The caller chooses the CPUs, e.g.
`taskset -c 0-31,64-95 make -j ci` runs 16 processes on 64 CPUs. `TEST_RUNNERS=1` runs the tests in one process.
Several processes share one NestedTests run, in a new directory under `.nested_tests`. Its name is the time and the
host (e.g. `2026-11-25.14-03-07.n106`). Its claims, which take most of its file operations, are on the local disk,
under `/tmp/$USER/nested_tests`. So are the processes' compile traces, from which the run writes `compiles.tsv`: what
compiled while the tests ran, which the precompiled workloads don't cover. `METACELLS_TRACE_COMPILE=<base>` writes the
traces as `<base>.<pid>.jl` instead, for serial runs too. `deps/test.sh <prefix>...` runs only the tests with these
prefixes.
`deps/test.sh -c .nested_tests/<run>` continues a failed run on the same machine, and runs only the tests which didn't
pass in it. After either, the next build runs all the tests again.

Some code paths run only with one thread. A package's `Makefile` may list the prefixes of the tests which cover them,
e.g. `export ONE_THREAD_TESTS ?= parallel_loops logger`. Once a full run of the tests passes, `make test` runs these
tests again, in one process with one thread. Their coverage counts with that of the full run. `deps/test.sh` with
arguments doesn't run them.

Each tool is pinned to an exact version in the `[compat]` of its environment, so every package, worktree and clone is
checked by the same tools. A dependency of a tool environment which a package also depends on is not pinned, and
follows the packages. `julia pin_tools.jl ~/data/src`, run here, moves the pins to the latest versions which resolve
together with all the packages there which use these tools, their tests and the other tools. `tools_users.sh` lists
these packages: each directory, one or two levels down, with a `deps/tools_version`, in the main checkout of its
repository. Commit the change here, then run `./fetch_all.sh ~/data/src`, also here. It runs `fetch_tools.sh` in each
of these packages, and then moves each of their manifests to the new pins. It moves the other packages of a manifest
only as far as the new pins need. A plain resolve can't do that, since it keeps the versions the manifest already has.
The packages' own dependencies are not pinned. `Pkg.update()` in the workspace moves them.

The packages are developed side by side in one directory, which is itself a workspace over all of them. They then share
one `Manifest.toml`, so a package is compiled once for itself and for every package which uses it. A worktree of a
package needs its siblings beside it. `make worktree TAG=<tag>` creates a worktree of the package, with a copy of the
shared manifest. It lives in a gate directory, `<package>.gates/<tag>/<package>`, beside a link to each other
repository of the directory of the packages. The worktree's usual name (e.g. `DataAxesFormats.jl.gate`) is a link to
it. It uses its siblings through these links, and their compiled files. A sibling's link leads to its worktree of the
same tag if there is one, so a change across packages is gated with the worktree of each: create the worktree of the
lowest package first. Once that worktree is removed, the same link leads to the live tree. Add `COMMIT=<commit>` to
check out
another commit than `HEAD`.

A run in a gate directory has the gate directory as a depot, before the directory of the packages, and after
`~/.julia` (`~/data/src/scripts/julia-depots.sh`). Julia then records the worktree's source files relative to the
gate directory, as it records the live tree's relative to the directory of the packages. So once the worktree's
commits land, the live tree loads the caches its gate compiled, with no compile of its own. A compiled file's methods
still name their source files by the path of the directory that compiled it. The path of every copy of the repository
starts with the path of its live tree, so the tests' coverage counts the methods of any copy. Each count goes to the
current copy's `.cov` file of the same path within the repository. Floss and the code lines map a method of any copy
to the current copy's file the same way. The loader checked that the copy's files have the same contents. A method of
a file in no copy of the repository keeps its own file. The current copy is a copy too, wherever it is: a clone or a
plain `git worktree` loads only the caches it compiled itself. So the coverage's prefix is its own path when the live
tree's path isn't a prefix of it, and a package can be developed in it by itself. A cache compiled in any other copy
of the repository (e.g. a spike's) also serves the package when the files are the same. Its methods would count for
nothing. So `make precompile` loads the package as the stages do, and fails if a cache of such a copy serves it. Its
message names the cache file to delete.

A change to the dependencies of any project of the workspace makes the shared manifest stale. A worktree resolves only
its own copy, so the shared one stays stale until a `Pkg.resolve()` in the workspace. `make shared_manifest` fails
while it is stale, also in a worktree. It is a stage of `make ci`. Julia's default environment (`@v#.#`) may develop
the live packages too, for scripts which run with no project. The stage also fails while its manifest is stale. It
skips that check if the environment has no manifest. A manifest is stale when the hash of its projects changed, or
when a package it develops by path lists other dependencies than the manifest has for it. `Pkg.resolve()` keeps every
registered package at its version, so the default environment is updated by `Pkg.develop` of its developed packages,
with `preserve = Pkg.PRESERVE_TIERED`.

`make remove_worktree TAG=<tag>` removes the worktree. It refuses if the worktree has uncommitted changes, or if its
`HEAD` is on no branch, local or remote. Add `FORCE=1` to remove it anyway. A worktree in a gate directory goes with
its link, and its compiled files stay for the live tree. Its gate directory becomes a link to the directory of the
packages. The methods in the compiled files name their source files by paths in the gate directory, so these paths
lead to the live files (e.g. in a backtrace, or for `@edit`). For a worktree beside the package, it deletes the cache
files Julia compiled for its projects, those of the `julia` it runs with.

`make fetch_tools` copies the files of this repository into the package's `deps/`. It also writes
`deps/tools_version`, with the commit and a hash of each file. The last step of `make ci` verifies the files still
match these hashes. To try a change, edit it in one package's `deps/` and run `make ci` there: every check runs, and
only the last step fails. Then push the change here and run `make fetch_tools` in each package.
`make fetch_tools TOOLS=../JuliaPackageTools` fetches from a local clone instead of GitHub.

`make -k -j ci`, run here, checks the files of this repository, and runs before each commit of it. It formats the Julia
files with JuliaFormatter and `reflow.py`, and the Python files with isort and black. Then it checks that every file is
ASCII, that every file fits the line width, the Python files with flake8, mypy and pylint, and the shell scripts
with shellcheck. The Python checks follow `~/data/src/PYTHON_RULES.md`. The checkers come from the `dev-python` conda
environment, and `PYTHON_TOOLS=<dir>` takes them from another directory. A package's `make format` skips `deps/`, so
the tools are formatted only here.
