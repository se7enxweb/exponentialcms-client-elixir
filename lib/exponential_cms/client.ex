defmodule ExponentialCMS.Client do
  @moduledoc """
  The settings every request of a client shares.

      client =
        ExponentialCMS.Client.new("https://www.example.com/api/content/v1",
          language: "eng-GB",
          image_aliases: "large,small",
          token: System.get_env("EXPONENTIAL_API_KEY")
        )

  A client is a plain struct: make one at start-up and keep it (in the application environment, a module
  attribute at runtime, the state of a process). The connections are pooled by Finch underneath `Req`.
  """

  @derive {Inspect, except: [:token]}
  @enforce_keys [:base_url]
  defstruct base_url: nil,
            language: nil,
            image_aliases: nil,
            token: nil,
            user_agent: nil,
            timeout: 30_000,
            req_options: []

  @type t :: %__MODULE__{
          base_url: String.t(),
          language: String.t() | nil,
          image_aliases: String.t() | nil,
          token: String.t() | nil,
          user_agent: String.t() | nil,
          timeout: timeout(),
          req_options: keyword()
        }

  @options [:language, :image_aliases, :token, :user_agent, :timeout, :req_options]

  @doc """
  A client for the base URL of the API (`https://www.example.com/api/content/v1`).

  ## Options

    * `:language` - the translation every request reads (`lang`) unless it sets its own, e.g. `"eng-GB"`
    * `:image_aliases` - the image aliases every image field lists (`imageAliases`), e.g. `"large,small"`
    * `:token` - the bearer token: a personal API key (`expk_...`) or an OAuth2 access token; without one the
      requests run as the anonymous user. It is never shown by `inspect/1`.
    * `:user_agent` - the `User-Agent` (default `exponentialcms-client-elixir/<version>`)
    * `:timeout` - how long to wait for an answer, in milliseconds (default 30 000)
    * `:req_options` - more options for `Req.new/1`, e.g. `[plug: {Req.Test, MyStub}]` in tests,
      `[retry: :transient]` or `[connect_options: [proxy: ...]]`

  Raises `ArgumentError` when the base URL is not an http or https address or an option is not known.
  """
  @spec new(String.t(), keyword()) :: t()
  def new(base_url, opts \\ []) when is_binary(base_url) and is_list(opts) do
    case Keyword.keys(opts) -- @options do
      [] ->
        :ok

      unknown ->
        raise ArgumentError, "unknown options #{inspect(unknown)}; known: #{inspect(@options)}"
    end

    base_url = String.trim(base_url)

    case URI.new(base_url) do
      {:ok, %URI{scheme: scheme, host: host}}
      when scheme in ["http", "https"] and host not in [nil, ""] ->
        :ok

      _other ->
        raise ArgumentError, "#{inspect(base_url)} is not an http or https address"
    end

    struct!(__MODULE__, [base_url: String.trim_trailing(base_url, "/")] ++ opts)
  end
end
