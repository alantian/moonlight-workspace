# shellcheck shell=bash
# Parse the legacy PowerShell tag or the hash-pinned x64 asset map. Never
# run the checkout's setup script to discover what it would download.
qt_windows_deps() {
    awk -F '"' '
        /^[[:space:]]*\$Tag[[:space:]]*=/ && $2 ~ /^v[0-9]+$/ { tag=$2; count++ }
        $2 ~ /^https:\/\/github\.com\/moonlight-stream\/moonlight-qt-deps\/releases\/download\/v[0-9]+\/Windows-x64\.zip$/ {
            if (length($4) != 64 || $4 !~ /^[0-9a-fA-F]+$/) exit 1
            n=split($2, parts, "/")
            tag=parts[n-1]; digest=tolower($4); count++
        }
        END { if (count != 1) exit 1; print tag, digest }
    ' "$1"
}
