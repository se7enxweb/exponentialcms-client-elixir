defmodule ExponentialCMS.ClientTest do
  use ExUnit.Case, async: true

  alias ExponentialCMS.Client

  test "new keeps the settings and trims the base URL" do
    client =
      Client.new(" https://www.example.com/api/content/v1/ ", language: "eng-GB", timeout: 5_000)

    assert client.base_url == "https://www.example.com/api/content/v1"
    assert client.language == "eng-GB"
    assert client.timeout == 5_000
  end

  test "new refuses what is not an http address and unknown options" do
    assert_raise ArgumentError, fn -> Client.new("ftp://example.com/api") end
    assert_raise ArgumentError, fn -> Client.new("not a url") end

    assert_raise ArgumentError, ~r/unknown options/, fn ->
      Client.new("https://example.com", nope: 1)
    end
  end

  test "inspect hides the token" do
    client = Client.new("https://example.com/api/content/v1", token: "expk_secret")
    refute inspect(client) =~ "expk_secret"
  end
end
