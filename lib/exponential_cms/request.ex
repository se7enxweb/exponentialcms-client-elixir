defmodule ExponentialCMS.Request do
  @moduledoc false

  alias ExponentialCMS.Client
  alias ExponentialCMS.Decode
  alias ExponentialCMS.DecodeError
  alias ExponentialCMS.Encode
  alias ExponentialCMS.Error
  alias ExponentialCMS.Meta
  alias ExponentialCMS.Models.Problem
  alias ExponentialCMS.Response

  @accept "application/json, application/problem+json"

  @doc "Sends one request of an operation (its table in ExponentialCMS.API) and reads the answer."
  @spec run(Client.t(), map(), list(), keyword()) :: {:ok, Response.t()} | {:error, Error.t()}
  def run(%Client{} = client, spec, args, opts) do
    with {:ok, opts} <- options(spec, opts),
         {:ok, path, query, headers} <- parameters(spec, args, opts),
         {:ok, body} <- body(spec, opts) do
      url = url(client, spec, path, query)
      metadata = %{operation: spec.id, method: spec.method, url: url, client: client}

      :telemetry.span([:exponentialcms, :request], metadata, fn ->
        result = send_request(client, spec, url, headers, body, opts)
        {result, Map.merge(metadata, stop_metadata(result))}
      end)
    else
      {:error, detail} ->
        {:error, %Error{reason: :invalid_argument, operation: spec.id, detail: detail}}
    end
  end

  defp options(spec, opts) when is_list(opts) do
    known = Keyword.keys(spec.options) ++ [:headers, :req_options] ++ body_option(spec)

    cond do
      not Keyword.keyword?(opts) ->
        {:error, "the options are not a keyword list: #{inspect(opts)}"}

      (unknown = Keyword.keys(opts) -- known) != [] ->
        {:error, "unknown options #{inspect(unknown)}"}

      true ->
        {:ok, opts}
    end
  end

  defp options(_spec, opts), do: {:error, "the options are not a keyword list: #{inspect(opts)}"}

  defp body_option(%{body: nil}), do: []
  defp body_option(_spec), do: [:body]

  # The request body as JSON text, or nil when the operation sends none
  defp body(%{body: nil}, _opts), do: {:ok, nil}

  defp body(%{body: {required, type}}, opts) do
    case Keyword.get(opts, :body) do
      nil when required == :required ->
        {:error, "the request body is required"}

      nil ->
        {:ok, nil}

      value ->
        case Encode.body(type, value) do
          {:ok, json} -> {:ok, json}
          {:error, detail} -> {:error, "body: #{detail}"}
        end
    end
  end

  defp parameters(spec, args, opts) do
    with {:ok, values} <- encode_all(Enum.zip(spec.args, args)),
         {:ok, given} <- encode_all(given_options(spec, opts)) do
      path =
        Enum.map(spec.path, fn
          index when is_integer(index) -> values |> Enum.at(index) |> elem(1)
          literal -> literal
        end)

      all = values ++ given
      query = for {{name, :query}, value} <- all, do: {name, value}
      headers = for {{name, :header}, value} <- all, do: {name, value}
      {:ok, path, query, headers}
    end
  end

  defp given_options(spec, opts) do
    for {key, param} <- spec.options, Keyword.has_key?(opts, key), not is_nil(opts[key]) do
      {param, opts[key]}
    end
  end

  defp encode_all(pairs) do
    Enum.reduce_while(pairs, {:ok, []}, fn {{name, where, type}, value}, {:ok, done} ->
      case encode(type, value) do
        {:ok, text} -> {:cont, {:ok, done ++ [{{name, where}, text}]}}
        :error -> {:halt, {:error, "#{name}: #{inspect(value)} is not a valid #{describe(type)}"}}
      end
    end)
  end

  defp encode(:integer, value) when is_integer(value), do: {:ok, Integer.to_string(value)}
  defp encode(:number, value) when is_number(value), do: {:ok, to_string(value)}
  defp encode(:boolean, value) when is_boolean(value), do: {:ok, Atom.to_string(value)}
  defp encode(:string, value) when is_binary(value), do: {:ok, value}

  # style form, explode false: the values comma separated
  defp encode({:list, type}, values) when is_list(values) do
    encoded = Enum.map(values, &encode(type, &1))

    if Enum.all?(encoded, &match?({:ok, _text}, &1)) do
      {:ok, {:list, Enum.map(encoded, fn {:ok, text} -> text end)}}
    else
      :error
    end
  end

  defp encode({:enum, module}, value) when is_atom(value) or is_binary(value) do
    {:ok, module.to_wire(value)}
  rescue
    ArgumentError -> :error
  end

  defp encode(_type, _value), do: :error

  defp describe({:enum, module}), do: "value of #{inspect(module)}"
  defp describe({:list, type}), do: "list of #{describe(type)}"
  defp describe(type), do: to_string(type)

  defp url(client, spec, path, query) do
    defaults = [
      {spec.accepts_language, "lang", client.language},
      {spec.accepts_image_aliases, "imageAliases", client.image_aliases}
    ]

    query =
      Enum.reduce(defaults, query, fn {accepts, name, value}, query ->
        if accepts and is_binary(value) and not List.keymember?(query, name, 0) do
          query ++ [{name, value}]
        else
          query
        end
      end)

    segments =
      Enum.map_join(path, "/", &URI.encode(&1, fn char -> URI.char_unreserved?(char) end))

    base = client.base_url <> "/" <> segments

    case query do
      [] -> base
      query -> base <> "?" <> Enum.map_join(query, "&", &query_pair/1)
    end
  end

  defp query_pair({name, {:list, values}}),
    do: escape(name) <> "=" <> Enum.map_join(values, ",", &escape/1)

  defp query_pair({name, value}), do: escape(name) <> "=" <> escape(value)

  defp escape(text), do: URI.encode(text, &URI.char_unreserved?/1)

  defp request_headers(client, headers, body, opts) do
    agent = client.user_agent || default_user_agent()
    base = [{"accept", @accept}, {"user-agent", agent}]
    base = if body, do: base ++ [{"content-type", "application/json"}], else: base

    auth =
      if client.token, do: [{"authorization", "Bearer " <> String.trim(client.token)}], else: []

    extra =
      for {name, value} <- Keyword.get(opts, :headers, []),
          do: {to_string(name), to_string(value)}

    base ++
      auth ++ Enum.map(headers, fn {name, value} -> {String.downcase(name), value} end) ++ extra
  end

  @doc false
  @spec default_user_agent() :: String.t()
  def default_user_agent do
    version =
      case Application.spec(:exponentialcms_client, :vsn) do
        nil -> "dev"
        vsn -> to_string(vsn)
      end

    "exponentialcms-client-elixir/" <> version
  end

  defp send_request(client, spec, url, headers, body, opts) do
    req =
      [
        method: spec.method,
        url: url,
        headers: request_headers(client, headers, body, opts),
        body: body,
        retry: false,
        decode_body: false,
        receive_timeout: client.timeout
      ]
      |> Req.new()
      |> Req.merge(client.req_options)
      |> Req.merge(Keyword.get(opts, :req_options, []))

    case Req.request(req) do
      {:ok, %Req.Response{} = response} ->
        answer(spec, response)

      {:error, exception} ->
        {:error, %Error{reason: :transport, operation: spec.id, exception: exception}}
    end
  end

  defp answer(spec, %Req.Response{status: status, headers: headers, body: body}) do
    meta = Meta.new(status, headers)
    body = if is_binary(body), do: body, else: IO.iodata_to_binary(body || "")

    cond do
      status == 304 ->
        {:error, %Error{reason: :not_modified, operation: spec.id, status: status, meta: meta}}

      status in 200..299 ->
        decode_value(spec, body, meta)

      true ->
        {:error, failure(spec, status, body, meta)}
    end
  end

  defp decode_value(spec, body, meta) do
    case Jason.decode(body) do
      {:ok, json} -> {:ok, %Response{value: Decode.value(spec.result, json), meta: meta}}
      {:error, error} -> {:error, decode_error(spec, body, meta, Exception.message(error))}
    end
  rescue
    error in DecodeError -> {:error, decode_error(spec, body, meta, error.message)}
  end

  defp decode_error(spec, body, meta, detail) do
    %Error{
      reason: :decode,
      operation: spec.id,
      status: meta.status,
      meta: meta,
      body: body,
      detail: detail
    }
  end

  defp failure(spec, status, body, meta) do
    retry_after = retry_after(Meta.header(meta.headers, "retry-after"))
    base = %Error{operation: spec.id, status: status, meta: meta, retry_after: retry_after}

    case problem(body) do
      {:ok, problem} -> %{base | reason: :api, problem: problem}
      :error -> %{base | reason: :status, body: body}
    end
  end

  defp problem(body) do
    case Jason.decode(body) do
      {:ok, %{"title" => _title} = json} -> {:ok, Problem.decode(json)}
      _other -> :error
    end
  rescue
    DecodeError -> :error
  end

  defp retry_after(nil), do: nil

  defp retry_after(value) do
    case Integer.parse(String.trim(value)) do
      {seconds, ""} when seconds >= 0 -> seconds
      _other -> nil
    end
  end

  defp stop_metadata({:ok, %Response{meta: meta}}), do: %{result: :ok, status: meta.status}

  defp stop_metadata({:error, %Error{} = error}) do
    %{result: :error, status: error.status, reason: error.reason, error: error}
  end
end
