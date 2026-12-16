# exponentialcms_client (Elixir and Erlang)

The Elixir client of the [Exponential](https://github.com/se7enxweb/exponential) content REST API
(`/api/content/v1`), generated from the kernel's headless contract: the OpenAPI 3.1 document every installation serves
at `/api/openapi.json` and the kernel keeps as `share/api/exponential-core.openapi.json` (copied to `schema/`, with
its source commit and schema hash in `schema/SOURCE.json`).

On [Req](https://hexdocs.pm/req) (Finch underneath, pooled connections); a struct for every schema;
`{:ok, value} | {:error, %ExponentialCMS.Error{}}` everywhere, with the RFC 9457 problem details of the API;
ETags for conditional requests; Telemetry events for every request; and the module `exponentialcms` for Erlang.

Nothing in `lib/exponential_cms/models.ex`, `lib/exponential_cms/api.ex` and `lib/exponentialcms.ex` is written by
hand: `scripts/generate.sh` generates them from the contract, and CI fails when the committed code differs from what
the contract generates. The Contract workflow takes the kernel's current contract every day, validates it as OpenAPI
3.1, regenerates the client and opens a pull request.

## Install

```elixir
def deps do
  [
    {:exponentialcms_client, "~> 0.0.1"}
  ]
end
```

Elixir 1.15 or later on Erlang/OTP 26 or later. CI tests Elixir 1.15 to 1.20 on OTP 26 to 28.

## Use

```elixir
client =
  ExponentialCMS.new("https://www.example.com/api/content/v1",
    language: "eng-GB",
    token: System.get_env("EXPONENTIAL_API_KEY")
  )

{:ok, page} = ExponentialCMS.API.list_children(client, 2, limit: 10, sort: :published)

for item <- page.items do
  IO.puts("#{item.id} #{item.name} (#{item.class_identifier})")

  case ExponentialCMS.field(item, "image", ExponentialCMS.Models.Image) do
    {:ok, %ExponentialCMS.Models.Image{url: url}} -> IO.puts("  image #{url}")
    _none -> :ok
  end
end

case ExponentialCMS.API.get_content(client, 57) do
  {:ok, content} -> IO.puts(content.name)
  {:error, %ExponentialCMS.Error{} = error} ->
    if ExponentialCMS.Error.not_found?(error), do: IO.puts("not there, or not readable"), else: raise(error)
end
```

- Every operation of the contract is a function of `ExponentialCMS.API`: the client, the required parameters, and
  a keyword list of the optional ones (`:limit`, `:cursor`, `:sort`, `:order`, `:lang`, `:image_aliases`,
  `:if_none_match` ...). Enum parameters take atoms (`sort: :published`) or the value as the API writes it.
- The `_with_meta` variant of each function gives `%ExponentialCMS.Response{value: value, meta: meta}`; `meta` has
  `etag`, `schema` (`X-Exponential-Schema`), `cache_tags`, `request_id`, `rate_limit_remaining` and every header.
- The client keeps the base URL, the language and image aliases every request reads unless it sets its own, the
  bearer token (a personal API key `expk_...` or an OAuth2 access token; without one the requests run as the
  anonymous user; `inspect/1` never shows it), the user agent, the timeout (30 seconds) and more `Req` options.
- An error is `%ExponentialCMS.Error{reason: reason}`: `:api` with its `problem` (`code`, `title`, `detail`,
  `request_id`) and `retry_after`, `:not_modified` (304), `:status`, `:decode`, `:transport` or
  `:invalid_argument`. `not_found?/1`, `rate_limited?/1` and `not_modified?/1` answer the usual questions. It is an
  exception too.
- The fields of a content are its JSON values keyed by the attribute identifier; `ExponentialCMS.field/3` reads one
  as a type of the contract (`ExponentialCMS.Models.Image`, `ExponentialCMS.Models.RichText`,
  `{:list, ExponentialCMS.Models.ContentReference}` ...).
- Dates and times are `DateTime`s; enum values the client knows are atoms, and a value a newer installation sends
  stays a string.

### ETags

```elixir
{:ok, %ExponentialCMS.Response{value: content, meta: meta}} =
  ExponentialCMS.API.get_content_with_meta(client, 57)

case ExponentialCMS.API.get_content(client, 57, if_none_match: meta.etag) do
  {:ok, fresh} -> fresh
  {:error, %ExponentialCMS.Error{reason: :not_modified}} -> content
end
```

### Telemetry

Every request is a `:telemetry.span/3` named `[:exponentialcms, :request]`: `[:exponentialcms, :request, :start]`,
`:stop` and `:exception`, with the metadata `operation` (`"getContent"`), `method`, `url` and `client`, and on
`:stop` the `result` (`:ok` or `:error`), the `status` and, for an error, the `reason` and the `error`.

```elixir
:telemetry.attach("log-exponential", [:exponentialcms, :request, :stop], fn _event, %{duration: d}, meta, _ ->
  ms = System.convert_time_unit(d, :native, :millisecond)
  Logger.info("#{meta.operation} #{meta.status} in #{ms} ms")
end, nil)
```

### Tests of your own

`Req.Test` stubs the API without a server:

```elixir
client = ExponentialCMS.new("https://www.example.com/api/content/v1", req_options: [plug: {Req.Test, MyApp.CMS}])
Req.Test.stub(MyApp.CMS, &Req.Test.json(&1, %{"id" => 57, "name" => "About us"}))
```

The example lists the content below a location, page by page:

```sh
mix run examples/children.exs https://www.example.com/api/content/v1 2 eng-GB
```

Every answer carries the server's schema hash; `ExponentialCMS.Meta.schema_matches?/1` compares it with
`ExponentialCMS.schema_hash/0`, the hash this client was generated from, to know when the client should be
regenerated.

The documentation is on [HexDocs](https://hexdocs.pm/exponentialcms_client).

## Erlang

The module `exponentialcms` has every operation with Erlang terms: options as a map or a proplist, text as binaries
(charlists are taken too), and values as plain maps with atom keys.

In a rebar3 project, with the [rebar_mix](https://github.com/Supersonic/rebar_mix) plugin to build the Elixir
package (rebar.config):

```erlang
{plugins, [rebar_mix]}.
{provider_hooks, [{post, [{compile, {mix, consolidate_protocols}}]}]}.
{deps, [{exponentialcms_client, "0.0.1"}]}.
```

Add `exponentialcms_client` to the `applications` of your `.app.src`, then:

```erlang
{ok, Client} = exponentialcms:new(<<"https://www.example.com/api/content/v1">>, #{language => <<"eng-GB">>}),
{ok, Page, #{etag := ETag}} = exponentialcms:list_children_with_meta(Client, 2, #{limit => 10, sort => published}),
[io:format("~ts~n", [maps:get(name, Item)]) || Item <- maps:get(items, Page)],
case exponentialcms:get_content(Client, 57, #{if_none_match => ETag}) of
    {ok, Content} -> Content;
    {error, #{reason := not_modified}} -> unchanged;
    {error, #{reason := api, problem := #{code := not_found}}} -> not_found
end.
```

`examples/erlang/exponentialcms_example.erl` is a complete module; CI runs it from `erl`.

## Your own classes

This client covers the kernel's core contract: the operations and value types every installation has. A class's
content comes as `ExponentialCMS.Models.ContentBase` with its fields as JSON values. For structs of your site's own
classes, point the generator at its document: `scripts/generate.sh` with `schema/exponential-core.openapi.json`
replaced by `https://www.example.com/api/openapi.json`.

## Other clients

The same contract, generated for other platforms. The contract itself is described in the
[headless guides](https://github.com/se7enxweb/exponential/tree/main/doc/eng-us/headless) and on
[eZpedia](https://ezpedia.exponential.earth/en/exp/headless).

- Go: [github.com/se7enxweb/exponentialcms-client-go](https://pkg.go.dev/github.com/se7enxweb/exponentialcms-client-go)
- TypeScript: [@exponentialcms/client-typescript](https://www.npmjs.com/package/@exponentialcms/client-typescript) on npm
- Python: [exponentialcms-client](https://pypi.org/project/exponentialcms-client/) on PyPI
- Rust: [exponentialcms-client](https://crates.io/crates/exponentialcms-client) on crates.io
- Ruby: [exponentialcms-client](https://rubygems.org/gems/exponentialcms-client) on RubyGems
- Lua: [exponentialcms-client-lua](https://github.com/se7enxweb/exponentialcms-client-lua), for OpenResty, plain Lua and Neovim
- Dart and Flutter: [exponentialcms_client](https://pub.dev/packages/exponentialcms_client) on pub.dev
- PHP: [se7enxweb/exponentialcms-client-php](https://packagist.org/packages/se7enxweb/exponentialcms-client-php) on Packagist
- Swift and Objective-C: [exponentialcms-client-swift](https://swiftpackageindex.com/se7enxweb/exponentialcms-client-swift) for Swift Package Manager
- C++/Qt (KDE): [exponentialcms-client-qt](https://github.com/se7enxweb/exponentialcms-client-qt)
- Vala/GObject (GNOME): [exponentialcms-client-vala](https://github.com/se7enxweb/exponentialcms-client-vala)
- Haiku: [exponentialcms-client-haiku](https://github.com/se7enxweb/exponentialcms-client-haiku), native C++ on the Network Kit
- Amiga: [exponentialcms-client-amiga](https://github.com/se7enxweb/exponentialcms-client-amiga), AmigaOS 3.x, 4.x and MorphOS

## Versions

The first version is 0.0.1 (`@version` in `mix.exs`). A version is a tag `v<version>` on `main`; a published version
is never changed or replaced. The supported Elixir (1.15) and Erlang/OTP (26) only move up in a new version.

## Licensing

MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later, at your choice. See
[LICENSING.md](https://github.com/se7enxweb/exponentialcms-client-elixir/blob/main/LICENSING.md).
