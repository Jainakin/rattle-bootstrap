# rattle-bootstrap

An unofficial GitHub Actions build of the Rattle compiler from [anthropics/rattle](https://github.com/anthropics/rattle), pinned to commit [`3237c14`](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56).

This repository holds no upstream source. Each job fetches that commit and runs the same steps as upstream's `rattle/bootstrap.sh`, split so that each job stays under the 6-hour limit.

| Job | What it does |
|---|---|
| Stage 0 | Builds AnTT with Cargo (Rust nightly-2026-08-15, musl) and collects license notices |
| Stage 1 front end | Runs AnTT's front end. Up to four slots of 4.5 hours; each resumes from the last one's finished results |
| Stage 1 assembly | Assembles the first compiler |
| Stages 2 to 4 | Rebuild the compiler with itself |
| Stage 5 | Rebuilds once more, requires stages 4 and 5 to match byte for byte, and publishes a release |

The workflow only runs on standard `ubuntu-24.04` runners in a public repository.

## Download

```sh
base=https://github.com/Jainakin/rattle-bootstrap/releases/download/v0-bootstrap-3237c14
curl -fLO "$base/rattle" -fLO "$base/rattle.sha256"
sha256sum -c rattle.sha256 && chmod +x rattle
```

## License

Rattle is Copyright 2026 Anthropic PBC and licensed under Apache-2.0. The release includes `rattle-notices.tar.gz` with the licenses and notices for everything linked into the binary. This project is not affiliated with or endorsed by Anthropic.
