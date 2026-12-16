# The known solutions of every benchmark that has them (Neo_PLDI18 on its branch, PBE_SLIA_Track_2019), and the
# generating programs (get_solution). Every test item runs on the benchmarks present (`known_benchmarks()`).

@testsetup module KnownBenchmarks
    using HerbBenchmarks
    export known_benchmarks
    "The benchmark modules with known solutions in this checkout."
    known_benchmarks() = [getfield(HerbBenchmarks, m) for m in (:Neo_PLDI18, :PBE_SLIA_Track_2019)
                          if isdefined(HerbBenchmarks, m) && !isnothing(known_solutions_dir(getfield(HerbBenchmarks, m)))]
end

@testitem "Known solutions: data, counts and round trip" setup = [KnownBenchmarks] begin
    using HerbCore, HerbGrammar, .KnownBenchmarks
    @test !isempty(known_benchmarks())
    for mod in known_benchmarks()
        info = get_known_solutions_metadata(mod)
        @test !isempty(info.problems)
        @test info.stored_above_shortest == 2
        @test issubset(info.problems, get_all_identifiers(mod))
        for id in info.problems
            m = get_known_solutions_metadata(mod, id)
            all_ = get_known_solutions(mod, id; include_partial_size = true, with_counts = true)
            complete = get_known_solutions(mod, id)   # only the sizes enumerated in full
            near = get_near_solutions(mod, id; include_partial_size = true)
            # counts per problem as the run recorded them (runs.csv, via index.json)
            @test length(all_) == m.solutions
            @test length(complete) == m.solutions_in_complete_sizes
            @test length(near) == m.near_solutions
            @test issorted([x.count for x in all_])
            @test all(rn -> length(rn) <= m.complete_size, complete)
            @test m.near_recorded || isempty(near)
            # an unsolved problem: empty, with its note
            if isempty(all_)
                @test m.note == "no solution up to size $(m.complete_size)"
                @test isnothing(m.shortest)
            else
                @test m.shortest == minimum(length(x.rulenode) for x in all_)
            end
            isnothing(m.s0) || @test all(x -> m.s0 <= length(x.rulenode) <= m.s0 + 1, near)
            # per size: every size up to size_reached, programs adding up, solutions as in the files
            t = m.sizes
            @test [r.size for r in t] == collect(first(t).size:m.size_reached)
            @test all(r -> r.complete == (r.size <= m.complete_size), t)
            @test sum(r.programs for r in t) == m.programs
            @test all(i -> t[i + 1].programs_before == t[i].programs_before + t[i].programs, 1:length(t)-1)
            @test [r.solutions_stored for r in t] == [count(x -> length(x.rulenode) == r.size, all_) for r in t]
            # everything found up to the shortest solution's size + 2 is stored, and nothing above it
            # (without a solution there is no such bound: every near-solution is stored)
            @test sum(r.solutions for r in t) == m.solutions_found >= m.solutions
            @test sum(r.near_solutions for r in t) == m.near_solutions_found >= m.near_solutions
            bound = isnothing(m.shortest) ? typemax(Int) : m.shortest + info.stored_above_shortest
            @test all(r -> r.solutions_stored == (r.size <= bound ? r.solutions : 0), t)
            @test all(r -> r.near_solutions_stored == (r.size <= bound ? r.near_solutions : 0), t)
            @test sum(r.solutions_stored for r in t if r.complete; init = 0) == m.solutions_in_complete_sizes
            @test [r.near_solutions_stored for r in t] == [count(x -> length(x.rulenode) == r.size, near) for r in t]
            # the status of every size, and the bounds they give
            for r in t
                @test known_solutions_status(mod, id, r.size) == r.solutions_status ==
                      (r.size > bound ? :not_stored : r.complete ? :complete : :partial)
                @test known_solutions_status(mod, id, r.size; near = true) == r.near_solutions_status
                # everything found is stored if the status says so
                r.solutions_status in (:complete, :partial) && @test r.solutions_stored == r.solutions
                r.near_solutions_status in (:complete, :partial) && @test r.near_solutions_stored == r.near_solutions
                r.near_solutions_status == :unknown && @test r.near_solutions == 0
            end
            for near in (false, true)
                @test known_solutions_status(mod, id, m.size_reached + 1; near) == :unknown
            end
            @test known_solutions_status(mod, id, first(t).size - 1) == :complete
            if isnothing(m.shortest)
                @test m.shortest_bounds == (at_least = m.complete_size + 1, at_most = nothing)
            else
                @test m.shortest_bounds == (at_least = m.shortest, at_most = m.shortest)
                # every smaller size was enumerated in full and has no solution
                @test all(r -> r.complete && r.solutions == 0, filter(r -> r.size < m.shortest, t))
            end
            @test isnothing(m.near_shortest_bounds) == !m.near_recorded
            if m.near_recorded
                @test m.near_shortest_bounds == (isnothing(m.s0) ? (at_least = m.complete_size + 1, at_most = nothing) :
                                                                   (at_least = m.s0, at_most = m.s0))
            end
            if !isnothing(m.shortest)
                r = only(filter(r -> r.size == m.shortest, t))
                @test findfirst(r -> r.solutions > 0, t) == findfirst(r -> r.size == m.shortest, t)
                @test r.programs_before < first(all_).count <= r.programs_before + r.programs
            end
        end
        # round trip: every stored line is the string of its parsed rule node
        dir = known_solutions_dir(mod)
        for f in filter(f -> endswith(f, ".txt.gz"), readdir(dir))
            open(joinpath(dir, f)) do io
                for line in eachline(HerbBenchmarks.GzipDecompressorStream(io))
                    s = split(line, '\t')[end]
                    @test string(parse_rulenode(s)) == s
                end
            end
        end
    end
    @test parse_rulenode(" 1 { 4{5, 6} , 2 } ") == RuleNode(1, [RuleNode(4, [RuleNode(5), RuleNode(6)]), RuleNode(2)])
    for bad in ["", "{1}", "3{", "3{1", "3{1,", "3{}", "3}", "3{1;2}", "3{1}x", "a", "3 4"]
        @test_throws ArgumentError parse_rulenode(bad)
    end
end

@testitem "Known solutions: status per size" begin
    using HerbBenchmarks: _solutions_status, _near_solutions_status
    # solved at size 5, every program up to size 8 enumerated, stopped in size 9, stored up to 7
    run = (complete_size = 8, size_reached = 9, bound = 7)
    @test [_solutions_status(s; run...) for s in 4:10] == [:complete, :complete, :complete, :complete, :not_stored, :not_stored, :unknown]
    # stopped in size 6, below the bound
    run = (complete_size = 5, size_reached = 6, bound = 7)
    @test [_solutions_status(s; run...) for s in 4:8] == [:complete, :complete, :partial, :unknown, :unknown]
    # unsolved: nothing was left out
    @test [_solutions_status(s; complete_size = 8, size_reached = 9, bound = nothing) for s in 8:10] == [:complete, :partial, :unknown]

    near(sizes; kw...) = [_near_solutions_status(s; complete_size = 8, size_reached = 9, bound = 7, recorded = true, s0 = 4, capped = false, kw...) for s in sizes]
    @test near(3:6) == [:complete, :complete, :complete, :unknown]        # recorded in sizes 4 and 5 only
    @test near(6:8; s0 = 7) == [:complete, :complete, :not_stored]
    @test near(8:10; s0 = 8, bound = nothing) == [:complete, :partial, :unknown]
    @test near(8:10; s0 = nothing, bound = nothing) == [:complete, :partial, :unknown]
    @test near(3:5; capped = true) == [:complete, :partial, :partial]
    @test near(3:5; recorded = false) == [:unknown, :unknown, :unknown]
end

@testitem "Known solutions: size keywords and failed example" setup = [KnownBenchmarks] begin
    using HerbCore, HerbGrammar, .KnownBenchmarks
    for mod in known_benchmarks()
        # the problem with the most solutions
        ids = get_known_solutions_metadata(mod).problems
        id = ids[argmax([get_known_solutions_metadata(mod, p).solutions for p in ids])]
        m = get_known_solutions_metadata(mod, id)
        sizes(v) = length.(v)
        @test all(==(m.shortest), sizes(get_known_solutions(mod, id; max_above_shortest = 0)))
        @test maximum(sizes(get_known_solutions(mod, id; max_above_shortest = 2))) <= m.shortest + 2
        @test maximum(sizes(get_known_solutions(mod, id; max_size = m.shortest + 1))) <= m.shortest + 1
        @test length(get_known_solutions(mod, id; max_size = 100)) == m.solutions_in_complete_sizes   # still bounded by the complete size
        @test length(get_known_solutions(mod, id; include_partial_size = true)) == m.solutions
        @test get_known_solutions(mod, id; max_above_shortest = 1) == filter(rn -> length(rn) <= m.shortest + 1, get_known_solutions(mod, id))
        @test [x.rulenode for x in get_known_solutions(mod, id; with_counts = true)] == get_known_solutions(mod, id)
        # near-solutions: the problem with the most, filtered by the failed example and by size
        nid = ids[argmax([get_known_solutions_metadata(mod, p).near_solutions for p in ids])]
        s0 = get_known_solutions_metadata(mod, nid).s0
        near = get_near_solutions(mod, nid; include_partial_size = true)
        @test !isempty(near)
        for e in unique(x.failed_example for x in near)
            @test get_near_solutions(mod, nid; failed_example = e, include_partial_size = true) == filter(x -> x.failed_example == e, near)
        end
        @test all(x -> length(x.rulenode) == s0, get_near_solutions(mod, nid; max_above_shortest = 0, include_partial_size = true))
        @test [(x.rulenode, x.failed_example) for x in get_near_solutions(mod, nid; with_counts = true, include_partial_size = true)] ==
              [(x.rulenode, x.failed_example) for x in near]
        @test !has_known_solutions(mod, "no_such_problem")
        @test_throws KeyError get_known_solutions(mod, "no_such_problem")
    end
    @test_throws KeyError get_known_solutions(HerbBenchmarks.DeepCoder_2016, "1")   # a benchmark without known solutions
end

@testitem "Known solutions: they are solutions" setup = [KnownBenchmarks] begin
    using HerbCore, HerbGrammar, .KnownBenchmarks
    using HerbInterpret
    for mod in known_benchmarks()
        for id in get_known_solutions_metadata(mod).problems
            pg = get_problem_grammar_pair(mod, id)
            st = grammar2symboltable(pg.grammar, mod)
            sols = get_known_solutions(mod, id; include_partial_size = true)
            for rn in unique(vcat(first(sols, 1), last(sols, 1)))
                expr = rulenode2expr(rn, pg.grammar)
                @test all(ex -> execute_on_input(st, expr, ex.in) == ex.out, pg.problem.spec)
            end
            # a near-solution fails exactly its stored example
            for x in first(get_near_solutions(mod, id; include_partial_size = true), 3)
                expr = rulenode2expr(x.rulenode, pg.grammar)
                ok = [try execute_on_input(st, expr, ex.in) == ex.out catch; false end for ex in pg.problem.spec]
                @test findall(!, ok) == [x.failed_example]
            end
        end
    end
end

@testitem "Known solutions: grammar fingerprint" setup = [KnownBenchmarks] begin
    using HerbCore, HerbGrammar, .KnownBenchmarks
    for mod in known_benchmarks()
        id = first(get_known_solutions_metadata(mod).problems)
        g = get_grammar(mod, id)
        @test grammar_fingerprint(g) == get_known_solutions_metadata(mod, id).grammar_fingerprint
        g2 = deepcopy(g)
        add_rule!(g2, :($(g.types[end]) = 12345))
        @test grammar_fingerprint(g2) != grammar_fingerprint(g)
        # a stored fingerprint that does not match the grammar: an error, unless check_grammar = false
        empty_known_solutions_cache!()
        HerbBenchmarks._known_index(mod)["problems"][id]["grammar_fingerprint"] = "0000000000000000"
        @test_throws ErrorException get_known_solutions(mod, id)
        @test_throws ErrorException get_near_solutions(mod, id)
        @test get_known_solutions(mod, id; check_grammar = false) isa Vector{RuleNode}
        empty_known_solutions_cache!()
        @test get_known_solutions(mod, id) isa Vector{RuleNode}
    end
end

@testitem "Generating program (get_solution)" setup = [KnownBenchmarks] begin
    using HerbCore, HerbGrammar, .KnownBenchmarks
    using HerbInterpret
    @test isnothing(get_solution(HerbBenchmarks.PBE_SLIA_Track_2019, "phone"))   # no generating programs
    if isdefined(HerbBenchmarks, :Neo_PLDI18)
        mod = HerbBenchmarks.Neo_PLDI18
        rn = get_solution(mod, "001")
        @test rn isa RuleNode
        @test get_solution(mod, "001"; full = true).rulenode == rn
        pg = get_problem_grammar_pair(mod, "001")
        st = grammar2symboltable(pg.grammar, mod)
        @test all(ex -> execute_on_input(st, rulenode2expr(rn, pg.grammar), ex.in) == ex.out, pg.problem.spec)
        @test isnothing(get_solution(mod, "002"))   # benched (overflow), see Neo_PLDI18/README.md
    end
end
