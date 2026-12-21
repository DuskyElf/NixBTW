# Packages are jailed as far as possible, and every exception is justified in its module

Apps go through the jail wrapper in `lib/jail.nix`, which adds the `xdg-app` combinator and joins the wrapper with the real package so the store reference still resolves to the jailed entry point. The default is a jail with only the paths and access its combinators grant. Exceptions are deliberate and recorded where they happen: git was unjailed because the jail made it slow, and Orca is installed plain because it spawns coding agents and the tools they call across the home directory, which a jail would break. A jail that costs more than it protects is removed, not worked around.

## Consequences

- A new app starts jailed, and unjailing it requires naming the breakage or cost it avoids.
- The combinators in `lib/jail.nix` are the shared vocabulary for grants, so per-app modules state permissions rather than re-deriving wrapper shapes.
- Sandboxed commands stay sandboxed. Widening a trust boundary to make a job easier is not an accepted fix.
