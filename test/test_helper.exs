ExUnit.start()

defmodule ExponentialCMS.TestSupport do
  @moduledoc false

  @fixtures Path.expand("fixtures", __DIR__)

  def fixture(name), do: File.read!(Path.join(@fixtures, name))

  def client(opts \\ []) do
    ExponentialCMS.new(
      "https://www.example.com/api/content/v1",
      Keyword.merge([req_options: [plug: {Req.Test, ExponentialCMS.Stub}]], opts)
    )
  end

  def send_json(conn, status, body, headers \\ []) do
    conn
    |> Plug.Conn.merge_resp_headers(headers)
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(status, body)
  end

  def send_problem(conn, status, code, headers \\ []) do
    body =
      Jason.encode!(%{
        type: "about:blank",
        title: "Not Found",
        status: status,
        code: code,
        detail: "There is no content 999.",
        requestId: "req-1"
      })

    conn
    |> Plug.Conn.merge_resp_headers(headers)
    |> Plug.Conn.put_resp_content_type("application/problem+json")
    |> Plug.Conn.send_resp(status, body)
  end
end
