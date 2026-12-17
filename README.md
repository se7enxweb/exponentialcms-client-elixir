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

- **TypeScript**: typed client for browsers, Node.js and edge runtimes. `npm install @exponentialcms/client-typescript` from [npm](https://www.npmjs.com/package/@exponentialcms/client-typescript), source [exponentialcms-client-typescript](https://github.com/se7enxweb/exponentialcms-client-typescript).
- **Dart and Flutter**: client for Dart and Flutter apps on every Flutter platform. `dart pub add exponentialcms_client` from [pub.dev](https://pub.dev/packages/exponentialcms_client), source [exponentialcms-client-dart](https://github.com/se7enxweb/exponentialcms-client-dart).
- **PHP**: client for PHP applications. `composer require se7enxweb/exponentialcms-client-php` from [Packagist](https://packagist.org/packages/se7enxweb/exponentialcms-client-php), source [exponentialcms-client-php](https://github.com/se7enxweb/exponentialcms-client-php).
- **Python**: client for Python, also from PyQt and PyGObject applications. `pip install exponentialcms-client` from [PyPI](https://pypi.org/project/exponentialcms-client/), source [exponentialcms-client-python](https://github.com/se7enxweb/exponentialcms-client-python).
- **Swift and Objective-C**: Swift package for Linux and Apple platforms, with an Objective-C bridge and SwiftUI examples. `.package(url: "https://github.com/se7enxweb/exponentialcms-client-swift.git", from: "0.0.2")` from [Swift Package Index](https://swiftpackageindex.com/se7enxweb/exponentialcms-client-swift), source [exponentialcms-client-swift](https://github.com/se7enxweb/exponentialcms-client-swift).
- **.NET (C#)**: client for .NET 8 and .NET Standard 2.0 (.NET Framework 4.6.2+, Unity, MAUI). `dotnet add package ExponentialCMS.Client` from [NuGet](https://www.nuget.org/packages/ExponentialCMS.Client), source [exponentialcms-client-dotnet](https://github.com/se7enxweb/exponentialcms-client-dotnet).
- **PowerShell**: module on the .NET client for Windows PowerShell 5.1 and PowerShell 7. `Install-Module ExponentialCMS` from [PowerShell Gallery](https://www.powershellgallery.com/packages/ExponentialCMS), source [exponentialcms-powershell](https://github.com/se7enxweb/exponentialcms-powershell).
- **Rust**: async client on reqwest and Tokio, with an optional blocking feature ([docs.rs](https://docs.rs/exponentialcms-client/0.0.1/exponentialcms_client/)). `cargo add exponentialcms-client` from [crates.io](https://crates.io/crates/exponentialcms-client), source [exponentialcms-client-rust](https://github.com/se7enxweb/exponentialcms-client-rust).
- **Go**: client on the standard library's net/http. `go get github.com/se7enxweb/exponentialcms-client-go@v0.0.1` from [pkg.go.dev](https://pkg.go.dev/github.com/se7enxweb/exponentialcms-client-go), source [exponentialcms-client-go](https://github.com/se7enxweb/exponentialcms-client-go).
- **Zig**: native client on std.http.Client and std.json for Zig 0.17 and 0.16. `zig fetch --save git+https://github.com/se7enxweb/exponentialcms-client-zig#v0.0.1` from [GitHub releases](https://github.com/se7enxweb/exponentialcms-client-zig/releases), source [exponentialcms-client-zig](https://github.com/se7enxweb/exponentialcms-client-zig).
- **WebAssembly (WASI)**: WASI 0.2 component built from the Rust client on wasi-http, for wasmtime, jco (Node.js and browsers), Spin and wasmCloud. `wkg oci pull ghcr.io/se7enxweb/exponentialcms-client-wasm:0.0.1` from [GitHub Container Registry](https://github.com/se7enxweb/exponentialcms-client-wasm/pkgs/container/exponentialcms-client-wasm), source [exponentialcms-client-wasm](https://github.com/se7enxweb/exponentialcms-client-wasm).
- **Kotlin and Java**: client for Android (API 24+) and the JVM (11+). `implementation("earth.exponential:exponentialcms-client:0.0.1")` from [Maven Central](https://central.sonatype.com/artifact/earth.exponential/exponentialcms-client), source [exponentialcms-client-kotlin](https://github.com/se7enxweb/exponentialcms-client-kotlin).
- **Java**: pure Java client for Java 11+ on java.net.http and Jackson, synchronous and CompletableFuture, with a JPMS module. `implementation("earth.exponential:exponentialcms-client-java:0.0.1")` from [Maven Central](https://central.sonatype.com/artifact/earth.exponential/exponentialcms-client-java), source [exponentialcms-client-java](https://github.com/se7enxweb/exponentialcms-client-java).
- **Ruby**: client for Ruby 3.1+ on Faraday 2. `gem install exponentialcms-client` from [RubyGems](https://rubygems.org/gems/exponentialcms-client), source [exponentialcms-client-ruby](https://github.com/se7enxweb/exponentialcms-client-ruby).
- **Elixir and Erlang** (this repo): client on Req and Finch with Telemetry events, and the module exponentialcms for Erlang and rebar3. `{:exponentialcms_client, "~> 0.0.1"}` from [Hex](https://hex.pm/packages/exponentialcms_client), source [exponentialcms-client-elixir](https://github.com/se7enxweb/exponentialcms-client-elixir).
- **Lua**: client for Lua 5.1 to 5.4 and LuaJIT, on OpenResty (lua-resty-http), LuaSocket and Neovim. From [GitHub releases](https://github.com/se7enxweb/exponentialcms-client-lua/releases), source [exponentialcms-client-lua](https://github.com/se7enxweb/exponentialcms-client-lua).
- **Perl**: CPAN distribution for Perl 5.16 and later, on HTTP::Tiny, LWP or Mojo::UserAgent. From [GitHub releases](https://github.com/se7enxweb/exponentialcms-client-perl/releases), source [exponentialcms-client-perl](https://github.com/se7enxweb/exponentialcms-client-perl).
- **Tcl**: package for Tcl 8.6 and 9, on the http and tls packages. From [GitHub releases](https://github.com/se7enxweb/exponentialcms-client-tcl/releases), source [exponentialcms-client-tcl](https://github.com/se7enxweb/exponentialcms-client-tcl).
- **R**: R package on httr2, with content lists as data frames (tibbles when installed). From [GitHub releases](https://github.com/se7enxweb/exponentialcms-client-r/releases), source [exponentialcms-client-r](https://github.com/se7enxweb/exponentialcms-client-r).
- **Julia**: Julia package ExponentialCMS on HTTP.jl and JSON3, with typed results. From [GitHub releases](https://github.com/se7enxweb/exponentialcms-client-julia/releases), source [exponentialcms-client-julia](https://github.com/se7enxweb/exponentialcms-client-julia).
- **D**: DUB package on Phobos (std.net.curl, std.json) for DMD and LDC on Linux, macOS and Windows. From [GitHub releases](https://github.com/se7enxweb/exponentialcms-client-d/releases), source [exponentialcms-client-d](https://github.com/se7enxweb/exponentialcms-client-d).
- **C++/Qt**: library for KDE and other Qt 5 and Qt 6 applications, built with CMake. From [GitHub releases](https://exponential.gateway.scarf.sh/exponentialcms-client-qt/releases), source [exponentialcms-client-qt](https://github.com/se7enxweb/exponentialcms-client-qt).
- **Vala/GObject**: library for GNOME applications, built with Meson. From [GitHub releases](https://exponential.gateway.scarf.sh/exponentialcms-client-vala/releases), source [exponentialcms-client-vala](https://github.com/se7enxweb/exponentialcms-client-vala).
- **Haiku**: native C++ on the Network Kit, with a HaikuPorts recipe. From [GitHub releases](https://exponential.gateway.scarf.sh/exponentialcms-client-haiku/releases), source [exponentialcms-client-haiku](https://github.com/se7enxweb/exponentialcms-client-haiku).
- **Amiga**: C89 library for AmigaOS 3.x with HTTPS through AmiSSL, also AmigaOS 4.x and MorphOS, as LHA archives. From [GitHub releases](https://exponential.gateway.scarf.sh/exponentialcms-client-amiga/releases), source [exponentialcms-client-amiga](https://github.com/se7enxweb/exponentialcms-client-amiga).
- **C++/WinRT**: header-only client for Windows 10 1809+ desktop and packaged apps, with a vcpkg port. From [GitHub releases](https://exponential.gateway.scarf.sh/exponentialcms-client-cppwinrt/releases), source [exponentialcms-client-cppwinrt](https://github.com/se7enxweb/exponentialcms-client-cppwinrt).
- **C++**: standard C++17 library on libcurl and nlohmann/json for Linux, macOS and Windows, with a CMake package, pkg-config, a vcpkg port and a Conan recipe. From [GitHub releases](https://exponential.gateway.scarf.sh/exponentialcms-client-cpp/releases), source [exponentialcms-client-cpp](https://github.com/se7enxweb/exponentialcms-client-cpp).
- **C for Windows**: WinHTTP client from Windows 7 SP1 to 11, with a legacy build for Windows 2000 to Vista. From [GitHub releases](https://exponential.gateway.scarf.sh/exponentialcms-client-win32/releases), source [exponentialcms-client-win32](https://github.com/se7enxweb/exponentialcms-client-win32).
- **C for DOS**: client for 32-bit DOS with DJGPP and Watt-32, TLS through Mbed TLS. From [GitHub releases](https://exponential.gateway.scarf.sh/exponentialcms-client-dos/releases), source [exponentialcms-client-dos](https://github.com/se7enxweb/exponentialcms-client-dos).
- **C for POSIX and embedded systems**: libexponentialcms for Linux, the BSDs, macOS and illumos (libcurl or Mbed TLS) and for ESP-IDF, Zephyr and FreeRTOS with lwIP, with expcat and the curses reader expread; the canonical copy of the shared C core. From [GitHub releases](https://exponential.gateway.scarf.sh/exponentialcms-client-c/releases), source [exponentialcms-client-c](https://github.com/se7enxweb/exponentialcms-client-c).
- **COBOL**: batch programs on fixed-length records generated from the contract: GnuCOBOL 3.x on libexponentialcms (Linux, the BSDs, macOS, Windows) and a z/OS Enterprise COBOL set on the Client Web Enablement Toolkit (HWTHTTP, HWTJSON). From [GitHub releases](https://github.com/se7enxweb/exponentialcms-client-cobol/releases), source [exponentialcms-client-cobol](https://github.com/se7enxweb/exponentialcms-client-cobol).
- **Scala**: client for Scala 3 and 2.13 on sttp client 4 and circe, for any sttp backend (JDK HTTP client, Futures, cats-effect, ZIO). `libraryDependencies += "earth.exponential" %% "exponentialcms-client-scala" % "0.0.1"` from [Maven Central](https://central.sonatype.com/artifact/earth.exponential/exponentialcms-client-scala_3), source [exponentialcms-client-scala](https://github.com/se7enxweb/exponentialcms-client-scala).
- **Flutter example**: a reader app built on the Dart client, source [exponentialcms-example-flutter](https://github.com/se7enxweb/exponentialcms-example-flutter).
- **Swift server example**: a Vapor web server that renders a site and serves JSON for apps, built on the Swift client, source [exponential-swift-server](https://github.com/se7enxweb/exponential-swift-server).

### Tools

- **Command line and shells**: `exp`, the content tree as a file system, with an interactive shell and completion for bash, zsh and fish. `pipx install exponentialcms-cli` from [PyPI](https://pypi.org/project/exponentialcms-cli/), source [exponentialcms-cli](https://github.com/se7enxweb/exponentialcms-cli).
- **DuckDB extension**: table functions exp_children, exp_search, exp_content, exp_resolve and exp_classes, with filter pushdown, paging and secrets. From [GitHub releases](https://github.com/se7enxweb/exponentialcms-duckdb/releases), source [exponentialcms-duckdb](https://github.com/se7enxweb/exponentialcms-duckdb).
- **PostgreSQL foreign data wrapper**: foreign tables exp_locations, exp_content and exp_search, IMPORT FOREIGN SCHEMA per content class, qual and LIMIT pushdown. From [GitHub releases](https://github.com/se7enxweb/exponentialcms-pg-fdw/releases), source [exponentialcms-pg-fdw](https://github.com/se7enxweb/exponentialcms-pg-fdw).

<img referrerpolicy="no-referrer-when-downgrade" src="https://static.scarf.sh/a.png?x-pxid=869297bb-1dda-405a-a9e2-5536a4422dde" alt="" />

## Versions

The first version is 0.0.1 (`@version` in `mix.exs`). A version is a tag `v<version>` on `main`; a published version
is never changed or replaced. The supported Elixir (1.15) and Erlang/OTP (26) only move up in a new version.

## Licensing

MIT OR LGPL-2.1-or-later OR GPL-2.0-or-later, at your choice. See
[LICENSING.md](https://github.com/se7enxweb/exponentialcms-client-elixir/blob/main/LICENSING.md).
