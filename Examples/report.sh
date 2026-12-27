#!/bin/sh
# A local-only example for Tinymand's reported output folder.
set -eu
: "${TINYMAND_RESULT_DIR:?Choose a reported output folder in Tinymand}"
: "${TINYMAND_RESULT_FILE:?Start this example from Tinymand}"
name="report-$(date +%Y%m%d-%H%M%S).txt"
set -C
printf 'Example report generated at %s\n' "$(date)" > "$TINYMAND_RESULT_DIR/$name"
printf '%s\n' "$name" > "$TINYMAND_RESULT_FILE"
