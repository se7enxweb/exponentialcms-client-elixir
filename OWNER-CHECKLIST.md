# Owner checklist: Hex for exponentialcms_client

The release workflow (`.github/workflows/release.yml`) already turns every tag `v<version>` into a GitHub release with
the Hex package attached. Hex has no trusted publishing: the job `Hex and HexDocs` publishes with an API key in the
repository secret `HEX_API_KEY`, and skips itself while that secret is not set. It never publishes a version that is
on Hex already. The package name `exponentialcms_client` was free on hex.pm on 2026-12-16.

**State (2026-12-16): waiting for the owner.** 0.0.1 is a GitHub release; Hex is skipped until the key is set.

## 1. The account (hex.pm)

1. Sign up at <https://hex.pm/signup> with the address that is to own the package (or use an existing account), and
   confirm the address.
2. Switch on two-factor authentication (Dashboard, Security).
3. Optional: an organization (Dashboard, Organizations) is only for private packages, and costs money; a public
   package is owned by accounts, so it is not needed. More owners are added after the first publish (step 4).

## 2. The API key

Dashboard, **Keys**, **Generate key**: name `exponentialcms-client-elixir release`, permission **API**, scope
**write** (`api:write`). Copy the key once; hex.pm does not show it again.

Keep a copy root-only on the servers, as the other registry keys are kept:

```sh
install -d -m 0700 /root/.config/hex
install -m 0600 /dev/stdin /root/.config/hex/exponentialcms-publish.key   # paste the key, then Ctrl-D
```

## 3. The repository secret

```sh
gh secret set HEX_API_KEY -R se7enxweb/exponentialcms-client-elixir < /root/.config/hex/exponentialcms-publish.key
```

(or GitHub, the repository, **Settings**, **Secrets and variables**, **Actions**, **New repository secret**.)

## 4. Publish the versions released before

Actions, **Release**, **Run workflow**, tag `v0.0.1` (and every later tag released before step 3). The GitHub job sees
the release exists and leaves it unchanged; the Hex job runs `mix hex.publish --yes`, which publishes the package and
its documentation: <https://hex.pm/packages/exponentialcms_client>, <https://hexdocs.pm/exponentialcms_client>. Every
later tag is published by itself.

## Afterwards

- More owners: `mix hex.owner add exponentialcms_client <email or username>`, so the package does not depend on one
  account.
- A key that leaked: revoke it on hex.pm (Dashboard, Keys), generate a new one and repeat step 3.
