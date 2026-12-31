/*  pipeline.pl -- the MNN pipeline: every family's rule list, run together to a fixpoint.

    pipeline(+P0, +Targets, -P, -Log) applies the families' reference algorithms
    (axioms.pl) to P0 in turn, again and again, until a whole pass changes nothing.
    A family's result is kept only if it lowers the estimated size of the program's
    ground network, or keeps the size and has fewer literals. So:
      - the order of the families does not decide the result where the rules commute
        (types then Piglog2 and Piglog2 then types both reach the same program);
      - rules that undo each other cannot loop (Starlog's unfold would inline the
        predicates Piglog2 extracts; a program already seen is never accepted again);
      - a proved rewrite that would enlarge the network is not taken.
    The estimate is the typed grounding size: each rule counts the product, over its
    body variables, of the number of values its slots hold in the program's least model.
    This is what pl2ann's typed conversion grounds, so a lower estimate means a smaller
    typed network. The final program is checked against P0 with the same proof as the
    experiment (syntactic, or every subset of the facts).

    Log is a list of step(Family, CostBefore, CostAfter). (In passes/pass, the argument
    named Sizes carries the keep list.) */
:- use_module(s2a2).
:- use_module(axioms).
:- use_module(prover).
:- ensure_loaded(experiment).

pipeline_families([proof_types, dup_clause, dup_literal, subsumed_clause, implied_clause, pid,
                   detlog, algebraplop, loop2, starlog, plop, piglog2]).

pipeline(P0, Targets, P, Log) :- pipeline(P0, Targets, P, Log, _).
pipeline(P0, Targets, P, Log, Proof) :- pipeline(P0, Targets, [], P, Log, Proof).
% Options: keep(Families) takes those families' rewrites whenever they change the program,
% whatever the size estimate says (Piglog2's extraction pays in parallel time, not size).
pipeline(P0, Targets, Options, P, Log, Proof) :-
    pipeline_families(Fs),
    ( memberchk(keep(Keep), Options) -> true ; Keep = [] ),
    cost(P0, _, C0),
    passes(Fs, P0, C0, Targets, Keep, [P0], P, Log),
    proof(P0, P, Targets, Proof).

passes(Fs, P0, C0, Targets, Sizes, Seen, P, Log) :-
    pass(Fs, P0, C0, Targets, Sizes, Seen, P1, C1, Seen1, Log1),
    (   Log1 == [] -> P = P0, Log = []
    ;   passes(Fs, P1, C1, Targets, Sizes, Seen1, P, Log2), append(Log1, Log2, Log)
    ).

pass([], P, C, _, _, Seen, P, C, Seen, []).
pass([F|Fs], P0, C0, Targets, Sizes, Seen0, P, C, Seen, Log) :-
    axioms(F, Ax),
    (   catch(apply_algorithm(Ax, P0, Targets, P1, [_|_]), _, fail),
        \+ ( member(S, Seen0), preds_of(S, Fx), same_program(S, P1, Fx) ),
        cost(P1, _, C1), ( memberchk(F, Sizes) -> true ; better(C1, P1, C0, P0) )
    ->  Log = [step(F, C0, C1)|Log1], pass(Fs, P1, C1, Targets, Sizes, [P1|Seen0], P, C, Seen, Log1)
    ;   pass(Fs, P0, C0, Targets, Sizes, Seen0, P, C, Seen, Log)
    ).

better(C1, _, C0, _) :- C1 < C0, !.
better(C1, P1, C0, P0) :- C1 =:= C0, literals(P1, L1), literals(P0, L0), L1 < L0.

literals(prog(_, Rs), N) :- foldl([_-B, A0, A]>>(length(B, L), A is A0 + L + 1), Rs, 0, N).

% ---------------------------------------------------------------- the size estimate
% The estimate follows pl2ann's typed grounding: a rule has one ground instance for each
% way of giving its variables values of their types, and each instance is one unit with
% an edge for each body literal and one to the head. So
%     cost = sum over rules of  instances x (body literals + 1).
% A variable's type size is the smallest slot type it occupies. A slot of an input
% predicate holds the values its facts hold there; a slot of a derived predicate holds
% what its rules can put there, found by iterating to a fixpoint. Types are computed for
% each candidate program from its own rules, so a predicate a rewrite introduces (inv_1)
% gets slot types like any other.
cost(P, _, Cost) :-
    program_slots(P, Slots),
    P = prog(_, Rs), rules_cost(Rs, Slots, 0, Cost).

rules_cost([], _, C, C).
rules_cost([R|Rs], Slots, C0, C) :- rule_cost(R, Slots, RC), C1 is C0 + RC, rules_cost(Rs, Slots, C1, C).

rule_cost(H-B, Slots, C) :-
    term_variables(H-B, Vs), vars_cost(Vs, H, B, Slots, 1, N),
    length(B, L), C is N * (L + 1).
vars_cost([], _, _, _, C, C).
vars_cost([V|Vs], H, B, Slots, C0, C) :- var_size(V, H, B, Slots, S), C1 is C0 * S, vars_cost(Vs, H, B, Slots, C1, C).

% a variable's size: its smallest body slot; a head-only variable takes its head slot;
% a variable bound by is/2 or used only in a forall/2 guard is determined: size 1
var_size(V, H, B, Slots, S) :-
    (   slot_sizes_of(V, B, Slots, Ss), Ss \== [] -> min_list(Ss, S)
    ;   slot_sizes_of(V, [H], Slots, Ss), Ss \== [] -> min_list(Ss, S)
    ;   S = 1 ).
slot_sizes_of(V, Gs, Slots, Ss) :-
    findall(Sz, ( member(G, Gs), callable(G), \+ s2a2:builtin(G), G \= (\+ _), functor(G, N, A),
                  arg(I, G, X), X == V, memberchk(N/A/I-Sz, Slots) ), Ss).

program_slots(prog(Fs, Rs), Slots) :-
    findall(N/A/I-X, ( member(F, Fs), functor(F, N, A), arg(I, F, X) ), V0), sort(V0, V1),
    findall(K, member(K-_, V1), Ks), msort(Ks, Ks1), clumped(Ks1, Edb),
    derive_slots(Rs, Edb, 0, Slots).

% a derived slot's size: the largest size its rules give the head argument there
% (a constant in the head gives 1), added to any facts of that predicate
derive_slots(Rs, S0, N, S) :-
    findall(K-Sz, ( member(H-B, Rs), functor(H, Nm, A), between(1, A, I), K = Nm/A/I,
                    arg(I, H, X), ( var(X) -> var_size_body(X, B, S0, Sz) ; Sz = 1 ) ), New),
    merge_slots(New, S0, S1),
    (   ( S1 == S0 ; N >= 10 ) -> S = S1 ; N1 is N + 1, derive_slots(Rs, S1, N1, S) ).
var_size_body(X, B, Slots, S) :- slot_sizes_of(X, B, Slots, Ss), ( Ss == [] -> S = 1 ; min_list(Ss, S) ).
merge_slots(New, S0, S) :-
    findall(K, ( member(K-_, New) ; member(K-_, S0) ), Ks0), sort(Ks0, Ks),
    findall(K-M, ( member(K, Ks), findall(Z, ( member(K-Z, New) ; member(K-Z, S0) ), Zs), max_list(Zs, M) ), S).
