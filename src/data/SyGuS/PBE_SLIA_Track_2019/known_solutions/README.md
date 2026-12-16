# Known solutions

Every program of the problem's grammar (`get_grammar(benchmark, id)`, from `Start`) was enumerated with a breadth-first iterator (by size), for about 20 minutes per problem. Each program was evaluated on every example. A **solution** gives the expected output on every example; a program that throws on an example is not one. A **near-solution** gives it on all examples but one.

Read them with `get_known_solutions`, `get_near_solutions` and `get_known_solutions_metadata` (`src/utils/known_solutions.jl`), not by hand.

- **What is stored:** the solutions and near-solutions up to the size of the problem's shortest solution + 2 (`stored_above_shortest`). The run also found larger ones; they are not stored, but `index.json` counts them (`solutions_found`, `near_solutions_found`, and per size).
- **Complete sizes:** up to a problem's `complete_size`, every program was enumerated. So for each of these sizes, the set of solutions is complete. `get_known_solutions` returns only these sizes by default.
- **Partial size:** the time limit stopped the enumeration in the size after `complete_size`. The solutions found in it are just as correct, but there may be more of that size, and which ones were found depends on the machine. `include_partial_size = true` adds them.
- **What is known per size:** `known_solutions_status(benchmark, id, size)`, with `near = true` for the near-solutions, gives `:complete` (all programs of this size were checked), `:partial` (the enumeration stopped in this size) or `:unknown` (not reached, or near-solutions not recorded). `sizes` of `get_known_solutions_metadata(benchmark, id)` has the same, with the number found and whether they are stored. So if every size up to `s` is complete and has no solution, the shortest solution has more than `s` nodes.
- **Unsolved problems:** a problem with no solution has an empty file and the note `no solution up to size <complete_size>`, a lower bound on its solution size.
- **Shortest size reached but not finished:** in some problems the time limit stopped the enumeration inside the shortest solution's size (`shortest > complete_size`). So `get_known_solutions` returns none by default; pass `include_partial_size = true`.
- **Near-solutions:** recorded only in the two smallest sizes that have one (`s0`, `s0 + 1`), and not for problems with fewer than 3 examples. A near-solution solves the problem for all examples but one, and the number of redundant programs explodes with the size above the smallest such program, so larger ones add little. The two sizes are for the problem as a whole, not per failed example: if no stored near-solution fails example `i`, there may still be a larger one that does. For an unsolved problem, all of these are stored.

**Bias:** the solutions cover the easier problems. A problem has them only if its shortest solution size was reached within the time limit, and the complete set of that size only if the size was enumerated in full. For the other problems only a lower bound on the solution size is known. The numbers per benchmark are in `get_known_solutions_metadata(benchmark).description`:
- Neo_PLDI18: 68 of 90 problems have solutions, 51 of them all of the shortest size.
- PBE_SLIA_Track_2019: 69 of 124, 66 of them all of the shortest size. They are under the SMT-LIB string semantics of Herb-AI/HerbBenchmarks.jl#123 and #125 (Int64 integers; an overflow throws).

**Counts are positions in one enumeration**, the one above. They are not a general measure of how hard a problem is or how soon another search would find a solution, and are left out of the default output (`with_counts = true`).

Files:
- `<id>.txt.gz`: `<count>\t<rule node>` per line, in the order found.
  - `count` is the number of programs enumerated up to and including this one.
  - The rule node is `string(::RuleNode)` of the problem's grammar, e.g. `45{9{35{42{46},46}}}` (`parse_rulenode`).
- `<id>.near.txt.gz`: `<count>\t<failed example, 1-based>\t<rule node>`.
- `index.json`: `stored_above_shortest`, and per problem `complete_size`, `size_reached`, `programs`, `solutions` (stored), `solutions_found`, `solutions_in_complete_sizes`, `shortest`, `note`, `examples`, `near_recorded`, `near_solutions` (stored), `near_solutions_found`, `s0`, `near_capped`, `grammar_fingerprint` (`grammar_fingerprint`), and `sizes`.
  - `sizes` has a row per program size, from the grammar's smallest program to `size_reached`: `size`, `complete`, `stored` (whether the solutions and near-solutions of this size are stored: all or none), `programs_before`, `programs`, `solutions` and `near_solutions` (found).
  - With it, the smallest solution size and the candidates before it (`programs_before` of `shortest`) are known per size. The last size is partial when the time limit stopped it.
  - It also has the `description` above.

The rule nodes are only valid for the grammar they were enumerated on. The loader therefore checks each problem's grammar fingerprint and stops with an error if the grammar has changed; regenerate the files then.
