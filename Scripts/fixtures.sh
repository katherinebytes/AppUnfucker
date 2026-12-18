#!/bin/zsh
# A real two-hop dependency chain plus a one-version framework without its public links.
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build/libraries
cd build/libraries
tools=(xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min=13.0)
echo 'int leaf(void) { return 42; }' > leaf.c
echo 'extern int leaf(void); int branch(void) { return leaf(); }' > branch.c
echo 'extern int branch(void); int main(void) { return branch() == 42 ? 0 : 1; }' > tree.c
echo 'extern int leaf(void); int main(void) { return leaf() == 42 ? 0 : 1; }' > fruit.c
"$tools[@]" -dynamiclib -install_name @loader_path/libLeaf.dylib leaf.c -o libLeaf.dylib
"$tools[@]" -dynamiclib -install_name @rpath/libBranch.dylib branch.c libLeaf.dylib -o libBranch.dylib
"$tools[@]" tree.c libBranch.dylib -Wl,-rpath,@executable_path/../Frameworks -o Tree
"$tools[@]" -dynamiclib -install_name @rpath/Fruit.framework/Fruit leaf.c -o Fruit
"$tools[@]" fruit.c Fruit -Wl,-rpath,@executable_path/../Frameworks -o Orchard
