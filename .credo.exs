%{
  configs: [
    %{
      name: "default",
      files: %{
        included: ["lib/", "test/", "examples/"],
        excluded: [~r"/_build/", ~r"/deps/"]
      },
      strict: true
    }
  ]
}
