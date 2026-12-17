defmodule ExponentialCMS do
  @moduledoc ~S"""
  The Elixir client of the [Exponential](https://github.com/se7enxweb/exponential) content REST API
  (`/api/content/v1`), generated from the kernel's headless contract (OpenAPI 3.1).

      client = ExponentialCMS.new("https://www.example.com/api/content/v1", language: "eng-GB")

      {:ok, page} = ExponentialCMS.API.list_children(client, 2, limit: 10, sort: :published)

      for item <- page.items do
        IO.puts("#{item.id} #{item.name} (#{item.class_identifier})")
      end

      case ExponentialCMS.API.get_content(client, 57) do
        {:ok, content} -> content.name
        {:error, %ExponentialCMS.Error{} = error} -> if ExponentialCMS.Error.not_found?(error), do: nil
      end

    * `ExponentialCMS.API` - one function per operation of the contract, each with a `_with_meta` variant that
      gives the headers of the answer too (`ExponentialCMS.Response`, `ExponentialCMS.Meta`)
    * `ExponentialCMS.Models` - a struct for every schema of the contract
    * `ExponentialCMS.Error` - why a request gave no value
    * `:exponentialcms` - the same from Erlang

  ## Caching with ETags

  Every answer carries an `ETag`. Give it back as `:if_none_match`; an answer that did not change is
  `{:error, %ExponentialCMS.Error{reason: :not_modified}}` and costs the site almost nothing:

      {:ok, %ExponentialCMS.Response{value: content, meta: meta}} =
        ExponentialCMS.API.get_content_with_meta(client, 57)

      case ExponentialCMS.API.get_content(client, 57, if_none_match: meta.etag) do
        {:ok, fresh} -> fresh
        {:error, %ExponentialCMS.Error{reason: :not_modified}} -> content
      end

  ## Telemetry

  Each request is a `:telemetry.span/3` with the event prefix `[:exponentialcms, :request]`:

    * `[:exponentialcms, :request, :start]` - measurements `%{system_time: ..., monotonic_time: ...}`,
      metadata `%{operation: "getContent", method: :get, url: url, client: client}`
    * `[:exponentialcms, :request, :stop]` - measurements `%{duration: ...}` (native time units), the metadata
      of `:start` and `%{result: :ok | :error, status: status}`, with `%{reason: reason, error: error}` for an error
    * `[:exponentialcms, :request, :exception]` - when something raised inside the request

  The URL is the address asked for, query included; the bearer token is never part of the metadata except inside
  `client`, whose `inspect/1` hides it.
  """

  alias ExponentialCMS.Decode
  alias ExponentialCMS.DecodeError

  @doc "A client for the base URL: see `ExponentialCMS.Client.new/2` for the options."
  @spec new(String.t(), keyword()) :: ExponentialCMS.Client.t()
  defdelegate new(base_url, opts \\ []), to: ExponentialCMS.Client

  @doc "The schema hash of the contract this client was generated from (`X-Exponential-Schema`)."
  @spec schema_hash() :: String.t()
  defdelegate schema_hash(), to: ExponentialCMS.API

  @doc """
  The content at a URL alias (`/about-us`; `/` is the root of the siteaccess), with the options of
  `ExponentialCMS.API.resolve_path/2`.

  The alias is sent as `urlAlias` and as `path`: a current kernel takes `urlAlias` when both are there, and an older
  one, which asks for `path`, still answers.

      {:ok, content} = ExponentialCMS.resolve(client, "/about-us")
  """
  @spec resolve(ExponentialCMS.Client.t(), String.t(), keyword()) ::
          {:ok, ExponentialCMS.Models.Content.t()} | {:error, ExponentialCMS.Error.t()}
  def resolve(client, url_alias, opts \\ []) when is_binary(url_alias) do
    opts = Keyword.merge(opts, url_alias: url_alias, path: url_alias)
    ExponentialCMS.API.resolve_path(client, opts)
  end

  @doc """
  Reads a field of a content as a type of the contract.

  The fields of a content are the JSON values of its attributes, keyed by the attribute identifier. `type` is a
  module of `ExponentialCMS.Models` (`ExponentialCMS.Models.Image`, `ExponentialCMS.Models.RichText` ...),
  `{:list, module}` for a list of them, or `nil` for the JSON value as it is.

      {:ok, image} = ExponentialCMS.field(content, "image", ExponentialCMS.Models.Image)
      {:ok, related} = ExponentialCMS.field(content, "related", {:list, ExponentialCMS.Models.ContentReference})

  Gives `{:ok, nil}` when the content has no such field or the field is empty, and
  `{:error, %ExponentialCMS.Error{reason: :decode}}` when the value is not of the type.
  """
  @spec field(%{fields: map()}, String.t(), module() | {:list, module()} | nil) ::
          {:ok, term()} | {:error, ExponentialCMS.Error.t()}
  def field(%{fields: fields}, name, type \\ nil) when is_binary(name) do
    value = Map.get(fields || %{}, name)

    case type do
      nil -> {:ok, value}
      {:list, module} -> {:ok, Decode.value({:list, {:struct, module}}, value)}
      module when is_atom(module) -> {:ok, Decode.value({:struct, module}, value)}
    end
  rescue
    error in DecodeError ->
      {:error, %ExponentialCMS.Error{reason: :decode, detail: "#{name}: #{error.message}"}}
  end
end
