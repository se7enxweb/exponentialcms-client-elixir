defmodule ExponentialCMS.APITest do
  use ExUnit.Case, async: true

  import ExponentialCMS.TestSupport

  alias ExponentialCMS.API
  alias ExponentialCMS.Error
  alias ExponentialCMS.Meta
  alias ExponentialCMS.Models.Content
  alias ExponentialCMS.Models.ContentPage
  alias ExponentialCMS.Models.ContentReference
  alias ExponentialCMS.Models.EditorialContentResult
  alias ExponentialCMS.Models.EditorialLocationMoveRequest
  alias ExponentialCMS.Models.Image
  alias ExponentialCMS.Models.RichText
  alias ExponentialCMS.Models.Version
  alias ExponentialCMS.Response

  test "get_content reads a content and sends the client's settings" do
    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      assert conn.method == "GET"
      assert conn.request_path == "/api/content/v1/content/57"
      assert conn.query_string == "lang=eng-GB&imageAliases=large"
      assert Plug.Conn.get_req_header(conn, "authorization") == ["Bearer expk_test"]

      assert Plug.Conn.get_req_header(conn, "accept") == [
               "application/json, application/problem+json"
             ]

      assert ["exponentialcms-client-elixir/" <> _version] =
               Plug.Conn.get_req_header(conn, "user-agent")

      send_json(conn, 200, fixture("content.json"), [
        {"etag", ~s("c57")},
        {"x-exponential-schema", "da5fb4df49c5"}
      ])
    end)

    client = client(language: "eng-GB", image_aliases: "large", token: "expk_test")
    assert {:ok, %Content{} = content} = API.get_content(client, 57)
    assert content.id == 57
    assert content.class_identifier == "article"
    assert content.languages == ["eng-GB", "ger-DE"]
    assert %DateTime{year: 2026, month: 12, day: 4} = content.published
    assert content.location.path_string == "/1/2/59/"
    assert content.location.parent_id == 2

    assert {:ok, %Image{width: 800, focal_point: %{x: 50}, variations: [%{alias: "large"}]}} =
             ExponentialCMS.field(content, "image", Image)

    assert {:ok, %RichText{text: "Hi"}} = ExponentialCMS.field(content, "intro", RichText)

    assert {:ok, [%ContentReference{id: 60, main_location_id: 62}]} =
             ExponentialCMS.field(content, "related", {:list, ContentReference})

    assert {:ok, nil} = ExponentialCMS.field(content, "empty", Image)
    assert {:ok, nil} = ExponentialCMS.field(content, "missing", Image)
    assert {:error, %Error{reason: :decode}} = ExponentialCMS.field(content, "title", Image)
  end

  test "the options of a request win over the client's" do
    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      assert conn.query_string == "lang=ger-DE"
      send_json(conn, 200, fixture("content.json"))
    end)

    assert {:ok, %Content{}} = API.get_content(client(language: "eng-GB"), 57, lang: "ger-DE")
  end

  test "list_children sends the parameters and reads a page" do
    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      assert conn.request_path == "/api/content/v1/locations/2/children"
      params = URI.decode_query(conn.query_string)

      assert params == %{
               "limit" => "2",
               "sort" => "PUBLISHED",
               "order" => "DESC",
               "class" => "article"
             }

      send_json(conn, 200, fixture("page.json"))
    end)

    assert {:ok, %ContentPage{} = page} =
             API.list_children(client(), 2,
               limit: 2,
               sort: :published,
               order: "DESC",
               class: "article"
             )

    assert page.total == 42
    assert page.next_cursor == "ZXhwOjk="
    assert [%Content{name: "Hello"}, %Content{name: "Second"}] = page.items
    assert page.links.prev == nil
  end

  test "path segments and required query parameters are encoded" do
    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      assert conn.request_path == "/api/content/v1/content/remote/a%2Fb%20c"
      send_json(conn, 200, fixture("content.json"))
    end)

    assert {:ok, _content} = API.get_content_by_remote_id(client(), "a/b c")

    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      assert conn.request_path == "/api/content/v1/resolve"

      assert URI.decode_query(conn.query_string) == %{
               "urlAlias" => "/about us",
               "path" => "/about us"
             }

      send_json(conn, 200, fixture("content.json"))
    end)

    assert {:ok, %Content{id: 57}} = ExponentialCMS.resolve(client(), "/about us")
  end

  test "list parameters are sent comma separated" do
    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      assert conn.request_path == "/api/content/v1/access/check"
      assert conn.query_string == "functions=content%2Fread,content%2Fedit"
      send_json(conn, 200, ~s({}))
    end)

    assert {:ok, _checks} = API.access_check(client(), ["content/read", "content/edit"])

    assert {:error, %Error{reason: :invalid_argument}} =
             API.access_capabilities(client(), [2, "three"])
  end

  test "a POST sends its body as JSON" do
    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      assert conn.method == "POST"
      assert conn.request_path == "/api/content/v1/editorial/locations/59/move"
      assert Plug.Conn.get_req_header(conn, "content-type") == ["application/json"]
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      assert Jason.decode!(body) == %{"newParentNodeId" => 2}

      result = ~s({"status": "DONE", "contentId": 57, "nodeId": 59, "version": null})
      send_json(conn, 200, result)
    end)

    move = %EditorialLocationMoveRequest{new_parent_node_id: 2}

    assert {:ok, %EditorialContentResult{status: :done, node_id: 59, version: nil}} =
             API.editorial_location_move(client(), 59, move)

    assert {:ok, %EditorialContentResult{}} =
             API.editorial_location_move(client(), 59, %{"newParentNodeId" => 2})
  end

  test "a DELETE with an optional body, and a problem answer to it" do
    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      assert conn.method == "DELETE"
      assert conn.request_path == "/api/content/v1/editorial/locations/59"
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      assert Jason.decode!(body) == %{"moveToTrash" => false}
      send_problem(conn, 403, "forbidden")
    end)

    assert {:error, %Error{reason: :api, status: 403, problem: %{code: :forbidden}}} =
             API.editorial_location_remove(client(), 59, body: %{"moveToTrash" => false})
  end

  test "get_version reads nested objects" do
    Req.Test.stub(ExponentialCMS.Stub, &send_json(&1, 200, fixture("version.json")))
    assert {:ok, %Version{} = version} = API.get_version(client())
    assert version.openapi.version == "3.1.0"
    assert version.graphql.enabled == true
    assert version.classes == 95
  end

  test "an error answer with problem details" do
    Req.Test.stub(
      ExponentialCMS.Stub,
      &send_problem(&1, 404, "not_found", [{"x-request-id", "req-1"}])
    )

    assert {:error, %Error{} = error} = API.get_content(client(), 999)
    assert error.reason == :api
    assert error.status == 404
    assert error.problem.code == :not_found
    assert error.problem.request_id == "req-1"
    assert Error.not_found?(error)
    refute Error.rate_limited?(error)
    assert Error.code(error) == :not_found
    assert error.meta.request_id == "req-1"
    assert Exception.message(error) =~ "getContent: 404 Not Found (not_found)"
  end

  test "rate limited, with Retry-After" do
    Req.Test.stub(
      ExponentialCMS.Stub,
      &send_problem(&1, 429, "rate_limited", [{"retry-after", "7"}])
    )

    assert {:error, %Error{} = error} = API.get_content(client(), 57)
    assert Error.rate_limited?(error)
    assert error.retry_after == 7
  end

  test "a code the client does not know stays a string" do
    Req.Test.stub(ExponentialCMS.Stub, &send_problem(&1, 400, "something_new"))
    assert {:error, %Error{problem: %{code: "something_new"}}} = API.get_content(client(), 57)
  end

  test "an error answer without problem details" do
    Req.Test.stub(ExponentialCMS.Stub, &Plug.Conn.send_resp(&1, 502, "Bad Gateway"))

    assert {:error, %Error{reason: :status, status: 502, body: "Bad Gateway"}} =
             API.get_content(client(), 57)
  end

  test "an answer that is not what the contract says" do
    Req.Test.stub(ExponentialCMS.Stub, &send_json(&1, 200, ~s({"id": "not a number"})))
    assert {:error, %Error{reason: :decode, detail: detail}} = API.get_content(client(), 57)
    assert detail =~ "id"

    Req.Test.stub(ExponentialCMS.Stub, &send_json(&1, 200, "not json"))
    assert {:error, %Error{reason: :decode}} = API.get_content(client(), 57)
  end

  test "a transport error" do
    Req.Test.stub(ExponentialCMS.Stub, &Req.Test.transport_error(&1, :econnrefused))

    assert {:error, %Error{reason: :transport, exception: exception}} =
             API.get_content(client(), 57)

    assert Exception.message(exception) =~ "refused"
  end

  test "invalid arguments are refused before a request" do
    assert {:error, %Error{reason: :invalid_argument}} = API.get_content(client(), "57")

    assert {:error, %Error{reason: :invalid_argument}} =
             API.list_children(client(), 2, sort: :nonsense)

    assert {:error, %Error{reason: :invalid_argument}} =
             API.list_children(client(), 2, limit: "ten")

    assert {:error, %Error{reason: :invalid_argument, detail: detail}} =
             API.get_content(client(), 57, nope: 1)

    assert detail =~ "nope"
  end

  test "with_meta gives the headers, and a 304 to if_none_match" do
    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      case Plug.Conn.get_req_header(conn, "if-none-match") do
        [~s("c57")] ->
          Plug.Conn.send_resp(conn, 304, "")

        [] ->
          send_json(conn, 200, fixture("content.json"), [
            {"etag", ~s("c57")},
            {"x-exponential-schema", ExponentialCMS.schema_hash()},
            {"x-exponential-cache-tags", "c57, l59 l2"},
            {"x-ratelimit-remaining", "99"}
          ])
      end
    end)

    assert {:ok, %Response{value: %Content{id: 57}, meta: %Meta{} = meta}} =
             API.get_content_with_meta(client(), 57)

    assert meta.status == 200
    assert meta.etag == ~s("c57")
    assert meta.cache_tags == ["c57", "l59", "l2"]
    assert meta.rate_limit_remaining == 99
    assert Meta.schema_matches?(meta)

    assert {:error, %Error{reason: :not_modified, status: 304} = error} =
             API.get_content(client(), 57, if_none_match: meta.etag)

    assert Error.not_modified?(error)
  end

  test "the open API document is a map" do
    Req.Test.stub(ExponentialCMS.Stub, &send_json(&1, 200, ~s({"openapi": "3.1.0"})))
    assert {:ok, %{"openapi" => "3.1.0"}} = API.get_open_api_document(client())
  end

  test "Content decodes the content of any class" do
    json = Jason.decode!(fixture("content.json"))
    assert %Content{id: 57, class_identifier: "article"} = Content.decode(json)
  end

  test "telemetry events of a request" do
    Req.Test.stub(ExponentialCMS.Stub, &send_json(&1, 200, fixture("content.json")))
    test = self()
    id = "exponentialcms-#{inspect(test)}"

    :telemetry.attach_many(
      id,
      [[:exponentialcms, :request, :start], [:exponentialcms, :request, :stop]],
      fn event, measurements, metadata, _config ->
        send(test, {event, measurements, metadata})
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach(id) end)

    assert {:ok, _content} = API.get_content(client(token: "expk_secret"), 57)

    assert_received {[:exponentialcms, :request, :start], _measurements,
                     %{operation: "getContent", url: url}}

    assert url == "https://www.example.com/api/content/v1/content/57"

    assert_received {[:exponentialcms, :request, :stop], %{duration: duration},
                     %{result: :ok, status: 200, client: client}}

    assert is_integer(duration)
    refute inspect(client) =~ "expk_secret"
  end
end
