#!/bin/bash
# verify.sh — runs what CI runs, on this machine, and prints one line per step.
#
#   tools/verify.sh                 every step: kit, mac, ios, public
#   tools/verify.sh mac ios         only the steps you name
#
# kit     LivePhotoKit unit tests (swift test)
# mac     regenerate the Mac project, build the app and run its tests (unsigned, like CI)
# ios     regenerate the iPhone project and build it for the simulator (unsigned)
# public  tools/check-public.sh: no brands, no personal strings, no huge files
#
# Full logs: build/verify/<step>.log. Exit code 1 if any step failed.
set -u
cd "$(git rev-parse --show-toplevel)" || exit 2
root=$(pwd)
logs="$root/build/verify"; mkdir -p "$logs"
steps=("$@"); [ ${#steps[@]} -eq 0 ] && steps=(kit mac ios public)
command -v xcodegen >/dev/null || { echo "xcodegen is missing: brew install xcodegen"; exit 2; }
failed=0

summary() { # pull the line that says how it went out of a log
  case $1 in
    kit|mac) grep -E "Executed [0-9]+ tests?, with [0-9]+ failures?" "$logs/$1.log" | tail -1 | sed -E 's/^.*(Executed)/\1/' ;;
    ios) grep -E "\*\* BUILD (SUCCEEDED|FAILED) \*\*" "$logs/$1.log" | tail -1 ;;
    public) tail -1 "$logs/$1.log" ;;
  esac
}

for step in "${steps[@]}"; do
  t0=$SECONDS
  case $step in
    kit) (cd Packages/LivePhotoKit && swift test) > "$logs/kit.log" 2>&1 ;;
    mac) (xcodegen && xcodebuild test -project Velvane.xcodeproj -scheme Velvane -destination 'platform=macOS' \
            -derivedDataPath build/verify/mac CODE_SIGNING_ALLOWED=NO) > "$logs/mac.log" 2>&1 ;;
    ios) (cd iOS && xcodegen && xcodebuild -project VelvanePhone.xcodeproj -scheme VelvanePhone -sdk iphonesimulator \
            -destination 'generic/platform=iOS Simulator' -derivedDataPath ../build/verify/ios CODE_SIGNING_ALLOWED=NO build) \
            > "$logs/ios.log" 2>&1 ;;
    public) tools/check-public.sh > "$logs/public.log" 2>&1 ;;
    *) echo "unknown step: $step (use kit, mac, ios, public)"; exit 2 ;;
  esac
  code=$?
  if [ $code -eq 0 ]; then result=ok; else result=FAILED; failed=1; fi
  printf '%-7s %-7s %4ss  %s\n' "$step" "$result" $((SECONDS - t0)) "$(summary "$step")"
  if [ $code -ne 0 ]; then grep -E "error:|failed|FAIL" "$logs/$step.log" | head -5 | sed 's/^/        /'; fi
done
exit $failed
