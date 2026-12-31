# S2A2: Spec to Algorithm 2

S2A2 learns an **optimisation algorithm** from a few pairs of (unoptimised program, optimised program), then applies it to programs it has never seen, of any length and shape. A prover checks every result.

It is the last step of the Manual Neuronets pipeline (Prolog → pl2ann network → input recovered from the network's output → code learned from that input and output → **the optimisation that turns the original into the learned code**).

## Why a new S2A

S2A and S2GN (`Philosophy/s2g/normalise.pl`) learn from strings. A program then has to be flattened into a string, and that causes three problems we measured:

1. **Fixed shape.** A pattern learned on two-clause programs does not fire on a three-clause program, or on one whose clauses have different body lengths. With S2A, 0 of 16 rewrites carried over to programs of a different shape.
2. **No new pieces.** S2A can only rearrange items already in the input. It can't write `edge(X,Z), path(Z,Y)` from `path(X,Z), edge(Z,Y)`, a formula, or a new predicate.
3. **Optional items.** S2GN's grammars can leave out a case they were learned from. For example, from `["n1,l2,s1", "n1,l2", …]` it requires the trailing `s1`. `s2gn_cover.pl` fixes the coverage, but a grammar still says what programs look like, not how to rewrite them.

S2A2 works on Prolog **terms**:

- **Names and variables are matched as structure, not words.** Only plain data words would need S2GN-style symbols. Predicate names can themselves be generalised: a learned template can say "for any predicates P and E".
- **Position-free.** A program is a set of rules plus a set of facts, so every rewrite is local to the clauses it touches. The rest of the program is an optional segment of any length, including empty.
- **Operators plus conditions.** A rewrite is one of nine operators, each with conditions learned from the examples:
  - delete a clause or a literal;
  - unfold a call;
  - merge two calls;
  - replace a clause by a learned template;
  - extract an independent group of goals into a new predicate;
  - replace a recurrence by its formula;
  - replace a negated guard by its complement;
  - invert a formula.
- **Applied until nothing changes.** The algorithm keeps applying its rules, so chains of any length are handled.

## How it learns

1. **Derivations.** For each training pair, iterative deepening finds a sequence of operator steps from the unoptimised program to the optimised one. Matching ignores variable names, body order, clause order and the names of invented predicates.
2. **Positives and negatives.** Each step taken is a positive instance of its operator. Each other instance of the same operator that was possible in the same state, and would not have led to the target, is a negative.
3. **Conditions.** For each operator, sequential covering picks the smallest conjunction of features that holds for the positives and for no negative. If no single conjunction covers every positive, it keeps several (a disjunction).
4. **Templates.** A replaced clause becomes a template by anti-unification (Plotkin's least general generalisation) over all pairs, with predicate names generalised too.
5. **Prover-guided refinement.** Each learned rule is replayed on its training steps, and the prover checks every rewrite on all inputs built from the program's input predicates, not just the facts given. If it finds a counter-example input, the features that disappear on that input are added as conditions. This is how S2A2 learns that PLOp may merge two calls only when the predicate is functional, although every training example happened to be functional.

## proof/types (`types.pl`)

The eighth MNN item uses proofs to find that one type is the same as, contained in, or related to another, because variables tie argument positions (slots) together. A type is the set of values at a slot `P/N:I`. Three sound proof rules give inclusions that hold for every input:

- **flow**: `P/N:I ⊆ B` when P is defined by rules only and in each clause the head variable at I also stands at B (or at a rule-defined slot already contained in B; recursion is handled by induction on derivation height). `reach(X,Y) :- edge(X,Y). reach(X,Y) :- edge(X,Z), reach(Z,Y).` proves `reach:1 ⊆ edge:1`.
- **cover**: a projection clause `person(X) :- parent(X,_)` proves `parent:1 ⊆ person:1`.
- **chain**: the transitive closure of the two, e.g. `reach:1 ⊆ edge:1 ⊆ node:1`.

From these come **same type** (inclusion both ways: `reach:1 = edge:1`), **related slots** (union-find over shared variables, `X \= Y` and comparisons), **refinement templates** (`num:1 --[X>0]--> pos:1`), **conversion templates** (`pos:1 --[Y is 1+2*X]--> val:2`) and **dimension checks** (`F is M*A` gives kg·m·s⁻² for force; `F is M+A` is refuted). Templates are memoised by clause shape (names and variables abstracted), so a program with the same clause shapes reuses them. `check_inclusion/6` confirms any inclusion on every input over a small domain, or returns a counter-example input.

The optimisation it supports: a unary guard `t(V)` is deleted when V also stands at a slot proved to be contained in t's type (`implied_guard/4`; the S2A2 feature `type_implied_by_related_variable`). Only unary guards are deleted, because membership of each slot separately does not prove a tuple. `types_tests.pl` has 17 tests, including a semantic check of every inclusion the rules infer.

## Spec to algorithm: fold and eureka definitions (`fold.pl`)

The other operators only make a program smaller. Deriving a new algorithm from a naive specification sometimes needs the opposite first: define a new predicate (a **eureka** definition), unfold it, rewrite it with a **lemma**, then **fold** the result back into a call to the new predicate. This is the unfold/fold method of Burstall and Darlington (1977), with the correctness conditions of Tamaki and Sato (1984). The specification is a program that is obviously correct but slow. The result is a faster program, proved to give the same answers.

**Result: six specifications derived, each starting from an empty lemma database, each proved and measured** (`results/fold.txt` lists every step):

| Specification | Strategy | Lemma found and used | Derived program | Proof | Cost of the specification → derived |
| --- | --- | --- | --- | --- | --- |
| `app3` (append three lists) | deforest | none | one pass | least model preserved (Tamaki–Sato) | 771 → 514 steps (lists of 256) |
| naive reverse | accumulate | `app_assoc`, proved | `rev_acc(T,[H|A],R)` | same least model | 33,409 → 513 steps (256) |
| tree flatten | accumulate | `app_assoc`, proved | `flat_acc` threads the list through the tree | same least model | 33,409 → 513 steps (left comb of 256) |
| sum of a list | accumulate | `plus_assoc`, integer axiom | tail-recursive `sum_acc` | equal on integer lists | 257 → 2 pending goals (256) |
| length | accumulate | `plus_assoc`, integer axiom | tail-recursive `len_acc` | same least model | 257 → 2 pending goals (256) |
| Fibonacci on naturals | tuple | none | `fib_tup(N,F(N+1),F(N))` | same least model | 32,836 → 39 steps (n = 20) |

### The rules

| Rule | What it does | Condition checked |
| --- | --- | --- |
| define | adds `d(V1..Vn) :- G1, …, Gk` for a new name `d` | `d` is new |
| unfold | replaces a clause by all its resolvents on one user literal | none (always sound) |
| fold | replaces an instance of a definition's body by its head | the definition's local variables map to distinct variables used nowhere else; a clause from a definition was unfolded first |
| lemma | replaces one side of a lemma by the other | the lemma is in the database, and the same local-variable condition |
| merge | unifies two calls of one predicate with identical first arguments | none for soundness (an instance of a clause); equality then rests on functionality |
| normalise | unfolds a literal whose case argument is a constructor and that matches at most one clause; evaluates `is/2` and comparisons on ground arguments | none |

### Four eureka strategies

- **deforest**: a conjunctive definition such as `app3(X,Y,Z,R) :- app(X,Y,W), app(W,Z,R)` is unfolded on its induction variable and folded back. The intermediate list `W` disappears.
- **accumulate**: a recursive call whose result is consumed afterwards gets a definition that generalises the consumer's other arguments into an accumulator. Inside `is/2`, the generalisation works on subterms. `rev(T,RT), app(RT,[H],R)` gives `rev_acc(T,A,R) :- rev(T,RT), app(RT,A,R)`, and `sum(T,S1), S is S1+H` gives `sum_acc(T,S,A) :- sum(T,S1), S is S1+A`. The step clause must end as a tail call: the definition's outputs go straight into the new call and are never computed afterwards. This rejects `sum_acc(T,S,A) :- sum_acc(T,E,H), S is E+A`, which is correct but no better.
- **tuple**: two recursive calls on related arguments, `fib(s(N),F1), fib(N,F2)`, get one definition that computes both: `fib_tup(N,F1,F2)`. Unfolding on the larger argument and merging the repeated call `fib(s(M),_)` lets it fold into one recursive call, which makes it linear.
- **fuse**: the recursive call and the one literal that consumes its result become one predicate, unfolded on the consumer's case argument. For flatten, `flat2([L|Ls],F) :- flat2(Ls,F0), app(L,F0,F)` gets `flat2_fuse(L,Ls,F) :- flat2(Ls,F0), app(L,F0,F)`. Unfolding `app` on `L` gives `flat2_fuse([],Ls,F) :- flat2(Ls,F)` and `flat2_fuse([X|Xs],Ls,[X|F]) :- flat2_fuse(Xs,Ls,F)`, which folds back. `app` and the intermediate list disappear, and every call is a tail call: on 64 sublists, the most pending goals fall from 65 to 1, for the same 321 resolution steps. `fuse` is tried last, so the six derivations above are unchanged.

### Types beyond lists

Types are declared by their constructors (`set_types/1`). The defaults are `list(E)`, `tree(E)` (`leaf | node(tree(E),E,tree(E))`) and `nat` (`0 | s(nat)`), plus `int`, `num` and `any`. Every check works from the declarations:

- **coverage** uses a pattern matrix, so nested patterns work: `fib(0,_)`, `fib(s(0),_)`, `fib(s(s(N)),_)` covers `nat`, but leaving out `s(0)` is caught.
- **structural recursion**: every recursive call takes a proper subterm at one fixed argument.
- **argument types** of calls and outputs are inferred, so `B is C+D` is known to be on integers when `C` and `D` come from `fib_tup`.

### The lemma database and lemma discovery

A lemma about user predicates is admitted only after `prove_lemma/3` proves it. Both sides are deforested on the same induction variable, and the two derived programs must be the same up to the predicate name. Associativity of append passes. Integer arithmetic facts (associativity of `+`, `*` and `max`) are axioms of the integers. They are used only where their variables are integers, and `verify/5` reports whether every `is/2` in the result is on integers.

When a strategy gets stuck, `discover_lemmas/4` looks at the stuck clauses and conjectures lemmas:

- associativity, when a predicate chains with itself through a private variable (`app(RT,[H],X), app(X,A,R)`);
- commutativity of the same predicate;
- the integer axiom for an operator that chains in `is/2`.

It proves or refutes each conjecture and retries with the good ones. For reverse it proves `app_assoc` and refutes `app_comm` with `[a]`, `[b]`. **No lemma is written by hand in any of the six derivations.**

### Why each result is correct

- **deforest without lemmas or merges.** Only unfold and fold are used, so the least model is preserved exactly (Tamaki–Sato).
- **Otherwise.** Every step keeps every clause true in the specification's least model, so every answer of the result is an answer of the specification (soundness). `verify/5` then checks three things:
  - `total`: the result answers every input of the declared types;
  - `functional`: the specification has at most one answer per input;
  - `slot_type`: the specification answers only inputs of those types.

  The first two give equal answers on every typed input. With the third as well, the **least models are equal**, so the programs agree in **every mode**, not just the one checked. They give the same correct answers, though which queries terminate can differ.
- **Sum.** Summing is equal on integer lists only. The specification also sums lists of floats, where associativity does not hold exactly, and the third check rightly fails.
- **Totality around a cycle.** The fused flatten is a cycle of two predicates: `flat2` calls `flat2_fuse` on the tail of its list, and `flat2_fuse` calls `flat2` back on that tail while it recurses on its own first argument. `total/3` accepts such a back call when the argument it passes is the one `flat2_fuse` received as a proper subterm and kept unchanged. The pair (size of `flat2`'s list, size of `flat2_fuse`'s first argument) then decreases lexicographically around the cycle. A cycle that passes a term that is not smaller, or that changes the kept argument, is refused.
- **Body order.** `verify/5` returns the result with each body ordered so that inputs are bound. The order of a conjunction does not change the least model.
- **Bounded check.** `bounded_equal/7` independently compares the programs on every input up to a size: 255 lists, 723 trees, 341 integer lists, 17 naturals. A second mode, with both arguments given, agrees on every pair tried.

### Learning which strategy to try

`features/3` describes a specification, for example "result used after the recursive call" or "calls on related arguments". `learn_strategies/2` learns, by sequential covering, when each strategy succeeds. From all six:

- deforest when `conjunctive`;
- accumulate when `result_used_after_call ∧ ¬calls_on_related_arguments`;
- tuple when `calls_on_related_arguments`.

Left out one at a time, the learned order needs 9 attempts in total against 12 for the fixed order. It loses one attempt on `app3`, because no other example is conjunctive, and cannot place `fib` first, because no other example uses tupling.

### What is still open

- **More strategies and lemmas.** Lemma discovery conjectures only associativity and commutativity. Strategies that need other lemmas, for example distributivity, or a new data type such as an accumulator pair, need more conjecture schemes.
- **Termination in every mode.** Equal least models give the same answers in every mode. Whether a query terminates is a separate question, and it is not checked.
- **Arithmetic beyond integers.** The integer axioms are not valid for floats, so results that use them are stated for integer inputs.
- **More training examples.** Six examples are few for learning; held-out cases with no similar training example fall back to the fixed order.

## MNN speed-up

`train_mnn/2` trains a small network: one logistic unit over the operator and its cheap features, with the weights stored as Prolog facts (`mnn_weight/2`). It learns from earlier derivations and only **orders** the candidates in the search. Every candidate is still tried, so results are unchanged and only the number of nodes expanded changes. `speedup.pl` measures this leave-one-family-out.

## Results

`./run_families.sh` learns each of the 13 families from its two training pairs, applies the learned algorithm to the test programs, and proves each result. `./check_results.sh` then requires every test to be exact and proved.

| Family | Learned algorithm | Same rule list as the axioms | Tests exact and proved |
| --- | --- | --- | --- |
| duplicate clause | del_clause when duplicate_of_another_clause | yes | 5/5 |
| duplicate literal | del_lit when repeats_another_literal | yes | 4/4 |
| subsumed clause | del_clause when subsumed_by_other_clause | yes | 4/4 |
| implied clause | del_clause when implied_by_the_other_clauses | yes | 1/1 |
| duplicate then subsumed | both of the above, in order | yes | 5/5 |
| PID | del_clause when calls_itself_unchanged; template `P(X,Y) :- P(X,Z), E(Z,Y)` → `P(X,Y) :- E(X,Z), P(Z,Y)` | yes | 3/3 |
| loop2 | unfold | conditions not forced | 3/3 |
| Starlog | unfold; del_clause when defines_unused_non_target | conditions not forced | 3/3 |
| PLOp | unfold when caller_is_a_target (and callee_called_once, callee_not_a_target); del_clause when defines_unused_non_target; merge when functional_in_first_argument | same rules, learned in another order with extra unfold conditions | 3/3 |
| AlgebraPLOp | closed_form when affine_recurrence; invert_formula | conditions not forced | 3/3 (proved on every subset of the facts, gaps included) |
| Detlog | complement_guard | conditions not forced | 3/3 |
| Piglog2 | extract | conditions not forced | 3/3 |
| proof/types | del_lit when type_implied_by_related_variable | yes | 4/4 |

**Total: 44 of 44 tests exact (same output as the axioms) and proved.**

- "Conditions not forced" means no training step had a negative, so no condition was needed to separate them. The operator only fires where it is sound, so the output still equals the axioms' output.
- AlgebraPLOp's closed form keeps the recurrence's base fact and a guard, `forall(between(1, I, K), n(K))`: the recurrence reaches index I only through every index before it, so the formula is used only when none is missing. With the guard, the closed form equals the recurrence on every subset of the facts, including those with a gap (for example, n(2) missing), where an unguarded formula gave t(3,18) and the recurrence did not. The inverse finds the one index that could give V and checks it with one call to the closed form. The prover evaluates `forall(between(L, H, K), G)` over the model, stratified like `\+`.
- PLOp deletes helpers that nothing calls after unfolding and merging, as Starlog does.

MNN speed-up (search nodes to find each pair's derivation, trained leave-one-family-out, `results/speedup.txt`; nodes counted for solved pairs only): **364,029 nodes in fixed order, 99,561 in MNN order (3.7x fewer), with the same answers.** The largest gains are Detlog (9.2x), PLOp (8.2x), Piglog2 (4.9x), loop2 and AlgebraPLOp (3.2x) and Starlog (2.8x). It is slower on proof/types (0.56x) and on three of the four searches under 30 nodes. One PLOp pair is not solved within 2 minutes in either order; it is left out of the counts, because an unsolved pair's count measures the machine's speed, not the search.

Time limits nest correctly: `limited/2` catches only its own limit, so an enclosing limit is never swallowed. It uses `call_with_time_limit/3` where SWI-Prolog has it (9.1.2 and later) and `call_with_time_limit/2` otherwise; on older versions the missing predicate used to make every limited check fail, so functionality (PLOp's merge), implied clauses and closed forms were never found. Without this, AlgebraPLOp's search ran past its limit for over 40 minutes. With it, the search takes 315 nodes.

`calc/calc_check.pl` checks the worked calculations quoted in the report (15/15; run `swipl calc/calc_check.pl`, which exits 1 if any check fails). `calc/flies.lp` is the hand-written clingo inversion example.


## The MNN pipeline (`pipeline.pl`)

`pipeline(P0, Targets, Options, P, Log, Proof)` runs every family's rule list on one program, pass after pass, until a whole pass changes nothing, then proves the result equal to P0 (syntactically, or on every subset of the facts).

- **Order-independent where rules commute.** Type pruning then Piglog2 extraction, and extraction then the pipeline, give the same program.
- **No loops.** A program already seen is never accepted again, so Starlog's unfold cannot inline the predicates Piglog2 has just extracted.
- **Size-guarded.** A family's result is kept only if it lowers the estimated size of the typed ground network (the network pl2ann builds): the sum over rules of ground instances × (body literals + 1), each variable ranging over its smallest slot type, with slot types taken from the facts and passed through derived predicates. Equal size with fewer literals also counts.
- **`keep(Families)`** takes those families' rewrites whenever they change the program. Piglog2's extraction pays in parallel time, and PLOp's merge in Prolog calls, not always in network size.

| Program | Default result | With keep |
| --- | --- | --- |
| guard + two independent groups | guard pruned, unused `person/1` deleted; extraction refused (estimate 90 → 93; pl2ann, typed from the facts: 46 → 66 neurons) | `keep([piglog2])`: pruned, then extracted |
| PLOp `report` | unchanged (estimate 234 → 270; pl2ann, typed: 281 → 416 edges) | `keep([plop])`: unfolded, merged, helpers deleted; proved on 2,048 subsets |
| AlgebraPLOp `base3_step5` | guarded closed form and inverse (estimate 104 → 40); proved on 16 subsets | |
| Starlog `chain3` | nested into one rule (pl2ann, typed: 62 → 38 neurons) | |

`pipeline_tests.pl` has 8 tests.

## Input/output pairs

[`io_pairs/io_pairs.md`](io_pairs/io_pairs.md) holds 200 input/output pairs, each produced by running the code (`io_pairs/generate.pl`). They cover: all 13 families learned from their training programs; the learned algorithms on all 44 test programs and 26 training programs; 14 specifications through spec to algorithm, and the first six with each strategy alone; lemmas and their discovery; the totality, functionality and answer-type checks; bounded checks; and proof/types.

Three of the new specifications show open problems:

- Tree size has no derivation, because its two recursive results are added together.
- Doubling every element has no derivation, which is expected: it is already linear.
- "Append four lists" derives, but the totality check fails on the result.

[`io_pairs/io_synth_pairs.md`](io_pairs/io_synth_pairs.md) holds 200 more pairs for `io_synth.pl`, each produced by running the code (`io_pairs/generate_io_synth.pl`). Each program found is proved equal to a hand-written reference program for every input of its declared types (`io_proof.pl`), or the pair says it is not proved. Each is also run against its reference on a pool of inputs.

| Category | Pairs | Result |
| --- | --- | --- |
| signals | 20 | |
| anti-unification | 20 | |
| hierarchy | 70 | all 70 proved equal to their reference, and equal on the pool |
| reductions | 15 | |
| genetic | 20 | 12 proved; all 20 equal on the pool |
| active | 20 | all 20 proved, and equal to the oracle on the pool |
| checks | 20 | 8 on the prover (4 proved, 4 correctly refused), 6 on running programs, 6 on the hand-over to `fold.pl` |
| to-algorithm | 15 | all 15 proved equal to their reference; `fold.pl` derives and proves a faster program for all 15 (14 accumulators, and flatten by `fuse`) |

The 70 hierarchy problems cover maps, maps inside maps, filters, filters on each sublist, filters gated by the whole list, maps that use the whole list, templates from anti-unification and folds. The genetic pairs are 16 pipelines, plus one pipeline with five seeds.

The 8 genetic programs that are not proved are equal to their reference only by a law the prover does not use:

- squaring before filtering on parity (seeds 2 and 3, and the squares of the odd elements), which works because x·x and x have the same parity;
- Σ2x = 2Σx (the sum of the doubled odd elements, twice the sum);
- the largest square is the square of the largest absolute value;
- `last(msort(L))` is `max_list(L)`, and the first element of the reverse is the last element.

All 8 agree with their reference on all 1,555 lists of the pool.

## Nested predicates from input/output (`io_synth.pl`)

The step before optimisation in the Manual Neuronets pipeline is "code learned from that input and output". `io_synth.pl` does it: from examples `In-Out` of an unknown predicate it writes a Prolog program, and invents helper predicates where one flat rule cannot express the behaviour. Each helper is a predicate of its own, so the hierarchy shows in the program.

Brute-force induction is too slow because the number of candidate programs grows doubly exponentially with nesting depth. `io_synth.pl` cuts the search down in five ways:

| Reduction | What it does |
| --- | --- |
| Structural signals (`signals/2`) | Reads the shapes of the examples first: length kept, output a subsequence or a permutation, a scalar from a list, per-sublist behaviour, a shared output template. Only hypotheses that fit these shapes are tried. |
| Top-down propagation | An outer hypothesis turns the examples into examples for inner predicates, which are solved separately. A map gives pairs of elements, a filter gives kept and dropped elements, and a template gives one problem per hole. One deep search becomes several shallow ones. |
| Observational equivalence | Expressions are built bottom-up by size and run on the examples. An expression whose outputs equal those of an earlier one is dropped. |
| Types | Each component is typed, so an argument of the wrong type is never built. |
| Anti-unification | The least general generalisation of the outputs (Plotkin) is a template, such as `Min-Max`. Each hole in it is solved on its own. |

The hypotheses are tried in order of cost: a constant, one expression, an exact integer polynomial (degree 1 to 3), a projection of the input at a unique address, map, filter, template, then foldr. The polynomial and projection come from the `s2a/4` in mnns (`docs/mnns_s2a_vs_s2a2.md`). Map and filter can also use the whole list as context. For example, "keep x when x =\= min_list(l)" and "x - min_list(l)" are learned this way, and the part that depends only on the list is moved out of the recursion. Every program returned has been run on every example and reproduces it.

**Genetic algorithm.** Some pipelines can't be split top-down, such as filter, then map, then aggregate. For these, a genetic algorithm searches sequences of genes. The genes are list operations, aggregates, `map(E)`, `filter(T)` and scalar expressions, where E and T are the observationally distinct expressions from the enumerator. It uses partial-credit fitness, tournament selection, one-point crossover, and mutation that replaces, inserts or deletes a gene. Individuals that duplicate another's outputs are penalised, which keeps the population diverse. The winning sequence is then shortened and written out as one helper predicate per gene. A seed gives the same run on every SWI-Prolog build, because the module uses its own random number generator.

**Active learning.** `active_synth/6` takes an oracle: the original program, or a network. It works like counter-example-guided synthesis. While the candidate programs disagree, it asks the oracle about the pool input on which they give the most different answers. Once only one candidate's behaviour remains, it checks that candidate against the oracle on the pool and adds the first counter-example.

**Proofs** (`io_proof.pl`). A program found from examples is proved equal to a reference program for every input of the declared types, not only for the inputs tried. `prove_equal/6` pairs off the clauses of the two predicates so that each pair is the same clause up to renaming of variables and order of goals, after these steps. Each step keeps the answers the same:

| Step | What it does |
| --- | --- |
| unfold | A call to a non-recursive predicate with one clause is replaced by its body (Tamaki and Sato). |
| equation | A body equation `X = T` is solved. |
| inline | `V is E`, where V is used only in other arithmetic, is substituted. |
| arithmetic | Expressions are compared as polynomials with integer coefficients, so `2*X`, `X+X` and `X*2` match. `//`, `mod` and `abs` are compared argument by argument; `max` and `min` are commutative. |
| tests | Comparisons are put in a normal form (`P =< 0`, `P =:= 0` or `P =\= 0`, with P primitive), so `X > 1` and `X >= 2` match on integers. |
| integers | `==` and `\==` become `=:=` and `=\=` where the declared types say both sides are integers. |
| residues | Two tests that use only `E mod K` are compared on every residue 0..K-1. |
| flip | `(C -> A ; B)` is `(\+ C -> B ; A)` for a test C. |
| lemma | A call is replaced by a call proved equal to it, at the same argument types. |
| invariant | A call `P(L, M)` made after `max_list(L, M)` may assume that every element of L is at most M (after `min_list`, at least M). `P = Q` is then proved for those inputs only. The tail keeps the invariant, and in a step clause the head element X satisfies `X =< M`, so tests are compared on the integers where it holds. |
| induction | A pair of predicates that both recurse on the tail of the same list argument is proved by induction on that list. |

Each proof lists the steps it used. The prover reports `not_proved` rather than guessing: it refuses `2*X` against `2*X+1`, `msort` against `sort`, `==` on terms of unknown type, and a recursive call that is not on the tail.

**Results** (`results/io_synth.txt`, all from running `io_synth_examples.pl`):

- **Six problems with nested or hierarchical structure, each solved by top-down propagation and proved equal to its reference program.** Each also agrees with its reference on every input of a pool: 1,555 flat lists, or 7,311 nested lists.
  - "Drop the maximum" is learned as "keep x when x < max_list(l)". The reference removes the elements equal to the maximum: `( X == M -> skip ; keep )`. The two are equal only because no element exceeds the maximum. The proof takes that from `max_list/2` as an invariant: under `X =< M`, `X < M` holds exactly when `X =\= M`.
  - "Drop the minimum from each inner list" (the example in the notes) becomes a map over sublists. Its element predicate is a filter whose test, `x =\= min_list(l)`, uses the sublist's own minimum. The minimum is computed once per sublist. The proof is by induction on the outer list, then on each sublist; it reads the reference's `X == M` as `X =:= M` on integers, and flips the if-then-else.
  - The other five are: double each element, increment every element of a list of lists (a map inside a map), subtract the minimum, the minimum and maximum (via the template `A-B`), and keep the even elements.
- **Observational equivalence keeps 217 of 3,125 expressions** over a list, up to size 4. For fold combiners, it keeps 2,869 of 60,493.
- **The genetic algorithm finds "sum of the squares of the even elements"** as filter, then map, then `sum_list`. With seed 1 this takes 26 generations, and the result is proved equal to the reference. Every seed from 1 to 20 finds a three-gene pipeline, in 3 to 103 generations. 14 of the 20 are proved; the other 6 square before filtering, which is equal only because x·x and x have the same parity.
- **Active learning on drop-minimum.** It starts from the single example in the notes, where four programs fit (including "keep x > 2"). It asks one distinguishing question, `[[3]]`, and the answer `[[]]` leaves the right program. That program then agrees with the oracle on all 7,311 pool inputs, and is proved equal to the reference program the oracle runs.
- **From input/output to an algorithm.** With the library aggregate left out, the programs found for sum, length, reverse, sum of squares, maximum and flatten are plain recursive specifications. Each is proved equal to its reference, and `fold.pl` derives a faster program and proves it equal: an accumulator for the first five, and for flatten a fused predicate with no `append`. Reverse goes from four examples to `rev_acc`, using the lemma `app_assoc`, which it proves. All six pass the bounded check, and each derived program has fewer resolution steps or fewer pending goals.
- **The prover refuses** `2*X` against `2*X+1`, and `=\=` against `==` on terms of unknown type. It proves the same pair when the types say both are integers. Under the `max_list` invariant it still refuses `<` against `=<`, and it does not take an upper bound from `min_list`.

**What is still open.** The prover has no algebraic laws over whole lists, such as map and filter commuting or Σ2x = 2Σx, and no facts about library predicates. The library of components is small. Predicates have one input and one output. Distinguishing inputs come from a finite pool, not a solver. Checking which predicate in a hierarchy acts first (an invalid outer container holding valid inner items) is not done. The genetic algorithm searches only straight-line pipelines.

## A dictionary of algorithms (`dictionary/`, `dict.pl`, `harvest.pl`, `dict_gen.pl`)

`io_synth` builds programs from a small fixed set of components. The dictionary adds background knowledge, as Aleph does: algorithms already written in the author's other repositories. Synthesis still takes only input and output (or only code).

**Harvest** (`harvest.pl`). The harvester read 3,095 Prolog files from 146 of the public repositories. It skipped every file that mentions an LLM, an LLM service or a chatbot (58 files), so nothing that calls a model is used. In the rest it kept a predicate only when the predicate, and everything it calls, uses pure built-ins: no input or output, no assert, no shell or network, no call of a variable, and no `random` or clock in arithmetic. That gave 11,601 pure predicates. Each one of arity 1, 2 or 3 was then run on probe inputs of each type. It became an entry for the first type on which it gives a plain-data answer for at least 60% of the inputs, and is not constant or the identity there. Predicates with the same behaviour are kept as one entry (the smallest code). The others are kept as alternatives, which become equality lemmas. The result is **477 entries from 82 repositories** in `dictionary/dictionary.pl`. Each entry records its source repository, file and predicate. Its code is closed: the helpers are renamed `Id__helper`, a test `p(X)` becomes `Id(X, true/false)`, and `p(A, B, C)` becomes `Id(A-B, C)`.

**Generator** (`dict_gen.pl`). This writes `dictionary/generated.pl` and `results/dictionary.txt`. Each new entry is built from existing entries, and is kept only if its behaviour on the probe inputs differs from every entry before it.

| Part | What it does | Result |
| --- | --- | --- |
| Lemma provers | A conjecture is made only when it holds on the probe pool. It is then run on a larger pool, where a counter-example refutes it. If none is found, `io_proof:prove_equal/6` tries to prove it for every input of the declared types; failing that, it is kept as tested. Conjectures: two harvested definitions are equal; `F(F(X)) = F(X)`; `F(F(X)) = X`; `G(F(X)) = F(G(X))`; an invented entry equals an existing one. | 55 proved, 572 tested, 51 refuted. For example, `detlog2_det_sum = pl2js_sum_of` is proved by induction. `detlog2_triangle = algebraplop2_tri` holds on -2..7, but is refuted at 10. |
| Inventors | One scheme over one entry: `map(F)`, `filter(T)`, `count(T)`, `all(T)`, `any(T)`, `per_sublist(F)`, `fold(F)` (a binary operation folded from the first element), `twice(F)` | 347 entries |
| Joiners | Two or three entries: `compose(F, G)` (G after F), `fork(F, G)` (`X -> F(X)-G(X)`), `cond(T, F, G)` | 420 entries. 49 compositions are not built because a lemma (idempotent, involution or commute) makes them redundant. |

**Synthesis from the dictionary** (`dict.pl`). `dict_synth(Name, Examples, Options, Program, Report)` takes positive examples `In-Out` and negative examples `neg(In-Out)`, as Aleph takes E+ and E-. It first tries one entry, then two entries joined, where the first steps are deduplicated by their intermediate values (observational equivalence). Candidates are typed by their inputs and taken smallest first. When nothing fits, it falls back to `io_synth:synth/5`. The program returned is `Name/2` with all the code it needs, and it is run on every example. `dict_synth_code(Code, Name, Options, Program, Report)` takes only code. It runs the code on the pool of its input type, synthesises from those examples, proves the result equal to the code with `io_proof` where it can, and runs the two against each other. Examples (`dict_tests.pl`):

- `[2-4, 3-9, -1-1]` gives `algebraplop2_sq`, harvested from algebraplop2.
- `[[1,2]-9, [3]-9, [2,2]-16]` gives `detlog2_det_sum` then `algebraplop2_sq`.
- Sum of squares, `[[1,2]-5, [3]-9, []-0, [1,1,1]-3]`, gives the invented `map(algebraplop2_sq)` then `detlog2_det_sum`.
- `[3-9, neg(2-4)]`: the negative example rules out the square.
- Code only: a hand-written `total/2` is matched to `detlog2_det_sum` and proved equal by induction on the list.
- "Drop the minimum of each sublist" is not in the dictionary, so `io_synth` finds it.

**What is still open.** The harvest probes only integers, lists of integers and pairs of them, so algorithms over strings, atoms and terms are found only where they also work on those inputs. `io_proof` does not prove the idempotence or involution lemmas, so these are kept as tested. Aleph's background clauses given with the examples (not harvested), and mode declarations, are not taken yet. To re-harvest, clone the repositories and run `swipl harvest.pl -- ../dictionary/dictionary.pl Repo1 Repo2 ...`.

## Web app (`webapp/`)

`webapp/index.html` runs S2A2 in the browser, in SWI-Prolog compiled to WebAssembly. It has a page for each capability: learning an optimisation, specification to algorithm, programs from examples, the dictionary, proofs of equality, and types from proofs. It also shows the MNN speed-up and the committed results. Every page opens with a worked example. See `webapp/README.md` for how to run it.

## Further reading

- [`docs/io_synth_examples.md`](docs/io_synth_examples.md): worked input/output → program examples, the hand-over to `fold.pl`, and how this differs from Popper and Aleph.
- [`docs/scope.md`](docs/scope.md): what is hardwired, and why S2A2 does not find algorithms from first principles.
- [`docs/mnns_s2a_vs_s2a2.md`](docs/mnns_s2a_vs_s2a2.md): the `s2a/4` in mnns compared with S2A2's `io_synth`, run on the same 12 tasks (`docs/compare_mnns_s2a.pl`): mnns solves 4, `io_synth` all 12.

## 200 inputs and outputs (`io/`)

`io/ios.txt` lists 200 inputs and the outputs they give, from real runs of S2A2's predicates: io_synth's programs from input/output examples (run again on new inputs) and its structural signals, io_proof's equality proofs for pairs of list programs, the prover on a program and a changed copy (syntactic, exhaustive or refuted), each family's axioms on its test programs with the prover's verdict, learn/2 and apply_algorithm/5 on before/after pairs, and fold's spec to algorithm with verify/5's verdict. The inputs are made the same way every time (`io/cases.pl`). `swipl io/check_ios.pl` runs them again and fails if any output changed; the "Inputs and outputs" workflow does the same on every push. If a change is meant, run `swipl io/make_ios.pl` and check the diff.

## Files

| File | Contents |
| --- | --- |
| `prolog/s2a2.pl` | representation, operators, features, derivation search, learning, refinement, MNN |
| `prolog/types.pl` | proof/types: type inclusions, same and related types, templates, dimensions, implied guards |
| `prolog/types_tests.pl` | 17 tests for proof/types |
| `prolog/pipeline.pl` | the MNN pipeline: all families to a fixpoint, size-guarded, proved |
| `prolog/pipeline_tests.pl` | 8 tests for the pipeline |
| `prolog/fold.pl` | spec to algorithm: types, unfold/fold/lemma/merge, four eureka strategies, lemma discovery, totality, functionality and answer types, bounded check, strategy learning |
| `prolog/fold_tests.pl` | 34 tests of the side conditions that keep fold sound |
| `prolog/fold_examples.pl` | the lemma database, six derivations, a second mode, strategy learning (writes `results/fold.txt`) |
| `prolog/axioms.pl` | the reference optimisers, written before learning ("optimise the algorithm at the start") |
| `prolog/instances.pl` | 13 families × (2 training + 1 to 5 test) unoptimised programs |
| `prolog/experiment.pl` | learn, apply to tests, compare with the axioms, prove |
| `prolog/speedup.pl` | search nodes with and without the MNN ordering |
| `prolog/prover.pl` | the prover (shared with renn_pipeline) |
| `prolog/s2gn_cover.pl` | the S2GN coverage fix |
| `prolog/io_synth.pl` | nested predicates from input/output: signals, top-down propagation, observational equivalence, types, anti-unification, genetic algorithm, active learning, hand-over to `fold.pl` |
| `prolog/io_proof.pl` | proves a program found from examples equal to a reference program, for every input of the declared types |
| `prolog/io_synth_refs.pl` | the reference programs, written by hand |
| `prolog/io_synth_tests.pl` | 50 tests for `io_synth.pl` and `io_proof.pl` |
| `prolog/harvest.pl` | harvests the non-LLM algorithms of a set of repositories into `dictionary/dictionary.pl` |
| `prolog/dict.pl` | loads and runs the dictionary; synthesis from input/output (positive and negative examples) or from code, with `io_synth` as the fallback |
| `prolog/dict_gen.pl` | lemma provers, inventors and joiners (writes `dictionary/generated.pl` and `results/dictionary.txt`) |
| `prolog/dict_tests.pl` | 13 tests for the dictionary and synthesis from it |
| `prolog/web.pl` | the predicates the web app calls; each takes text and returns S2A2's output as text |
| `prolog/web_tests.pl` | 21 tests of `web.pl` on the web app's own examples |
| `webapp/index.html` | the web app (SWI-Prolog in WebAssembly, in a Web Worker) |
| `prolog/io_synth_examples.pl` | hierarchies from examples with proofs, the reductions measured, the genetic algorithm, active learning, input/output to algorithm, refusals (writes `results/io_synth.txt`) |

## Run

```
cd prolog
swipl -q -g "consult(experiment),main,halt" -t halt          # all families
FAMILIES=pid,plop swipl -q -g "consult(experiment),main,halt" -t halt
swipl -q -g "consult(speedup),main,halt" -t halt
swipl -q -g main -t 'halt(1)' fold_examples.pl                  # spec to algorithm
swipl -q -g main -t 'halt(1)' fold_tests.pl
swipl -q -g main -t 'halt(1)' io_synth_examples.pl              # nested predicates from input/output
swipl -q -g main -t 'halt(1)' io_synth_tests.pl
swipl dict_gen.pl                                               # inventors, joiners, lemma provers
swipl -q -g main -t 'halt(1)' dict_tests.pl                     # synthesis from the dictionary
```

## October 2026 Research

* [algebraplop](https://github.com/luciangreen/algebraplop)
[ann2pl](https://github.com/luciangreen/ann2pl)
[anns2a](https://github.com/luciangreen/anns2a)
[detlog](https://github.com/luciangreen/detlog)
[loop2](https://github.com/luciangreen/loop2)
[mnns](https://github.com/luciangreen/mnns)
[Philosophy](https://github.com/luciangreen/Philosophy)
[piglog2](https://github.com/luciangreen/piglog2)
[pl2ann](https://github.com/luciangreen/pl2ann)
[plop](https://github.com/luciangreen/plop)
[Prolog_Inductive_Debugger](https://github.com/luciangreen/Prolog_Inductive_Debugger)
[renn-inverse](https://github.com/luciangreen/renn-inverse)
[renn](https://github.com/luciangreen/renn)
[s2a2](https://github.com/luciangreen/s2a2)
[Starlog](https://github.com/luciangreen/Starlog)


Requires SWI-Prolog 9 or later.
