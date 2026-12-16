defmodule ExponentialCMS.Response do
  @moduledoc """
  The value of an answer with its headers, as the `_with_meta` functions of `ExponentialCMS.API` give it.
  """

  @enforce_keys [:value, :meta]
  defstruct [:value, :meta]

  @type t :: %__MODULE__{value: term(), meta: ExponentialCMS.Meta.t()}
end
