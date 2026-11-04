# Building the research notes site

From the workspace root, install the MkDocs dependency and preview the site:

```sh
python -m pip install -r docs/requirements.txt
python -m mkdocs serve
```

Build the static site with:

```sh
python -m mkdocs build
```

MkDocs reads `mkdocs.yml` from the workspace root and uses `docs/` as its source directory. The generated site is written to `site/`.
