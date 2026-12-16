#=
Known solutions of a benchmark's problems: programs of the problem's grammar that give the expected output on every
example, up to the shortest solution's size + 2, and the near-solutions (correct on all examples but one). They were
found by enumerating the grammar with a breadth-first iterator (by size), for about 20 minutes per problem. For which
sizes they are all of them, and for which only some, is in [`get_known_solutions_metadata`](@ref) and
[`known_solutions_status`](@ref). The data of a benchmark module `M` is in `known_solutions/` next to `M`'s
source (e.g. `src/data/Neo_PLDI18/known_solutions/`), loaded lazily:

- `index.json`: per problem the metadata (complete size, counts, s0, note, grammar fingerprint, and per size the
  programs enumerated and the solutions found), and a description;
- `<identifier>.txt.gz`: the solutions in the order found, one per line, `<count>\t<rule node>` (count: programs
  enumerated up to and including this one, in the order of the enumeration; rule node: `string(::RuleNode)`,
  e.g. `45{9{35{42{46},46}}}`);
- `<identifier>.near.txt.gz`: the near-solutions, `<count>\t<failed example (1-based)>\t<rule node>`.

The counts are positions in that one enumeration. They are not a general measure of how hard a problem is or how soon
another search finds a solution.

The solutions are biased toward the easier problems: a problem has them only if its shortest solution size was
reached within the time limit, and all those of a size only if that size was enumerated in full
(see `get_known_solutions_metadata`, `description`); for the others only a lower bound on the solution size is
known.

The rule nodes use the rule indices of the problem's grammar (`get_grammar(M, identifier)`), so they are only
valid for the grammar they were enumerated on: its fingerprint ([`grammar_fingerprint`](@ref)) is stored and
checked on load.
=#

"The folder name of a benchmark's known solutions, next to the benchmark module's source."
const KNOWN_SOLUTIONS_FOLDER = "known_solutions"

const _KNOWN_DIRS = Dict{Module, Union{String, Nothing}}()
const _KNOWN_INDEX = Dict{Module, Any}()
const _KNOWN_FILES = Dict{Tuple{Module, String, Symbol}, Vector{Any}}()
const _KNOWN_GRAMMAR_OK = Set{Tuple{Module, String}}()

"""
    known_solutions_dir(benchmark::Module) -> Union{String, Nothing}

The folder of `benchmark`'s known solutions (`src/data/.../<benchmark>/known_solutions`), or `nothing` if the
benchmark has none.
"""
function known_solutions_dir(benchmark::Module)
    get!(_KNOWN_DIRS, benchmark) do
        root = normpath(joinpath(@__DIR__, "..", "data"))
        for (dir, _, _) in walkdir(root)
            basename(dir) == string(nameof(benchmark)) && isdir(joinpath(dir, KNOWN_SOLUTIONS_FOLDER)) &&
                return joinpath(dir, KNOWN_SOLUTIONS_FOLDER)
        end
        return nothing
    end
end

"The parsed `index.json` of `benchmark` (cached); a `KeyError` if it has no known solutions."
function _known_index(benchmark::Module)
    get!(_KNOWN_INDEX, benchmark) do
        dir = known_solutions_dir(benchmark)
        isnothing(dir) && throw(KeyError("$(benchmark) has no known solutions"))
        JSON.parsefile(joinpath(dir, "index.json"))
    end
end

"""
    has_known_solutions(benchmark::Module, identifier::AbstractString) -> Bool

Whether `benchmark` has known solutions for problem `identifier` (it was enumerated; an unsolved problem has them
too, an empty set, see [`get_known_solutions_metadata`](@ref)).
"""
has_known_solutions(benchmark::Module, identifier::AbstractString) =
    !isnothing(known_solutions_dir(benchmark)) && haskey(_known_index(benchmark)["problems"], identifier)

# `parse_rulenode` belongs in HerbCore (the inverse of `string(::RuleNode)`; proposed there). With a HerbCore that has
# it, HerbBenchmarks uses and re-exports HerbCore's; until then this copy (the same code).
if !isdefined(HerbCore, :parse_rulenode)
    """
        parse_rulenode(s::AbstractString) -> RuleNode

    Parse a `RuleNode` from the string that `string(::RuleNode)` gives: the rule index, then the children in braces,
    separated by commas (e.g. `"3{1,12{4,5}}"`); spaces around indices, braces and commas are allowed. The inverse of
    `string` for `RuleNode`s without holes (`parse_rulenode(string(node)) == node`), the run-time counterpart of
    `@rulenode`. Holes are not supported; an `ArgumentError` for a malformed string. HerbBenchmarks' copy until
    HerbCore has it.
    """
    function parse_rulenode(s::AbstractString)
        b = codeunits(String(s))
        n = length(b)
        pos = 1
        skip() = (while pos <= n && b[pos] in (UInt8(' '), UInt8('\t'), UInt8('\n')); pos += 1; end)
        bad(what) = throw(ArgumentError("$what at position $pos in rule node string \"$s\""))
        function node()
            skip()
            ind = 0
            start = pos
            while pos <= n && UInt8('0') <= b[pos] <= UInt8('9')
                ind = 10ind + (b[pos] - UInt8('0'))
                pos += 1
            end
            pos > start || bad("expected a rule index")
            skip()
            (pos <= n && b[pos] == UInt8('{')) || return RuleNode(ind)
            pos += 1
            children = AbstractRuleNode[node()]
            while true
                skip()
                pos <= n || bad("expected ',' or '}'")
                if b[pos] == UInt8(',')
                    pos += 1
                    push!(children, node())
                elseif b[pos] == UInt8('}')
                    pos += 1
                    return RuleNode(ind, children)
                else
                    bad("expected ',' or '}'")
                end
            end
        end
        rn = node()
        skip()
        pos == n + 1 || bad("unexpected character")
        return rn
    end
end

"""
    grammar_fingerprint(grammar::AbstractGrammar) -> String

A fingerprint of the rules of `grammar` (64-bit FNV-1a, hexadecimal, of every rule's index, type, expression and
child types, in order; constraints are not included): rule nodes of one grammar are valid for another one with
the same fingerprint. Stable across Julia sessions and versions (no `hash`).
"""
function grammar_fingerprint(grammar::AbstractGrammar)
    h = 0xcbf29ce484222325
    text = join(("$(i)\t$(grammar.types[i])\t$(grammar.rules[i])\t$(join(grammar.childtypes[i], ","))" for i in eachindex(grammar.rules)), "\n")
    for b in codeunits(text)
        h = (h ⊻ b) * 0x00000100000001b3
    end
    return string(h; base = 16, pad = 16)
end

"""
    get_known_solutions_metadata(benchmark::Module) -> NamedTuple
    get_known_solutions_metadata(benchmark::Module, identifier::AbstractString) -> NamedTuple

For the benchmark: how its known solutions were found and which problems they cover (`description`, with the bias
toward easier problems), `stored_above_shortest` (solutions and near-solutions are stored up to the problem's shortest
solution size + this) and the problems that have them (`problems`, the solved and the unsolved). For one problem:
- `complete_size`: every program up to this size was enumerated, so for each of these sizes the set of solutions found
  is complete (and reproducible). The time limit stopped the enumeration in the next size, so its set of solutions
  is partial: correct solutions, but there may be more, and which ones were found depends on the machine;
- `size_reached`, `programs` (enumerated in all), `shortest` (the smallest solution size, `nothing` if none),
  `solutions` (stored: those of size `shortest + stored_above_shortest` or less), `solutions_in_complete_sizes` (those
  of them in sizes up to `complete_size`), `solutions_found` (by the run, all sizes);
- `shortest_bounds`: what is known about the size of the problem's shortest solution, `(at_least, at_most)`. With a
  solution, both are `shortest`: every smaller program was checked, so it is the shortest there is. Without one,
  `at_least` is `complete_size + 1` and `at_most` is `nothing`;
- `near_shortest_bounds`: the same for the shortest near-solution; `nothing` if near-solutions were not recorded;
- `note`: `"no solution up to size <complete_size>"` for a problem with no solution (a lower bound on its solution
  size), else empty;
- `examples`; `near_recorded` (false for fewer than 3 examples), `near_solutions` (stored: the same sizes as the
  solutions; for an unsolved problem, every one recorded), `near_solutions_found` (recorded by the run, only in the
  sizes `s0` and `s0 + 1`), `s0` (the size of the first near-solution, `nothing` if none), `near_capped` (recording
  stopped at 10^6);
- `grammar_fingerprint`: of the grammar the rule nodes refer to ([`grammar_fingerprint`](@ref));
- `sizes`: per program size enumerated (ascending, from the smallest program of the grammar to `size_reached`), a
  `(size, complete, programs_before, programs, solutions, solutions_stored, solutions_status, near_solutions,
  near_solutions_stored, near_solutions_status)`: `complete` is `size <= complete_size` (all programs of that size
  enumerated); the two statuses say whether the stored set of that size is all there is, see
  [`known_solutions_status`](@ref);
  `programs_before` the programs enumerated before this size, `programs` those of this
  size (all of them if complete, else the ones reached), `solutions` and `near_solutions` those found in it,
  `solutions_stored` and `near_solutions_stored` those stored (all found in the size, or 0 above the bound). For
  example the candidates a search by size checks before the shortest solution's size are `programs_before` of
  `shortest`.
A `KeyError` if there are none.
"""
function get_known_solutions_metadata(benchmark::Module)
    idx = _known_index(benchmark)
    return (description = idx["description"], stored_above_shortest = idx["stored_above_shortest"],
            problems = sort(collect(keys(idx["problems"]))))
end

function get_known_solutions_metadata(benchmark::Module, identifier::AbstractString)
    has_known_solutions(benchmark, identifier) || throw(KeyError("$(benchmark) has no known solutions for problem $(identifier)"))
    m = _known_index(benchmark)["problems"][identifier]
    v(k) = isnothing(m[k]) ? nothing : m[k]
    bound = isnothing(v("shortest")) ? nothing : m["shortest"] + _known_index(benchmark)["stored_above_shortest"]
    status(size) = _solutions_status(size; complete_size = m["complete_size"], size_reached = m["size_reached"], bound)
    near_status(size) = _near_solutions_status(size; complete_size = m["complete_size"], size_reached = m["size_reached"], bound,
                                               recorded = m["near_recorded"], s0 = v("s0"), capped = m["near_capped"])
    bounds(size) = isnothing(size) ? (at_least = m["complete_size"] + 1, at_most = nothing) : (at_least = size, at_most = size)
    sizes = [(size = r["size"], complete = r["complete"], programs_before = r["programs_before"], programs = r["programs"],
              solutions = r["solutions"], solutions_stored = r["solutions_stored"],
              solutions_status = status(r["size"]), near_solutions = r["near_solutions"],
              near_solutions_stored = r["near_solutions_stored"], near_solutions_status = near_status(r["size"])) for r in m["sizes"]]
    return (complete_size = m["complete_size"], size_reached = m["size_reached"], programs = m["programs"],
            solutions = m["solutions"], solutions_found = m["solutions_found"],
            solutions_in_complete_sizes = m["solutions_in_complete_sizes"], shortest = v("shortest"),
            shortest_bounds = bounds(v("shortest")), near_shortest_bounds = m["near_recorded"] ? bounds(v("s0")) : nothing, note = m["note"],
            examples = m["examples"], near_recorded = m["near_recorded"], near_solutions = m["near_solutions"],
            near_solutions_found = m["near_solutions_found"], s0 = v("s0"),
            near_capped = m["near_capped"], grammar_fingerprint = m["grammar_fingerprint"], sizes = sizes)
end

# Whether the stored set of solutions of size `size` is all there is (see `known_solutions_status`). `bound` is the
# largest size stored (`nothing` without a solution: then nothing was left out).
function _solutions_status(size::Int; complete_size, size_reached, bound)
    size > size_reached && return :unknown
    !isnothing(bound) && size > bound && return :not_stored
    return size <= complete_size ? :complete : :partial
end

# The same for the near-solutions, which were recorded only in sizes `s0` and `s0 + 1` (there are none below `s0`).
function _near_solutions_status(size::Int; complete_size, size_reached, bound, recorded, s0, capped)
    (!recorded || size > size_reached) && return :unknown
    !isnothing(s0) && size > s0 + 1 && return :unknown
    !isnothing(bound) && size > bound && return :not_stored
    capped && size >= s0 && return :partial
    return size <= complete_size ? :complete : :partial
end

"""
    known_solutions_status(benchmark::Module, identifier::AbstractString, size::Int; near = false) -> Symbol

What the stored solutions of problem `identifier` with exactly `size` nodes are (or its near-solutions, with `near`):
- `:complete`: all there are. Every program of this size was checked; if none is stored, there is none.
- `:partial`: some. The time limit stopped the enumeration in this size, so there may be more.
- `:not_stored`: some or all were found, but this size is more than `stored_above_shortest` above the shortest
  solution's, so they are not stored. How many were found is in `sizes` of [`get_known_solutions_metadata`](@ref).
- `:unknown`: nothing is known about this size. It was not reached, or near-solutions were not recorded in it (they
  were recorded only in the two smallest sizes that have one, and not for problems with fewer than 3 examples).

Every stored solution is correct, whatever the status. A `KeyError` if the problem has no known solutions.
"""
function known_solutions_status(benchmark::Module, identifier::AbstractString, size::Int; near::Bool = false)
    m = get_known_solutions_metadata(benchmark, identifier)
    for r in m.sizes
        r.size == size && return near ? r.near_solutions_status : r.solutions_status
    end
    size > m.size_reached && return :unknown
    # below the grammar's smallest program: there are no programs of this size
    return near && !m.near_recorded ? :unknown : :complete
end

"""
    _check_known_grammar(benchmark, identifier)

Error unless the fingerprint of `get_grammar(benchmark, identifier)` is the stored one (checked once per problem).
"""
function _check_known_grammar(benchmark::Module, identifier::AbstractString)
    (benchmark, identifier) in _KNOWN_GRAMMAR_OK && return
    stored = get_known_solutions_metadata(benchmark, identifier).grammar_fingerprint
    now = grammar_fingerprint(get_grammar(benchmark, identifier))
    now == stored || error("the grammar of $(benchmark) problem $(identifier) is not the one its known solutions were enumerated on " *
                           "(fingerprint $(now), stored $(stored)): their rule nodes do not apply; regenerate them, or pass check_grammar = false")
    push!(_KNOWN_GRAMMAR_OK, (benchmark, identifier))
end

"""
    _known_lines(benchmark, identifier, kind) -> Vector

The parsed lines of a problem's `:solutions` or `:near` file (cached): `(count, rulenode, size)`, or
`(count, failed_example, rulenode, size)`.
"""
function _known_lines(benchmark::Module, identifier::AbstractString, kind::Symbol)
    get!(_KNOWN_FILES, (benchmark, String(identifier), kind)) do
        has_known_solutions(benchmark, identifier) || throw(KeyError("$(benchmark) has no known solutions for problem $(identifier)"))
        file = joinpath(known_solutions_dir(benchmark), identifier * (kind == :near ? ".near.txt.gz" : ".txt.gz"))
        out = Any[]
        open(file) do io
            for line in eachline(GzipDecompressorStream(io))
                isempty(line) && continue
                f = split(line, '\t')
                rn = parse_rulenode(f[end])
                push!(out, kind == :near ? (parse(Int, f[1]), parse(Int, f[2]), rn, length(rn)) : (parse(Int, f[1]), rn, length(rn)))
            end
        end
        out
    end
end

"""
    _size_bound(meta, shortest; max_above_shortest, max_size, include_partial_size) -> Int

The largest size kept: the complete size (unless `include_partial_size`), `shortest + max_above_shortest`,
`max_size`, whichever are given, the smallest.
"""
function _size_bound(meta, shortest; max_above_shortest, max_size, include_partial_size)
    b = include_partial_size ? typemax(Int) : meta.complete_size
    isnothing(max_size) || (b = min(b, max_size))
    isnothing(max_above_shortest) || isnothing(shortest) || (b = min(b, shortest + max_above_shortest))
    return b
end

"""
    get_known_solutions(benchmark::Module, identifier::AbstractString; max_above_shortest = nothing, max_size = nothing,
                        include_partial_size = false, with_counts = false, check_grammar = true)

The known solutions of problem `identifier` as `RuleNode`s of `get_grammar(benchmark, identifier)`, in the order
found (by size). Solutions are stored up to the shortest solution's size + 2 (`stored_above_shortest` of
[`get_known_solutions_metadata`](@ref)). By default only the sizes up to the problem's complete size: for each of
them, the set of solutions is complete. `include_partial_size = true` adds the size in which the time limit stopped
the enumeration: correct solutions too, but there may be more of that size, and which ones were found depends on the
machine. `max_above_shortest = k` keeps sizes up to the shortest solution's size + k; `max_size` is an absolute bound. With `with_counts`, a
vector of `(count, rulenode)`: count is the number of programs enumerated up to and including this one, so a position
in that one enumeration, not a general measure. Empty for a problem with no
solution (see its `note`), and by default also for one whose shortest solution size was reached but not enumerated
in full (`shortest > complete_size`; pass `include_partial_size = true`). A `KeyError` if the problem has no known solutions; an error if its grammar has changed since
(`check_grammar`).
"""
function get_known_solutions(benchmark::Module, identifier::AbstractString; max_above_shortest::Union{Int, Nothing} = nothing,
                             max_size::Union{Int, Nothing} = nothing, include_partial_size::Bool = false,
                             with_counts::Bool = false, check_grammar::Bool = true)
    meta = get_known_solutions_metadata(benchmark, identifier)
    check_grammar && _check_known_grammar(benchmark, identifier)
    b = _size_bound(meta, meta.shortest; max_above_shortest, max_size, include_partial_size)
    lines = filter(l -> l[3] <= b, _known_lines(benchmark, identifier, :solutions))
    return with_counts ? [(count = c, rulenode = rn) for (c, rn, _) in lines] : RuleNode[rn for (_, rn, _) in lines]
end

"""
    get_near_solutions(benchmark::Module, identifier::AbstractString; failed_example = nothing, max_above_shortest = nothing,
                       max_size = nothing, include_partial_size = false, with_counts = false, check_grammar = true)

The near-solutions of problem `identifier`: programs that give the expected output on all examples but one (a wrong
output or an exception on it), as `(rulenode, failed_example)` (1-based), or with `with_counts` `(count, rulenode,
failed_example)`, in the order found. They were recorded only in the two smallest sizes that have one (`s0` and
`s0 + 1`), are stored up to the shortest solution's size + 2 (as the solutions; for an unsolved problem, all of them),
and not recorded for problems with fewer than 3 examples (empty; see `near_recorded`). `failed_example = i` keeps
those failing example `i`. The size keywords and the counts as [`get_known_solutions`](@ref), `max_above_shortest` from `s0`.
"""
function get_near_solutions(benchmark::Module, identifier::AbstractString; failed_example::Union{Int, Nothing} = nothing,
                            max_above_shortest::Union{Int, Nothing} = nothing, max_size::Union{Int, Nothing} = nothing,
                            include_partial_size::Bool = false, with_counts::Bool = false, check_grammar::Bool = true)
    meta = get_known_solutions_metadata(benchmark, identifier)
    check_grammar && _check_known_grammar(benchmark, identifier)
    b = _size_bound(meta, meta.s0; max_above_shortest, max_size, include_partial_size)
    lines = filter(l -> l[4] <= b && (isnothing(failed_example) || l[2] == failed_example), _known_lines(benchmark, identifier, :near))
    return with_counts ? [(count = c, rulenode = rn, failed_example = e) for (c, e, rn, _) in lines] :
           [(rulenode = rn, failed_example = e) for (_, e, rn, _) in lines]
end

"""
    get_solution(benchmark::Module, identifier::AbstractString; full = false)

The program that generated problem `identifier`, where the benchmark has one (`solution_<identifier>`, e.g.
Neo_PLDI18's `solutions.jl`): its `RuleNode` (of `get_grammar(benchmark, identifier)`), or with `full` the whole
record (e.g. `(expr, rulenode, size, neo_program)`). `nothing` if there is none (the benchmark has no generating
programs, or this problem's is benched).
"""
function get_solution(benchmark::Module, identifier::AbstractString; full::Bool = false)
    name = Symbol("solution_" * identifier)
    isdefined(benchmark, name) || return nothing
    s = getfield(benchmark, name)
    return full ? s : s.rulenode
end

"""
    empty_known_solutions_cache!()

Forget the loaded known solutions and checks (they are cached per problem after the first call).
"""
function empty_known_solutions_cache!()
    empty!(_KNOWN_INDEX); empty!(_KNOWN_FILES); empty!(_KNOWN_GRAMMAR_OK); empty!(_KNOWN_DIRS)
    return nothing
end
