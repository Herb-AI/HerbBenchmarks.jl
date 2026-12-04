# Known solutions

Every program of the problem's grammar (`get_grammar(benchmark, id)`, from `Start`) was enumerated by size, without pruning or a size bound, until a time limit per problem. Each program was evaluated on every example. A **solution** gives the expected output on every example; a program that throws on an example is not one. A **near-solution** gives it on all examples but one.

Read them with `get_known_solutions`, `get_near_solutions` and `get_known_solutions_metadata` (`src/utils/known_solutions.jl`), not by hand.

- **Exact part:** up to a problem's `complete_size`, every program was enumerated, so the solutions of those sizes are all of them. `get_known_solutions` returns only these by default.
- **Partial part:** the solutions found above the complete size, before the time limit, depend on the machine (`include_partial_size = true`). Which of them are stored is per benchmark (`partial_stored` in `get_known_solutions_metadata(benchmark)`):
  - Neo_PLDI18 (`"all"`): every one found.
  - PBE_SLIA_Track_2019 (`"shortest"`, to keep the package small): only those of the shortest solution's size, and only where that size is itself partial (the case below). The others were found but not stored; `solutions_found` counts them.
  - Per problem, `partial_sizes_stored` lists the partial sizes stored, and per size `solutions` (found) and `solutions_stored` say how many are there. So a stored solution is exact if its size is at most `complete_size`, and partial otherwise.
- **Unsolved problems:** a problem with no solution has an empty file and the note `no solution up to size <complete_size>`, a lower bound on its solution size.
- **Shortest size reached but not finished:** in some problems the time limit stopped the enumeration inside the shortest solution's size (`shortest > complete_size`). Their solutions are all partial, so `get_known_solutions` returns none by default; pass `include_partial_size = true`.
- **Near-solutions:** recorded only in the two smallest sizes that have one (`s0`, `s0 + 1`), and not for problems with fewer than 3 examples.

**Bias:** the solutions cover the easier problems. A problem has them only if its shortest solution size was reached within the time limit (19 min per problem), and all of that size only if the size was enumerated in full. For the other problems only a lower bound on the solution size is known. The numbers per benchmark are in `get_known_solutions_metadata(benchmark).description`:
- Neo_PLDI18: 68 of 90 problems have solutions, 51 of them all of the shortest size.
- PBE_SLIA_Track_2019: 69 of 124, 66 of them all of the shortest size. They are under the SMT-LIB string semantics of Herb-AI/HerbBenchmarks.jl#123 and #125 (Int64 integers; an overflow throws).

**Counts are positions in one order:** the order of Herb_SandBox's `StableBFSIterator` on the problem's grammar (by size, then shape). It is not (yet) HerbSearch's BFS order (Herb_SandBox #51), so a count is not a general measure of how hard a problem is or how soon another search would find a solution. They are left out of the default output (`with_counts = true`).

Files:
- `<id>.txt.gz`: `<count>\t<rule node>` per line, in the order found.
  - `count` is the number of programs enumerated up to and including this one, in the generator's order (see above).
  - The rule node is `string(::RuleNode)` of the problem's grammar, e.g. `45{9{35{42{46},46}}}` (`parse_rulenode`).
- `<id>.near.txt.gz`: `<count>\t<failed example, 1-based>\t<rule node>`.
- `index.json`: `partial_stored`, and per problem `complete_size`, `size_reached`, `programs`, `solutions` (stored), `solutions_found`, `solutions_exact`, `partial_sizes_stored`, `shortest`, `note`, `examples`, `near_recorded`, `near_solutions`, `s0`, `near_capped`, `grammar_fingerprint` (`grammar_fingerprint`), and `sizes`.
  - `sizes` has a row per program size, from the grammar's smallest program to `size_reached`: `size`, `complete`, `programs_before`, `programs`, `solutions` (found), `solutions_stored`, `near_solutions`.
  - With it, the smallest solution size and the candidates before it (`programs_before` of `shortest`) are known per size. The last size is partial when the time limit stopped it.
  - It also gives the versions, the generator (Herb_SandBox #65) and the `description` above.

The rule nodes are only valid for the grammar they were enumerated on. The loader therefore checks each problem's grammar fingerprint and stops with an error if the grammar has changed; regenerate the files then.
