# Ring interaction snapshot

The adjacent `ring-interaction-v1.mjs` is an exact GPL-3.0-only source snapshot
from the Ring owner, not a second editable implementation. The adjacent JSON
pins its reviewed source commit, path and SHA-256. See the upstream Ring
provenance and pull request recorded there.

Change geometry, hit-testing or keyboard traversal in Pentad Ring first. After
review, copy the exact committed source from the owner into this directory and
update the pin. The regression test checks the digest and that the Shell uses the
same exported functions. Both source and pin are in the Shell repository, so
builds and runtime need no network, package manager or standalone Ring install.
The Shell adapter owns action registration, configuration, localization, drop
routing, compositor capabilities, permissions and execution.
