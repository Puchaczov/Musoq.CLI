# Musoq CLI privacy policy

Last reviewed on 15 December 2026 for releases 0.40.1 and 0.40.5.

This policy covers the Musoq CLI and embedded server distributed by
[Puchaczov](https://github.com/Puchaczov/Musoq.CLI). It describes the data the
software handles on your computer and when other services may receive it.

**SQL can remain on disk after a query finishes.** A failed query can leave
copies in several places. Avoid putting passwords, access tokens or sensitive
personal information in SQL literals, file names or command arguments.

## What happens when you run a query

The CLI uses a local server to execute queries. Depending on the query and
the data sources you select, it can read file contents and paths, database
records, repository metadata, system information or data from other programs.
This material may identify you or other people. The engine processes SQL,
parameters and intermediate values to produce results or explain errors.

You can run local queries without a hosted Musoq account. The reviewed
versions do not require sending local queries or results to the publisher for
analytics. A local query can still invoke a plugin or function that uses the
network. Your shell, terminal, calling application and redirected output may
also keep copies of commands or results.

The server listens on localhost by default. Keep it on a trusted machine.
If you change its bind address, other machines may be able to reach it.
Enabling Model Context Protocol (MCP) lets connected clients invoke tools and
receive their results. Check how those clients handle data before connecting
them, especially if they use a remote model.

## What can remain on your computer

| Record | Purpose and contents | Retention |
| --- | --- | --- |
| Query history | Ordinary CLI queries can append SQL text, timestamps, status, duration, row counts and error messages to `query_logs.csv`. | Treat this file as persistent until you remove it. |
| Failure archive | Files in `query_failures` can contain the failed SQL, diagnostic messages and exception details for later inspection. | The archive prunes records using default limits of 30 days and 1 GiB. Cleanup runs when the archive is active, so files can remain longer while Musoq is stopped. |
| Diagnostic logs | Daily server logs can include file paths, error messages and parts of a query. Some operations also generate traces. | Log rotation is separate from failure pruning. Check the log directory for remaining files. |
| Settings and plugins | Settings files can contain local variables, service addresses and credentials you enter. Installed plugins and registry caches support future runs. | These can persist across restarts and upgrades. Remove unwanted settings, plugins and caches separately. |
| Temporary and compiled files | Query execution can cache compiled code or write buffered output to temporary storage. | Files can survive a run, especially after interruption. |
| Datasource and documentation caches | Downloaded packages, extracted code, local imports, registry records and offline help can identify installed software, repositories and versions. | These files can remain after a restart. Removing downloads or registry records may prevent offline installation. |
| Investigations | Workspaces can preserve supplied inputs, captured rows, evidence, revision history and reports. | Workspaces and exported copies remain wherever you save them until removed. |
| Watch | Durable watches can retain definitions, state and data for comparison or replay. | Retention depends on the watch configuration. Stopping a watch can leave state and exported bundles behind. |

The failure archive limits apply **only to that archive**. Removing a failure
record does not clear the same SQL from query history, logs or exports.

Treat settings, local history and diagnostic files as sensitive. Directly
entered values can be stored in readable JSON. Debug logging can include
setting values. Limit access to these files using your operating system's
permissions and review them before sharing a diagnostic report.

## When information can leave your computer

- **Installation and downloads.** Installing through WinGet, npm or the
  installation scripts involves the package service or release host. Looking
  up or downloading plugins, dependencies and specifications can contact
  GitHub, a configured registry or another package service. The service can
  receive your IP address, the requested resource and any authentication
  information used for that request.
- **Data sources.** A connector can send requests, query parameters and
  credentials to the database, API or daemon you select. For example, GitHub
  and Jira integrations contact their respective service endpoints. Some
  source analysis features can retrieve package metadata from NuGet.
- **Models and external tools.** When you use model-assisted features, the
  selected tool or endpoint can receive prompts and relevant content such as
  text, images or log samples. A local model runner and a hosted provider
  such as OpenAI can have different data practices. Check the configured
  endpoint and tool before supplying sensitive material.
- **Extensions.** Installed plugins can run code with the access available
  to the process. They can read inputs and configuration, write their own
  files and communicate with other services. Review a plugin's source or
  privacy terms before trusting it with your data.

Each external service controls its own retention and deletion. Deleting a
local copy cannot recall data already sent to another system.

## How to find and remove local records

1. Finish any work you need to keep. Stop your watches and run
   `musoq quit --wait 20` for the relevant server before changing its files.
2. Check the Musoq home directory, normally `%USERPROFILE%\.musoq` on Windows
   or `~/.musoq` on Linux. Remove unwanted `query_logs.csv` files and
   individual JSON records in `query_failures`. Check any custom history
   location as well. In these releases, `musoq set log-path` can report
   success while queries still go to the original CSV.
3. Check your local application data directory for Musoq settings and logs.
   On Windows, check `%LOCALAPPDATA%\Musoq`, including `Logs` and
   `appsettings*.json`. Review local variables, plugin configuration and
   any custom paths. An installation with its own state directory can keep
   home, configuration, logs, temporary files and caches there instead.
4. Review investigation folders, watch state, exported results, backups and
   temporary files separately. Remove only files you recognize as belonging
   to the work you intend to delete. Removing settings or state can prevent
   you from resuming work.

Uninstalling the executable can leave user data behind. The
[installation script removal options](README.md#remove-the-musoq-cli) target
specific directories. On Windows, script purge covers the roaming
`%APPDATA%\Musoq` directory and the user's `.musoq` directory. Check
`%LOCALAPPDATA%\Musoq` separately even after a purge.

## What changes in the next build

The following changes are under development. The instructions above still
apply to **0.40.1 and 0.40.5**. In those versions, debug logging during a
settings update can include the value being saved. Treat existing diagnostic
logs as sensitive. The updated settings writer omits raw and parsed values
from those messages. This does not erase older logs or redact SQL elsewhere.

Use `musoq set query-log-path <file-or-existing-directory>` to change the CSV
used by subsequent history reads and writes. A directory selects
`query_logs.csv` inside it. The older `log-path` name remains an alias.
`musoq clear query-log-path` falls back to the home `appsettings.local.json`
value when present, then to the default CSV. The independent
`musoq set diagnostic-log-path <directory>` and `musoq clear diagnostic-log-path`
take effect on the next server start. Previous files and failure archives
remain in place.

The new default cache roots are `%LOCALAPPDATA%\Musoq\Cache` on Windows,
`$XDG_CACHE_HOME/musoq` or `~/.cache/musoq` on Linux and
`~/Library/Caches/Musoq` on macOS. An installation-scoped instance keeps its
own cache. Configured paths can differ. Musoq can reuse verified downloads
and registry records from the older home cache. Compiled artifacts may
contain SQL literals. Check legacy temporary directories separately.

Use `musoq cache list` and `musoq cache purge all --dry-run` to inspect
persistent entries and estimate removable bytes. The report excludes
in-memory caches. Omit `--dry-run` to remove eligible files. Local imports,
active shadow copies and unverified files can remain. Queries may need to
compile again. Cache cleanup leaves history, settings, diagnostic logs,
failure records, installed plugins, watches and investigation data in place.

The updated Windows removal script in this checkout extends `-Purge` to
recognized settings, logs and eligible caches in the default local application
directory and verified legacy artifacts under `%TEMP%\Server`. It can leave
unrecognized files, custom locations and separate instances behind.
Review warnings and check those locations yourself. The two original purge
directories described above are still removed in full.

## Questions and changes

For general questions or corrections, use the
[Musoq CLI issue tracker](https://github.com/Puchaczov/Musoq.CLI/issues).
Issues are public. Use synthetic examples and leave out personal data,
credentials, private queries and raw logs. The review date and release
numbers above identify the versions this policy describes.
