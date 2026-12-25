# Publish the kernel and the nvidia module to the signed cache, and verify the rest is upstream

Superseded by [0013](0013-one-daily-ci-workflow-commit-last.md): kernel and driver paths are heavy compilations in the one daily release.

The signed cache carries five published paths instead of the full closure: the kernel's four outputs (out, modules, dev, and configfile) plus the out-of-tree nvidia module built against that kernel. The remaining paths were already on cache.nixos.org at identical store paths and republishing them produced seventy unsigned copies this machine trusts. The nvidia module is the exception upstream can never hold, because it compiles against this kernel's dev output, which exists only in the run that builds the kernel. The driver is the stock 620.73.04 from 26.11, whose userspace half substitutes from cache.nixos.org; only the out-of-tree kernel module, built against our kernel, is published to the signed cache. The build checks the full closure against upstream and fails if a pinned rev ever ships something upstream lacks, then uploads the published nars as GitHub release assets (a branch cannot hold files over 100 MB and a Pages site cannot hold the closure) while gh-pages serves only the narinfos with URLs rewritten to those assets. Only the newest two kernel releases are kept, gh-pages is rebuilt from what survives on every run, and a `PACKAGED` manifest uploaded last, compared against every path this run would publish, makes a kernel build at most once.

## Consequences

- A stale narinfo can never point at a pruned nar, because the site is rebuilt from surviving releases rather than appended to.
- Pruning keeps one generation of rollback. Deleting the release a running generation needs would turn rollback into a local build, so the retention default is two, not one.
- The served narinfo is verified after deploy: right path, our signer, and a nar size matching the release asset, without downloading the nar.
