defmodule ExponentialCMS.Meta do
  @moduledoc """
  The headers of an answer that a client reads.

    * `:status` - the HTTP status
    * `:etag` - `ETag`: give it as `:if_none_match` to ask again only for a changed answer
    * `:schema` - `X-Exponential-Schema`: the schema hash of the contract the answer follows
    * `:cache_tags` - `X-Exponential-Cache-Tags`, as a list
    * `:request_id` - `X-Request-Id`, for the logs of the site
    * `:rate_limit_remaining` - `X-RateLimit-Remaining`, as an integer
    * `:headers` - every header of the answer (lower case names, a list of values each)
  """

  defstruct status: nil,
            etag: nil,
            schema: nil,
            cache_tags: [],
            request_id: nil,
            rate_limit_remaining: nil,
            headers: %{}

  @type t :: %__MODULE__{
          status: non_neg_integer() | nil,
          etag: String.t() | nil,
          schema: String.t() | nil,
          cache_tags: [String.t()],
          request_id: String.t() | nil,
          rate_limit_remaining: non_neg_integer() | nil,
          headers: %{optional(String.t()) => [String.t()]}
        }

  @doc false
  @spec new(non_neg_integer(), %{optional(String.t()) => [String.t()]}) :: t()
  def new(status, headers) do
    %__MODULE__{
      status: status,
      etag: header(headers, "etag"),
      schema: header(headers, "x-exponential-schema"),
      cache_tags: tags(header(headers, "x-exponential-cache-tags")),
      request_id: header(headers, "x-request-id"),
      rate_limit_remaining: integer(header(headers, "x-ratelimit-remaining")),
      headers: headers
    }
  end

  @doc """
  Whether the answer follows the contract this client was generated from (`ExponentialCMS.schema_hash/0`).

  `false` means the site's contract changed: the client still reads what it knows, and a regenerated client
  knows the rest. `nil` when the answer did not say.
  """
  @spec schema_matches?(t()) :: boolean() | nil
  def schema_matches?(%__MODULE__{schema: nil}), do: nil
  def schema_matches?(%__MODULE__{schema: schema}), do: schema == ExponentialCMS.API.schema_hash()

  @doc false
  @spec header(map(), String.t()) :: String.t() | nil
  def header(headers, name) do
    case Map.get(headers, name) do
      [value | _rest] -> value
      _none -> nil
    end
  end

  defp tags(nil), do: []
  defp tags(value), do: String.split(value, [",", " "], trim: true)

  defp integer(nil), do: nil

  defp integer(value) do
    case Integer.parse(String.trim(value)) do
      {number, ""} -> number
      _other -> nil
    end
  end
end
