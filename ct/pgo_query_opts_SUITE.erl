-module(pgo_query_opts_SUITE).

-compile(export_all).

-include_lib("common_test/include/ct.hrl").
-include_lib("stdlib/include/assert.hrl").

all() ->
    [default_rows_as_maps, without_table_row_types].

init_per_suite(Config) ->
    application:ensure_all_started(pgo),

    {ok, _} = pgo_sup:start_child(default, #{database => "test",
                                             user => "test",
                                             password => "password",
                                             pool_size => 1,
                                             decode_opts => [return_rows_as_maps]}),

    Config.

end_per_suite(_Config) ->
    pgo:query("drop table tmp"),
    pgo:query("drop table tmp_b"),
    pgo:query("drop table foo"),
    pgo:query("drop table types"),

    application:stop(pgo),

    pgo_test_utils:clear_types(default),

    ok.

default_rows_as_maps(_Config) ->
    ?assertMatch(#{command := create},
                 pgo:query("create temporary table foo_1 (id integer primary key, some_text text)")),
    ?assertMatch(#{command := insert},
                 pgo:query("insert into foo_1 (id, some_text) values (1, 'hello')")),

    ?assertMatch(#{command := select,rows := [#{<<"id">> := 1,<<"some_text">> := <<"hello">>}]},
                 pgo:query("select * from foo_1")),

    ?assertMatch(#{command := select,rows := [#{id := 1, some_text := <<"hello">>}]},
                 pgo:query("select * from foo_1", [], #{decode_opts => [column_name_as_atom]})).

%% The types of table rows are left out if the application says so, and the types
%% that it made itself are not.
without_table_row_types(_Config) ->
    pgo:query("drop table if exists rows_1"),
    pgo:query("drop type if exists pair_1"),
    #{command := create} = pgo:query("create table rows_1 (id integer, some_text text)"),
    #{command := create} = pgo:query("create type pair_1 as (id integer, some_text text)"),
    Loaded = fun(Name) ->
                     {ok, _} = pgo_sup:start_child(Name, #{database => "test",
                                                           user => "test",
                                                           password => "password",
                                                           pool_size => 1}),
                     #{rows := [{1}]} = pgo:query("select 1::int4", [], #{pool => Name}),
                     #{rows := [{{1, <<"2">>}}]} =
                         pgo:query("select (1, '2')::pair_1", [], #{pool => Name}),
                     [element(6, Type) || {{Pool, _}, Type} <- ets:tab2list(pg_types_table), Pool =:= Name]
             end,
    With = Loaded(with_row_types),
    ?assert(lists:member(<<"rows_1">>, With)),
    ?assert(lists:member(<<"_rows_1">>, With)),
    ?assert(lists:member(<<"pg_class">>, With)),

    application:set_env(pgo, table_row_types, false),
    Without = try Loaded(without_row_types)
              after application:unset_env(pgo, table_row_types)
              end,
    [?assertNot(lists:member(Name, Without))
     || Name <- [<<"rows_1">>, <<"_rows_1">>, <<"pg_class">>, <<"_pg_class">>]],
    [?assert(lists:member(Name, Without))
     || Name <- [<<"pair_1">>, <<"_pair_1">>, <<"int4">>, <<"_text">>]],
    ok.
