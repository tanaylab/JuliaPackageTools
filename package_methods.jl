# The methods of a loaded package, which the tools that check its code (`floss.jl`, `code_lines.jl`) walk.

# The modules of the package: its own and all its submodules.
function package_modules(root_module::Module)::Set{Module}
    modules = Set{Module}([root_module])
    pending = [root_module]
    while !isempty(pending)
        parent_module = pop!(pending)
        for name in names(parent_module; all = true)
            if isdefined(parent_module, name)
                value = getfield(parent_module, name)
                if value isa Module && value !== parent_module && parentmodule(value) === parent_module
                    push!(modules, value)
                    push!(pending, value)
                end
            end
        end
    end
    return modules
end

# Call `visit(method)` for each method of the `modules` which has a body. This includes a method which a macro of
# another package defines (e.g. the function of a `@barrier`), whose file is that of the macro.
function foreach_module_method(visit::Function, modules::Set{Module})::Nothing
    Base.visit(Core.methodtable) do method
        if method.module in modules && method.source !== nothing
            visit(method)
        end
        return nothing
    end
    return nothing
end

# The real path of the `file` of a method or of a line of its code, or "" if it isn't an existing file.
function real_path_of_file(path_per_file::AbstractDict{Symbol, String}, file::Symbol)::String
    return get!(path_per_file, file) do
        return isfile(String(file)) ? realpath(String(file)) : ""
    end
end

# Call `visit(method, path)` for each method of the `modules` which has a body and is defined in the `paths`.
function foreach_package_method(visit::Function, modules::Set{Module}, paths::Set{String})::Nothing
    path_per_file = Dict{Symbol, String}()
    foreach_module_method(modules) do method
        path = real_path_of_file(path_per_file, method.file)
        if path in paths
            visit(method, path)
        end
        return nothing
    end
    return nothing
end
