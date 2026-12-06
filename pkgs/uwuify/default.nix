# uwuify with transformation 3 (l and r become w) removed. The word
# replacements, nya-ify, stutter and emoji passes stay exactly as upstream
# ships them; the crate is abandoned at 0.2.2 with no flags for this, so a
# source patch is the only lever. Lowercasing stays: the same pass did that
# too, and dropping it would change every other transformation's output.
#
# The patch also updates the crate's own test expectations, so the build's
# check phase (doCheck stays on) proves the remaining passes still behave.
# Rule 3 is lossy, so no post-processing pipe could undo it afterwards.
{ pkgs }:
assert pkgs.uwuify.version == "0.2.2";
pkgs.uwuify.overrideAttrs (old: {
  patches = (old.patches or [ ]) ++ [ ./no-lrw.patch ];
})
