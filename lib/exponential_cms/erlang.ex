defmodule ExponentialCMS.Erlang do
  @moduledoc false
  # What the Erlang facade (the generated module :exponentialcms) does with the terms it is given and gives back.

  alias ExponentialCMS.Client
  alias ExponentialCMS.Error
  alias ExponentialCMS.Response

  @spec new(iodata(), map() | list()) :: {:ok, Client.t()} | {:error, map()}
  def new(base_url, opts) do
    {:ok,
     Client.new(
       text(base_url),
       opts |> keyword() |> Enum.map(fn {key, value} -> {key, text(value)} end)
     )}
  rescue
    error in ArgumentError ->
      {:error, plain(%Error{reason: :invalid_argument, detail: Exception.message(error)})}
  end

  @spec call_value(fun(), list(), map() | list()) :: {:ok, term()} | {:error, map()}
  def call_value(fun, args, opts) do
    case call(fun, args, opts) do
      {:ok, %Response{value: value}} -> {:ok, plain(value)}
      {:error, error} -> {:error, plain(error)}
    end
  end

  @spec call_with_meta(fun(), list(), map() | list()) :: {:ok, term(), map()} | {:error, map()}
  def call_with_meta(fun, args, opts) do
    case call(fun, args, opts) do
      {:ok, %Response{value: value, meta: meta}} -> {:ok, plain(value), plain(meta)}
      {:error, error} -> {:error, plain(error)}
    end
  end

  defp call(fun, [client | args], opts) do
    opts = opts |> keyword() |> Enum.map(fn {key, value} -> {key, text(value)} end)
    apply(fun, [client | Enum.map(args, &text/1)] ++ [opts])
  rescue
    error in ArgumentError ->
      {:error, %Error{reason: :invalid_argument, detail: Exception.message(error)}}
  end

  defp keyword(opts) when is_map(opts), do: Map.to_list(opts)
  defp keyword(opts) when is_list(opts), do: Enum.map(opts, &pair/1)

  defp pair({key, value}), do: {key, value}
  defp pair(key) when is_atom(key), do: {key, true}

  # Erlang text: a charlist or an iolist becomes a binary; everything else stays as it is. A list of binaries only
  # stays a list: the values of a list parameter.
  defp text(value) when is_list(value) do
    only_binaries = Enum.all?(value, &is_binary/1)

    if (value != [] and List.ascii_printable?(value)) or (iolist?(value) and not only_binaries) do
      IO.chardata_to_string(value)
    else
      value
    end
  end

  defp text(value), do: value

  defp iolist?(value) do
    _ = IO.iodata_length(value)
    Enum.any?(value, &is_binary/1)
  rescue
    ArgumentError -> false
  end

  @doc false
  @spec plain(term()) :: term()
  def plain(%DateTime{} = value), do: DateTime.to_iso8601(value)

  def plain(%_{} = value) do
    value |> Map.from_struct() |> Map.delete(:__exception__) |> plain()
  end

  def plain(value) when is_map(value),
    do: Map.new(value, fn {key, item} -> {key, plain(item)} end)

  def plain(value) when is_list(value), do: Enum.map(value, &plain/1)
  def plain(value), do: value
end
