# `russetleaf-infra`

The infrastructure repo of the RussetLeaf project: the OpenTofu code for every environment, one folder per environment in `envs/` (the AWS accounts, Cloudflare, GitHub, the on-premises cluster), with shared modules.

The project's documentation, plans and architecture decisions are published at [docs.russetleaf.dev](https://docs.russetleaf.dev/) from the [russetleaf-docs](https://github.com/russetleaf/russetleaf-docs) repo, which also lists every RussetLeaf repo.

## Working in this repo

The conventions and checks are in [`AGENTS.md`](AGENTS.md). Install the hooks once per clone:

```bash
pre-commit install
vale sync
```

## License

Licensed under the GNU General Public License v3.0: see [`LICENSE`](LICENSE). The one exception is the RussetLeaf **name and logo**, which are reserved and kept only in `brand/` folders ([ADR 1049](https://docs.russetleaf.dev/phase-1-russetleaf-dev/adr/1049-licensing/)).
