/*  pipeline_tests.pl -- swipl -g run_tests -t halt pipeline_tests.pl */
:- ensure_loaded(pipeline).
:- use_module(instances).
:- use_module(library(plunit)).

guarded([parent(ann,bob), parent(bob,cy), parent(cy,dee), likes(ann,tea), likes(bob,jam), food(tea),
   (person(X) :- parent(X,_)), (person(Y) :- parent(_,Y)),
   (ok(A) :- person(A), parent(A,B), parent(B,_C), likes(A,W), food(W))]).

run(Cs, T, Out, Log, Proof) :- program_from_clauses(Cs, P0), pipeline(P0, T, P, Log, Proof), program_to_clauses(P, Out).
rule_of(Out, H, B) :- member((H :- B), Out).
proved(proved(_)).
has(F, B) :- sub_term(S, B), compound(S), functor(S, F, _), !.
once_run(Cs, T, Out, Log, Proof) :- once(run(Cs, T, Out, Log, Proof)).

:- begin_tests(pipeline, [setup(true)]).

% with slot types from the facts, extraction would enlarge this network (pl2ann: 46 to 66
% neurons), so by default the pipeline prunes the guard and stops
test(types_without_extract_by_default, [nondet]) :-
    guarded(Cs), run(Cs, [ok/1], Out, Log, Proof), proved(Proof),
    findall(F, member(step(F, _, _), Log), Fs),
    memberchk(proof_types, Fs), \+ memberchk(piglog2, Fs),
    rule_of(Out, ok(_), B), \+ has(person, B).

test(types_then_extract_when_kept, [nondet]) :-
    guarded(Cs), program_from_clauses(Cs, P0),
    pipeline(P0, [ok/1], [keep([piglog2])], P, Log, Proof), proved(Proof),
    findall(F, member(step(F, _, _), Log), Fs), memberchk(proof_types, Fs), memberchk(piglog2, Fs),
    program_to_clauses(P, Out), rule_of(Out, ok(_), B), \+ has(person, B), has(inv_1, B).

test(order_does_not_matter, [nondet]) :-
    guarded(Cs), program_from_clauses(Cs, P0),
    pipeline(P0, [ok/1], [keep([piglog2])], P1, _, _),
    % Piglog2 first, then the whole pipeline: the same program
    axioms(piglog2, Ax), apply_algorithm(Ax, P0, [ok/1], Q0, _), pipeline(Q0, [ok/1], [keep([piglog2])], P2, _, _),
    preds_of(P0, Fx), same_program(P1, P2, Fx).

test(starlog_nesting_taken_when_typed_network_shrinks, [nondet]) :-
    once(inst(starlog, train, chain3, Cs, T)), run(Cs, T, Out, _, Proof), proved(Proof),
    \+ rule_of(Out, t1(_, _), _).

% the merged rule has fewer units but more edges than the helpers it replaces (pl2ann,
% typed: 233 to 170 neurons, 281 to 416 edges), so it is taken only when kept
test(plop_not_taken_by_size, [nondet]) :-
    once(inst(plop, train, report, Cs, T)), run(Cs, T, Out, Log, _),
    \+ member(step(plop, _, _), Log), rule_of(Out, exp(_, _), _).

test(plop_merges_and_deletes_when_kept, [nondet]) :-
    once(inst(plop, train, report, Cs, T)), program_from_clauses(Cs, P0),
    pipeline(P0, T, [keep([plop])], P, _, Proof), proved(Proof), program_to_clauses(P, Out),
    rule_of(Out, report(_, _), B), findall(S, (sub_term(S, B), compound(S), functor(S, sub, 2)), [_]),
    \+ rule_of(Out, exp(_, _), _).

test(algebraplop_closed_form_proved_with_gaps, [nondet]) :-
    once(inst(algebraplop, test, base3_step5, Cs, T)), run(Cs, T, Out, _, proved(all_subsets_of_the_facts(_))),
    rule_of(Out, t(_, _), B), has(forall, B).

test(no_change_when_nothing_applies, [nondet]) :-
    Cs = [edge(a,b), (reach(X,Y) :- edge(X,Y))], run(Cs, [reach/2], _, [], _).

:- end_tests(pipeline).
