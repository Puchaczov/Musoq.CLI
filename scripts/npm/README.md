# Musoq on npm

Musoq is a SQL command-line tool for querying files and other data sources.

Use Node.js 22.14 or newer and npm 11.

```sh
npm install -g @musoq/cli
musoq --version
musoq --help
```

To remove the installed program, run `npm uninstall -g @musoq/cli`. Musoq stores its
per-user settings, datasources, and caches separately.

The npm packages support Windows x64, Linux x64 (glibc), Alpine x64 (musl), and
Linux ARM64 (glibc, build-only qualification). Install with optional
dependencies enabled so npm can select the native CLI for your platform.

See the [Musoq CLI repository](https://github.com/Puchaczov/Musoq.CLI) for
installation details and the [user manual](https://puchaczov.github.io/Musoq.Website/manual/latest/).
