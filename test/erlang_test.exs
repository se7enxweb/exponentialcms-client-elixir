defmodule ExponentialCMS.ErlangTest do
  use ExUnit.Case, async: true

  import ExponentialCMS.TestSupport

  test "the facade takes Erlang terms and gives plain maps" do
    Req.Test.stub(ExponentialCMS.Stub, fn conn ->
      assert URI.decode_query(conn.query_string) == %{
               "lang" => "ger-DE",
               "limit" => "2",
               "sort" => "NAME"
             }

      send_json(conn, 200, fixture("page.json"), [{"etag", ~s("p2")}])
    end)

    {:ok, client} =
      :exponentialcms.new(~c"https://www.example.com/api/content/v1", %{
        req_options: [plug: {Req.Test, ExponentialCMS.Stub}]
      })

    assert {:ok, page, meta} =
             :exponentialcms.list_children_with_meta(client, 2, [
               {:lang, ~c"ger-DE"},
               {:limit, 2},
               {:sort, :name}
             ])

    refute Map.has_key?(page, :__struct__)
    assert page.total == 42
    assert [%{name: "Hello", published: "2026-12-04T10:00:00Z"} = first | _rest] = page.items
    refute Map.has_key?(first, :__struct__)
    assert meta.etag == ~s("p2")
  end

  test "errors are maps" do
    Req.Test.stub(ExponentialCMS.Stub, &send_problem(&1, 404, "not_found"))

    {:ok, client} =
      :exponentialcms.new("https://www.example.com/api/content/v1",
        req_options: [plug: {Req.Test, ExponentialCMS.Stub}]
      )

    assert {:error, %{reason: :api, status: 404, problem: %{code: :not_found}} = error} =
             :exponentialcms.get_content(client, 999)

    refute Map.has_key?(error, :__exception__)
    assert {:error, %{reason: :invalid_argument}} = :exponentialcms.new("nope")
  end
end
