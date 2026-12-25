# Linked worktrees use the primary checkout's SDKs and download caches.
# Generated libraries, extracted sources and build output stay in each checkout.
$project = Split-Path -Parent $PSScriptRoot
if (Test-Path -LiteralPath "$project/.git" -PathType Leaf) {
    $common = git -C $project rev-parse --path-format=absolute --git-common-dir
    if ($LASTEXITCODE) { throw 'Cannot resolve the shared Git directory.' }
    if ((Split-Path -Leaf $common) -eq '.git') {
        $project = Split-Path -Parent $common
    }
}
Join-Path $project '.tools'
