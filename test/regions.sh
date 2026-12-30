set -eu
flags=(-fno-code -v0 -XGHC2021 -XGADTs -XLambdaCase)
examples=(test/compile-fail/*.hs)
# Positive control. A missing instance or ambiguous command type must not
# accidentally make the negative test pass. Change only a temporary copy.
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cp -R src "$scratch/"
chmod -R u+w "$scratch/src"
sed -i '/^type role Region /d' "$scratch/src/Tilde/Quake.hs"
ghc "${flags[@]}" -i"$scratch/src" "${examples[@]}"
echo "escapes typecheck without the nominal annotation"
for example in "${examples[@]}"; do
  if diagnostic=$(ghc "${flags[@]}" -isrc "$example" 2>&1); then
    echo "unexpected escape in $example" >&2
    exit 1
  fi
  echo "$diagnostic" | grep -q "Couldn't match" && echo "$diagnostic" | grep -q 'coerce' ||
    { echo "$diagnostic" >&2; exit 1; }
  echo "rejected $example"
done
