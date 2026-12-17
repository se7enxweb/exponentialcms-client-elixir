defmodule ExponentialCMS.Encode do
  @moduledoc false
  # A request body as JSON text: the struct of its schema (by the field table of the generated module; fields that
  # are nil are not sent) or a map with the names of the API, as it is.

  alias ExponentialCMS.Decode

  @doc "The JSON text of a request body of the type `type` (an `ExponentialCMS.Decode.spec()`)."
  @spec body(Decode.spec(), term()) :: {:ok, String.t()} | {:error, String.t()}
  def body(type, value) do
    case Jason.encode(value(type, value)) do
      {:ok, json} -> {:ok, json}
      {:error, error} -> {:error, Exception.message(error)}
    end
  rescue
    error in ArgumentError -> {:error, Exception.message(error)}
  end

  @doc "A value of a type as JSON terms (maps with string keys, lists, text, numbers)."
  @spec value(Decode.spec(), term()) :: term()
  def value(_type, nil), do: nil
  def value(_type, %DateTime{} = value), do: DateTime.to_iso8601(value)

  def value({:struct, module}, %module{} = value) do
    if Code.ensure_loaded?(module) and function_exported?(module, :__fields__, 0) do
      module.__fields__()
      |> Enum.map(fn {key, wire, type} -> {wire, type, Map.get(value, key)} end)
      |> Enum.reject(fn {_wire, _type, item} -> is_nil(item) end)
      |> Map.new(fn {wire, type, item} -> {wire, value(type, item)} end)
    else
      Map.from_struct(value)
    end
  end

  def value({:enum, module}, value) when is_atom(value) and not is_boolean(value),
    do: module.to_wire(value)

  def value({:list, type}, value) when is_list(value), do: Enum.map(value, &value(type, &1))

  def value(_type, %_{} = value),
    do: raise(ArgumentError, "#{inspect(value)} is not a value of the body")

  def value(_type, value), do: value
end
