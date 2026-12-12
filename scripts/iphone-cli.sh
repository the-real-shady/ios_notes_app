#!/bin/bash
set -euo pipefail

if [[ $# -lt 2 || $# -gt 5 ]]; then
    echo "Usage: bash scripts/iphone-cli.sh DEVICE_UDID COMMAND [MODEL_ID|CONTROL|SCREENSHOT_PATH] [DUTY_PERCENT|PROMPT] [MAX_TOKENS]" >&2
    exit 2
fi

device="$1"
command="$2"
shift 2
if [[ $# -eq 3 && "$command" != model-prompt ]]; then
    echo "Only model-prompt accepts a token limit." >&2
    exit 2
fi
if [[ $# -eq 2 && "$command" != model-bench-adaptive && "$command" != model-prompt ]]; then
    echo "Only model-bench-adaptive and model-prompt accept a second argument." >&2
    exit 2
fi
case "$command" in
    photo-e2e)
        command=scan
        case "${1:-1}" in
            1) set -- --photo-e2e --ocr-save ;;
            2) set -- --photo-e2e --ocr-save --two-pages ;;
            *) echo "Choose 1 or 2 sample pages." >&2; exit 2 ;;
        esac
        ;;
    screenshot)
        [[ $# -eq 1 ]] || { echo "Pass the screenshot output path." >&2; exit 2; }
        exec xcrun devicectl device capture screenshot --device "$device" --destination "$1"
        ;;
    click)
        [[ $# -eq 1 ]] || { echo "Pass a control name." >&2; exit 2; }
        case "$1" in
            scan.review|scan.photo|block.select|block.formula|block.merge|block.apply|block.done|block.open|block.read|block.keep|block.previous|block.next|block.zoom|note.text|note.original|note.structure|note.edit|note.cancel|note.back|block.stop|scan.example|scan.recognize|scan.save|library|study|study.deck.first|study.session|settings|scan|models|done|note.first|model.load.1.7b|model.load.2b|model.check|model.unload) ;;
            *) echo "Unknown control: $1" >&2; exit 2 ;;
        esac
        exec xcrun devicectl device notification post --device "$device" --name "online.nandt.konspekt.cli.$1"
        ;;
    controls|library|study|study-deck|study-session|settings|scan|models)
        if [[ $# -ne 0 ]]; then
            echo "This command does not accept a model ID." >&2
            exit 2
        fi
        ;;
    model-load|model-check|model-bench|model-bench-adaptive) ;;
    model-scan-bench)
        [[ $# -eq 1 && -n "$1" ]] || { echo "Pass a PNG filename prefix." >&2; exit 2; }
        ;;
    model-prompt)
        [[ $# -ge 2 && -n "$2" ]] || { echo "Pass a model ID and a prompt." >&2; exit 2; }
        ;;
    *) echo "Unknown command: $command" >&2; exit 2 ;;
esac

options=(--device "$device" --terminate-existing)
case "$command" in
    model-load|model-check|model-bench|model-bench-adaptive|model-prompt|model-scan-bench) options+=(--console) ;;
esac
exec xcrun devicectl device process launch "${options[@]}" online.nandt.konspekt -- --konspekt "$command" "$@"
