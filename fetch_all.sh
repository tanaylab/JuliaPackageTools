#!/bin/bash
set -e -o pipefail
# Fetch the committed tools of this repository into every package in the given directory which uses them (see
# `tools_users.sh`), using `fetch_tools.sh`. Then move the manifest of each package to the pinned versions of the tools.
# Run from the root of this repository: `./fetch_all.sh ~/data/src`.
TOOLS=$(pwd)
PACKAGE_LINES=$(./tools_users.sh "$1")
mapfile -t PACKAGES <<< "$PACKAGE_LINES"
for PACKAGE in "${PACKAGES[@]}"
do
    echo "Fetching into: $PACKAGE"
    (cd "$PACKAGE" && "$TOOLS/fetch_tools.sh" "$TOOLS")
done

# Packages in one workspace share its manifest, so it is updated once, from one of them. One update names the tools of
# all its tool environments, so it keeps the pins of each. An update which names only the tools of one environment
# ignores the pins of the others, and may move a dependency past them. The update runs in a tool environment, since the
# manifest may lack the package's own dependencies. It moves the other packages of the manifest only as far as the pins
# need.
# shellcheck disable=SC2016
julia -e '
using Pkg
using TOML
updated_manifest_paths = Set{String}()
for package_path in ARGS
    manifest_path = Base.project_file_manifest_path(joinpath(package_path, "Project.toml"))
    if manifest_path !== nothing
        if manifest_path in updated_manifest_paths
            continue
        end
        push!(updated_manifest_paths, manifest_path)
    end
    environment_paths = filter(isdir, [
        joinpath(package_path, "deps", environment_name) for
        environment_name in readdir(joinpath(package_path, "deps")) if endswith(environment_name, "_env")
    ])
    tool_names = Set{String}()
    for environment_path in environment_paths
        compat = get(TOML.parsefile(joinpath(environment_path, "Project.toml")), "compat", Dict())
        union!(tool_names, keys(compat))
    end
    println("Updating the tools of: $(package_path)")
    Pkg.activate(first(environment_paths))
    Pkg.update(sort!(collect(tool_names)); preserve = Pkg.PRESERVE_TIERED)
end
' "${PACKAGES[@]}"
