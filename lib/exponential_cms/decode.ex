defmodule ExponentialCMS.DecodeError do
  @moduledoc """
  A value of an answer that does not have the type the contract gives it.

  `ExponentialCMS.API` never raises it: a request whose answer cannot be decoded gives
  `{:error, %ExponentialCMS.Error{reason: :decode}}`.
  """

  defexception [:message]

  @type t :: %__MODULE__{message: String.t()}
end

defmodule ExponentialCMS.Decode do
  @moduledoc false

  alias ExponentialCMS.DecodeError

  @typedoc "How a value is decoded: the type of a schema property, as the generated modules state it."
  @type spec ::
          :integer
          | :number
          | :boolean
          | :string
          | :datetime
          | :map
          | :any
          | {:struct, module()}
          | {:enum, module()}
          | {:list, spec()}

  @doc "A struct of `module` from a JSON object, by the field table of the generated module."
  @spec object(module(), term(), [{atom(), String.t(), spec()}]) :: struct()
  def object(module, map, fields) when is_map(map) do
    values = Enum.map(fields, fn {key, wire, type} -> {key, field(type, map, wire)} end)
    struct!(module, values)
  end

  def object(module, other, _fields) do
    raise DecodeError,
      message: "#{inspect(module)}: an object was expected, not #{inspect(other)}"
  end

  defp field(type, map, wire) do
    value(type, Map.get(map, wire))
  rescue
    error in DecodeError ->
      reraise DecodeError, [message: "#{wire}: #{error.message}"], __STACKTRACE__
  end

  @doc "A value of a type; `nil` stays `nil`."
  @spec value(spec(), term()) :: term()
  def value(_type, nil), do: nil
  def value(:integer, value) when is_integer(value), do: value
  def value(:number, value) when is_number(value), do: value
  def value(:boolean, value) when is_boolean(value), do: value
  def value(:string, value) when is_binary(value), do: value
  def value(:map, value) when is_map(value), do: value
  def value(:any, value), do: value
  def value({:struct, module}, value), do: module.decode(value)
  def value({:enum, module}, value) when is_binary(value), do: module.decode(value)
  def value({:list, type}, value) when is_list(value), do: Enum.map(value, &value(type, &1))

  def value(:datetime, value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} ->
        datetime

      {:error, _reason} ->
        raise DecodeError, message: "not an RFC 3339 date and time: #{inspect(value)}"
    end
  end

  def value(type, value) do
    raise DecodeError, message: "#{inspect(type)} was expected, not #{inspect(value)}"
  end
end
