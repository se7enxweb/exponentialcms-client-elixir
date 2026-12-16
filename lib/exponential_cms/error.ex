defmodule ExponentialCMS.Error do
  @moduledoc """
  Why a request gave no value: the second element of `{:error, error}`.

  `:reason` says what happened:

    * `:api` - the API answered with an error and its problem details (RFC 9457): `:problem` is an
      `ExponentialCMS.Models.Problem` with `code`, `title`, `detail` and `request_id`
    * `:status` - an error status without problem details (a proxy in between, for example); `:body` has the answer
    * `:not_modified` - 304: the answer to `:if_none_match` did not change, keep the one you have
    * `:decode` - the answer is not what the contract describes; `:body` has it
    * `:transport` - no answer: `:exception` is the error of the connection (a timeout, a refused connection)
    * `:invalid_argument` - the request was not sent: a parameter or an option is not valid

  `:retry_after` is the `Retry-After` of the answer in seconds (429 and 503), `:meta` the headers of the answer
  (`ExponentialCMS.Meta`) when there was one. It is an exception too, for `raise` or a bang function of your own.
  """

  alias ExponentialCMS.Models.Problem

  defexception [
    :reason,
    :operation,
    :status,
    :problem,
    :retry_after,
    :meta,
    :body,
    :exception,
    :detail
  ]

  @type reason :: :api | :status | :not_modified | :decode | :transport | :invalid_argument

  @type t :: %__MODULE__{
          reason: reason(),
          operation: String.t() | nil,
          status: non_neg_integer() | nil,
          problem: Problem.t() | nil,
          retry_after: non_neg_integer() | nil,
          meta: ExponentialCMS.Meta.t() | nil,
          body: binary() | nil,
          exception: Exception.t() | nil,
          detail: String.t() | nil
        }

  @impl true
  def message(%__MODULE__{} = error) do
    prefix = if error.operation, do: "#{error.operation}: ", else: ""
    prefix <> describe(error)
  end

  defp describe(%{reason: :api, status: status, problem: %Problem{} = problem}) do
    detail = if problem.detail, do: ": #{problem.detail}", else: ""
    "#{status} #{problem.title} (#{code_text(problem.code)})#{detail}"
  end

  defp describe(%{reason: :status, status: status}), do: "the API answered #{status}"
  defp describe(%{reason: :not_modified}), do: "not modified (304)"

  defp describe(%{reason: :transport, exception: exception}) when is_exception(exception),
    do: Exception.message(exception)

  defp describe(%{reason: reason, detail: detail}) when is_binary(detail),
    do: "#{reason}: #{detail}"

  defp describe(%{reason: reason}), do: to_string(reason)

  defp code_text(code) when is_atom(code), do: Atom.to_string(code)
  defp code_text(code), do: to_string(code)

  @doc "The `code` of the problem details (`:not_found`, `:rate_limited` ...), or `nil`."
  @spec code(t()) :: atom() | String.t() | nil
  def code(%__MODULE__{problem: %Problem{code: code}}), do: code
  def code(%__MODULE__{}), do: nil

  @doc "Whether the content is not there, or not readable for the client (404)."
  @spec not_found?(t()) :: boolean()
  def not_found?(%__MODULE__{status: 404}), do: true
  def not_found?(%__MODULE__{} = error), do: code(error) == :not_found

  @doc "Whether the site limits the client's requests (429); `:retry_after` says when to ask again."
  @spec rate_limited?(t()) :: boolean()
  def rate_limited?(%__MODULE__{status: 429}), do: true
  def rate_limited?(%__MODULE__{} = error), do: code(error) == :rate_limited

  @doc "Whether the answer to `:if_none_match` did not change (304)."
  @spec not_modified?(t()) :: boolean()
  def not_modified?(%__MODULE__{reason: reason}), do: reason == :not_modified
end
