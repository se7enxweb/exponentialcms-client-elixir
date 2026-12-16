defmodule ExponentialCMS.BypassTest do
  # Over a real HTTP connection (Finch underneath Req), against a local server.
  use ExUnit.Case, async: true

  import ExponentialCMS.TestSupport, only: [fixture: 1]

  alias ExponentialCMS.API
  alias ExponentialCMS.Error

  setup do
    bypass = Bypass.open()

    client =
      ExponentialCMS.new("http://localhost:#{bypass.port}/api/content/v1", language: "eng-GB")

    {:ok, bypass: bypass, client: client}
  end

  test "an answer, then 304 for its ETag", %{bypass: bypass, client: client} do
    Bypass.expect(bypass, "GET", "/api/content/v1/locations/59", fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params == %{"lang" => "eng-GB"}

      case Plug.Conn.get_req_header(conn, "if-none-match") do
        [~s(W/"l59")] ->
          Plug.Conn.send_resp(conn, 304, "")

        [] ->
          conn
          |> Plug.Conn.put_resp_header("etag", ~s(W/"l59"))
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.send_resp(200, fixture("content.json"))
      end
    end)

    assert {:ok, %{value: content, meta: meta}} = API.get_location_with_meta(client, 59)
    assert content.main_location_id == 59

    assert {:error, %Error{reason: :not_modified}} =
             API.get_location(client, 59, if_none_match: meta.etag)
  end

  test "a refused connection is a transport error", %{bypass: bypass, client: client} do
    Bypass.down(bypass)
    assert {:error, %Error{reason: :transport}} = API.get_version(client)
  end
end
