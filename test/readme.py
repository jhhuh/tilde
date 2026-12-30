"""Check that the README quotes declarations from the source files it links."""
from pathlib import Path
import re


readme = Path("README.md").read_text()
sources = {Path(link) for link in re.findall(r"\]\((src/[^)]+\.hs)\)", readme)}
modules = [path.read_text() for path in sources]
excerpts = re.findall(r"^```haskell\n(.*?)^```$", readme, re.MULTILINE | re.DOTALL)
if not excerpts:
    raise SystemExit("No Haskell declarations found in README.md")
for excerpt in excerpts:
    if not any(excerpt in module for module in modules):
        raise SystemExit(f"README.md differs from its linked sources\n{excerpt}")
print(f"{len(excerpts)} declarations checked against {len(sources)} linked modules")
