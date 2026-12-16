defmodule ExponentialCMS.MixProject do
  use Mix.Project

  @version "0.0.1"
  @source_url "https://github.com/se7enxweb/exponentialcms-client-elixir"

  def project do
    [
      app: :exponentialcms_client,
      version: @version,
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description:
        "Client of the Exponential CMS content REST API, generated from the kernel's headless contract (OpenAPI 3.1).",
      package: package(),
      docs: docs(),
      name: "ExponentialCMS",
      source_url: @source_url,
      homepage_url: @source_url,
      dialyzer: [
        plt_add_apps: [:mix, :ex_unit],
        plt_local_path: "priv/plts",
        plt_core_path: "priv/plts",
        flags: [:error_handling, :extra_return, :missing_return, :underspecs]
      ]
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:req, "~> 0.7.3"},
      {:jason, "~> 1.4"},
      {:telemetry, "~> 1.2"},
      {:plug, "~> 1.14", only: :test},
      {:bypass, "~> 2.1", only: :test},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false}
    ] ++ otp26_test_deps()
  end

  # Bypass runs on Cowboy; cowlib 2.20 and later use maybe expressions, which Erlang/OTP 26 does not compile.
  defp otp26_test_deps do
    if String.to_integer(System.otp_release()) < 27 do
      [
        {:cowboy, "~> 2.14.0", only: :test, override: true},
        {:cowlib, "~> 2.18.0", only: :test, override: true}
      ]
    else
      []
    end
  end

  defp package do
    [
      licenses: ["MIT", "LGPL-2.1-or-later", "GPL-2.0-or-later"],
      links: %{
        "GitHub" => @source_url,
        "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md",
        "Exponential" => "https://github.com/se7enxweb/exponential"
      },
      files:
        ~w(lib schema mix.exs README.md CHANGELOG.md LICENSING.md LICENSE-MIT LICENSE-LGPL-2.1-or-later
                LICENSE-GPL-2.0-or-later .formatter.exs)
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: ["README.md", "CHANGELOG.md", "LICENSING.md"],
      groups_for_modules: [
        Client: [
          ExponentialCMS,
          ExponentialCMS.API,
          ExponentialCMS.Client,
          ExponentialCMS.Response,
          ExponentialCMS.Meta,
          ExponentialCMS.Error,
          ExponentialCMS.DecodeError
        ],
        Erlang: [:exponentialcms],
        Models: ~r/^ExponentialCMS\.Models\./
      ]
    ]
  end
end
