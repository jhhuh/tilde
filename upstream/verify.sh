# Arguments are the two locked Hackage source tarballs from nixpkgs.
set -eu
verify() {
  local archive=$1 dir=$2 name=$3 original=$4 license=$5 module=$6
  tar xzf "$archive"
  patch -d "$dir" -p1 --fuzz=0 < "upstream/$name.patch"
  cmp "$dir/$original" "examples/App/$module.hs"
  cmp "$dir/$license" "upstream/$name.LICENSE"
}
verify "$1" wai-app-static-3.1.9.1 wai-app-static app/warp-static.hs LICENSE Static
verify "$2" scotty-0.22 scotty examples/globalstate.hs examples/LICENSE Scotty
