# ethpq-compile-check

Parallel Lean compile + axiom check for already-open ethPQ PR bundles.
No credentials: only the default read-only GITHUB_TOKEN reads public PR
artifacts. Unpublished drafts are never sent here.

Trigger:
gh workflow run compile-bundle.yml --repo chongqianli7/ethpq-compile-check \
  -f 'prs=[{"repo":"MuncleUscles/pq-theory","pr":1766}]'

First run builds the pinned stack (~50 min) and caches olean trees (3.2GB);
cache-hit runs finish in ~2-3 min per bundle, matrix-parallel.
