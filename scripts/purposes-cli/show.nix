lib:
# show turns a value into JSON-safe data. Derivations, paths and functions become marked
# objects. maxDepth and maxAttrs keep a reference into a package set from walking it all.
{
  maxDepth ? 12,
  maxAttrs ? 500,
}:
let
  show =
    depth: v:
    let
      t = builtins.tryEval v;
      x = t.value;
    in
    if !t.success then
      { "$error" = true; }
    else if lib.isDerivation x then
      let
        out = builtins.tryEval x.outPath;
      in
      { "$drv" = if out.success then builtins.unsafeDiscardStringContext out.value else x.name or "?"; }
    else if builtins.isFunction x then
      { "$function" = true; }
    # toJSON calls __toString and reads outPath, so these sets must not be walked attribute by
    # attribute (the walk would replace __toString with a non-function). Home Manager's gvariant
    # values are such sets.
    else if builtins.isAttrs x && x ? __toString then
      let
        s = builtins.tryEval (toString x);
      in
      if s.success then builtins.unsafeDiscardStringContext s.value else { "$error" = true; }
    else if builtins.isAttrs x && x ? outPath then
      show (depth + 1) x.outPath
    else if builtins.isPath x then
      { "$path" = toString x; }
    else if builtins.isString x then
      builtins.unsafeDiscardStringContext x
    else if depth > maxDepth then
      { "$deep" = true; }
    else if builtins.isList x then
      map (show (depth + 1)) x
    else if builtins.isAttrs x then
      if builtins.length (builtins.attrNames x) > maxAttrs then
        { "$large" = builtins.length (builtins.attrNames x); }
      else
        lib.mapAttrs (_: show (depth + 1)) x
    else
      x;
in
show 0
