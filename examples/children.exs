# Lists the content below a location, page by page:
#
#     mix run examples/children.exs https://www.example.com/api/content/v1 2 eng-GB
#
# EXPONENTIAL_API_KEY, when set, is the bearer token.

[base_url, location | rest] = System.argv()
language = List.first(rest)

client =
  ExponentialCMS.new(base_url,
    language: language,
    token: System.get_env("EXPONENTIAL_API_KEY")
  )

location = String.to_integer(location)

Stream.unfold(nil, fn
  :done ->
    nil

  cursor ->
    opts = if cursor, do: [limit: 25, cursor: cursor], else: [limit: 25]

    case ExponentialCMS.API.list_children(client, location, opts) do
      {:ok, page} -> {page.items, page.next_cursor || :done}
      {:error, error} -> raise error
    end
end)
|> Stream.flat_map(& &1)
|> Enum.each(fn item -> IO.puts("#{item.id}\t#{item.class_identifier}\t#{item.name}") end)
