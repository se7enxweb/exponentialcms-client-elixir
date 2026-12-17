# Changelog

## 0.0.2

- Updated: The client is generated from the kernel's core contract `share/api/exponential-core.openapi.json`
  (schema `32822b8b68a6`, published by se7enxweb/exponential since `d867300022`, before `da5fb4df49c5`), the read API with the editorial, media and access feature sets. The scripts take
  `CONTRACT=core|extended` (default core).
- Added: The operations of the editorial, media and access feature sets: drafts, versions, diff, locks, locations,
  translations, approval, scheduling, preview tokens, uploads, image aliases and focal points, access checks.
- Updated: `GET /resolve` takes `urlAlias`; `path` is deprecated and still accepted.
- Updated: `Content` is one object schema instead of an `allOf`, every cacheable GET takes `If-None-Match`, and eztags
  fields carry `<field>_tags`.
- Added: Every operation of the contract is generated, POST, PUT, PATCH and DELETE too: a required request body is the argument after the parameters, an optional one the option `:body`; a body is the struct of its schema or a map, sent as `application/json`.
- Added: List parameters (`style: form, explode: false`) take a list and are sent comma separated; a `oneOf` of several shapes or a list of several types is the JSON value as it is (`term()`); validation keywords are read and left to the API.
- Added: `ExponentialCMS.resolve/3` reads the content at a URL alias and sends it as `urlAlias` and as `path`, which kernels from before `urlAlias` require.
- Updated: `ExponentialCMS.API.resolve_path` takes `:url_alias` and `:path` as options; content is `ExponentialCMS.Models.Content` (no longer `ContentBase`). The Erlang facade keeps a list of binaries as a list.
- Updated: The Contract workflow authenticates the kernel API call with the workflow token, and a run dispatched on a branch commits the regenerated client to that branch.

## 0.0.1

- Added: The Elixir client of the content REST API `/api/content/v1`, generated from the kernel's core contract
  (OpenAPI 3.1, schema da5fb4df49c5): a struct with its decoder for every schema and a function for every operation,
  each with a `_with_meta` variant that gives the headers of the answer.
- Added: Requests on Req (Finch underneath) with a client struct (base URL, language, image aliases, bearer token or
  API key, user agent, timeout, Req options); `{:ok, value} | {:error, %ExponentialCMS.Error{}}` with the RFC 9457
  problem details of the API, `Retry-After`, and 304 for `:if_none_match`.
- Added: Telemetry events `[:exponentialcms, :request, :start | :stop | :exception]` for every request.
- Added: The Erlang facade, the module `exponentialcms`: the same operations with maps, proplists and binaries.
- Added: The examples `children.exs` and `exponentialcms_example.erl`.
- Added: CI validates the contract, checks that the generated client is current, runs mix format, credo, Dialyzer,
  the documentation and the tests on Elixir 1.15 to 1.20 and Erlang/OTP 26 to 28, calls the facade from Erlang and
  builds the Hex package; the Contract workflow regenerates the client from the kernel's current contract and opens a
  pull request; the Release workflow publishes a tag to GitHub releases and, with the key, to Hex.
