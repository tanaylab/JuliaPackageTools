#!/bin/bash
set -e -o pipefail
# Resolve and instantiate the workspace, then precompile each of the package's projects: the package, its tests and its
# tools. The tests run with `--check-bounds=yes`, which needs its own compiled files, so the package and its tests are
# compiled both ways. A precompile of the whole workspace isn't enough: it skips the projects nested in the package's
# workspace (`Base.Precompilation` collects the members of the root workspace only). Pkg's automatic precompile is off,
# so it doesn't compile the package one way before the call that compiles it both ways at once.
#
# A cache serves any directory with the same files, but its methods keep the path of the directory that compiled it.
# The coverage of the tests and floss match these paths against the package's own files. So the package itself is
# compiled again, both ways, unless its cache was compiled in this directory. Each way compiles in a process started
# with its flags. A compile started from this process fails for the tests' flags, because the modules it loaded were
# compiled without them.
# shellcheck disable=SC2016
JULIA_PKG_PRECOMPILE_AUTO=0 julia --project=. -e '
using Pkg
using TOML
Pkg.resolve()
Pkg.instantiate()
plain = `` => Base.CacheFlags()
tests = `--check-bounds=yes` => Base.CacheFlags(; check_bounds = 1)
for project in vcat(["."], TOML.parsefile("Project.toml")["workspace"]["projects"])
    Pkg.activate(project)
    Pkg.precompile(; configs = project in (".", "test") ? [plain, tests] : [plain])
end
package_name = TOML.parsefile("Project.toml")["name"]
for (flags, _) in (plain, tests)
    run(`$(Base.julia_cmd()) $(flags) --startup-file=no --compiled-modules=strict --project=. -e "
        using $(package_name)
        files = [String(method.file) for name in names($(package_name); all = true)
                 if getfield($(package_name), name) isa Function
                 for method in methods(getfield($(package_name), name)) if method.module == $(package_name)]
        if !all(file -> startswith(file, pwd()), files)
            cache_files = Base.compilecache(Base.PkgId($(package_name)))
            cache_files isa Tuple || error(string(\"failed to compile $(package_name): \", cache_files))
        end
    "`)
end
'
