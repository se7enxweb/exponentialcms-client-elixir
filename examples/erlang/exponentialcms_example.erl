%% The client from Erlang: the module exponentialcms of the Hex package exponentialcms_client.
%%
%% In a rebar3 project (rebar.config):
%%
%%   {plugins, [rebar_mix]}.
%%   {provider_hooks, [{post, [{compile, {mix, consolidate_protocols}}]}]}.
%%   {deps, [{exponentialcms_client, "0.0.1"}]}.
%%
%% and exponentialcms_client in the applications of your .app.src. Then:
%%
%%   exponentialcms_example:children(<<"https://www.example.com/api/content/v1">>, 2).
-module(exponentialcms_example).

-export([children/2, smoke/0]).

%% Prints the content below a location.
children(BaseUrl, LocationId) ->
    {ok, _} = application:ensure_all_started(exponentialcms_client),
    {ok, Client} = exponentialcms:new(BaseUrl, #{language => <<"eng-GB">>}),
    case exponentialcms:list_children_with_meta(Client, LocationId, #{limit => 25, sort => published}) of
        {ok, #{items := Items, total := Total}, #{etag := ETag}} ->
            [io:format("~p\t~ts~n", [maps:get(id, Item), maps:get(name, Item)]) || Item <- Items],
            io:format("~p in all (ETag ~ts)~n", [Total, ETag]);
        {error, #{reason := not_modified}} ->
            unchanged;
        {error, #{reason := Reason, status := Status}} ->
            io:format("failed: ~p ~p~n", [Reason, Status])
    end.

%% What CI runs from plain Erlang: no server needed.
smoke() ->
    {ok, _} = application:ensure_all_started(exponentialcms_client),
    {ok, Client} = exponentialcms:new(<<"http://127.0.0.1:9/api/content/v1">>, #{timeout => 2000}),
    {error, #{reason := transport, operation := <<"getVersion">>}} = exponentialcms:get_version(Client),
    {error, #{reason := invalid_argument}} = exponentialcms:get_content(Client, <<"not a number">>),
    {error, #{reason := invalid_argument}} = exponentialcms:new(<<"not a url">>),
    true = is_binary('Elixir.ExponentialCMS':schema_hash()),
    io:format("PASS the Erlang facade from Erlang~n").
