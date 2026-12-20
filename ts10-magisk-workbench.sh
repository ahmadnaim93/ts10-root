#!/usr/bin/env bash
# TS10 boot patch helper: decrypt -> pause for phone Magisk patch -> AVB resign -> encrypt/verify.
# Never flashes a device. Run in Linux/WSL with Bash 4+, python3, sha1sum, cmp.
#
# Usage:
#   ./ts10-magisk-workbench.sh [work_dir] [source_file] [version_suffix]
#
# Examples:
#   ./ts10-magisk-workbench.sh ~/ts10 ~/ts10/a2191928-8a14-11ec-abc8-13ee0a7bad29
#   ./ts10-magisk-workbench.sh ~/ts10 ~/ts10/a2191928-8a14-11ec-abc8-13ee0a7bad29 v30.6
set -Eeuo pipefail

# Color output (disable if not a terminal)
if [[ -t 1 ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    NC='\033[0m'
else
    RED=''
    GREEN=''
    YELLOW=''
    BLUE=''
    NC=''
fi

fail() { printf '%sERROR: %s%s\n' "$RED" "$*" "$NC" >&2; exit 1; }
info() { printf '\n%s==> %s%s\n' "$BLUE" "$*" "$NC"; }
success() { printf '%sSUCCESS: %s%s\n' "$GREEN" "$*" "$NC"; }
warning() { printf '%sWARNING: %s%s\n' "$YELLOW" "$*" "$NC"; }
need() { command -v "$1" >/dev/null 2>&1 || fail "Missing command: $1"; }
for x in python3 sha1sum sha256sum cmp cp mkdir mktemp git curl; do need "$x"; done
[[ -t 0 ]] || fail 'Run in an interactive terminal; phone patching requires a pause.'

ROOT="${1:-$HOME/ts10}"
ROOT="$(cd "$ROOT" && pwd -P)" || fail 'TS10 work directory not found'
TWT="$ROOT/topwaytool/twt"
AVB="$ROOT/avb/avbtool.py"
KEY="$ROOT/rsa4096_boot.pem"
SOURCE="${2:-$ROOT/a2191928-8a14-11ec-abc8-13ee0a7bad29}"
VERSION_SUFFIX="${3:-}"  # Optional version suffix for output directory (e.g., "v30.6")
[[ "$SOURCE" = /* ]] || SOURCE="$PWD/$SOURCE"
[[ -f "$SOURCE" ]] || fail "Encrypted source not found: $SOURCE"
[[ -x "$TWT" ]] || fail "TopWay Tool not executable: $TWT (run make in topwaytool/)"
[[ -f "$AVB" ]] || fail "AVB tool not found: $AVB"
[[ -f "$KEY" ]] || fail "Signing key not found: $KEY (obtain and verify its provenance first)"

OUT="$ROOT/ts10-root-output${VERSION_SUFFIX:+-$VERSION_SUFFIX}"
[[ ! -e "$OUT" ]] || fail "Output folder already exists: $OUT (rename/move it before a new run)"
mkdir -p "$OUT/verify_source" "$OUT/verify_signed" "$OUT/usb_root"
START_DIR="$PWD"

# Optional: Auto-download missing tools and key
download_tools_if_needed() {
    local changed=false

    # Check and clone topwaytool
    if [[ ! -x "$TWT" ]]; then
        if [[ -d "$ROOT/topwaytool" ]]; then
            warning "topwaytool exists but twt is not executable. Run 'make' in $ROOT/topwaytool"
        else
            printf '%sTopWay Tool not found.%s\n' "$YELLOW" "$NC"
            read -r -p 'Clone topwaytool from GitHub? (y/N): ' response
            if [[ "$response" =~ ^[Yy]$ ]]; then
                info "Cloning topwaytool..."
                git clone https://github.com/mkotyk/topwaytool.git "$ROOT/topwaytool" || fail "Failed to clone topwaytool"
                cd "$ROOT/topwaytool" || fail "Failed to enter topwaytool directory"
                make || fail "Failed to build topwaytool"
                cd "$START_DIR" || fail "Failed to return to start directory"
                success "topwaytool built successfully"
                changed=true
            else
                fail "TopWay Tool required: $TWT (run make in topwaytool/)"
            fi
        fi
    fi

    # Check and clone avbtool
    if [[ ! -f "$AVB" ]]; then
        if [[ -d "$ROOT/avb" ]]; then
            warning "avb directory exists but avbtool.py not found"
        else
            printf '%sAVB tool not found.%s\n' "$YELLOW" "$NC"
            read -r -p 'Clone avbtool from Android source? (y/N): ' response
            if [[ "$response" =~ ^[Yy]$ ]]; then
                info "Cloning avbtool..."
                git clone https://android.googlesource.com/platform/external/avb "$ROOT/avb" || fail "Failed to clone avbtool"
                success "avbtool downloaded successfully"
                changed=true
            else
                fail "AVB tool required: $AVB"
            fi
        fi
    fi

    # Check and download signing key
    if [[ ! -f "$KEY" ]]; then
        printf '%sSigning key not found.%s\n' "$YELLOW" "$NC"
        printf '%sThis key is from: https://github.com/TheGammaSqueeze/UnisocBypass/blob/main/keys/rsa4096_boot.pem%s\n' "$YELLOW" "$NC"
        printf '%sYou MUST verify its fingerprint against your stock boot image before using.%s\n' "$YELLOW" "$NC"
        read -r -p 'Download the signing key? (y/N): ' response
        if [[ "$response" =~ ^[Yy]$ ]]; then
            info "Downloading rsa4096_boot.pem..."
            curl -fL -o "$KEY" https://raw.githubusercontent.com/TheGammaSqueeze/UnisocBypass/main/keys/rsa4096_boot.pem || fail "Failed to download signing key"
            success "Signing key downloaded to $KEY"
            warning "Please verify its SHA1 fingerprint against your stock boot image's embedded public key"
            changed=true
        else
            fail "Signing key required: $KEY (obtain and verify its provenance first)"
        fi
    fi

    # Re-check after potential downloads
    [[ -x "$TWT" ]] || fail "TopWay Tool not executable: $TWT"
    [[ -f "$AVB" ]] || fail "AVB tool not found: $AVB"
    [[ -f "$KEY" ]] || fail "Signing key not found: $KEY"

    if [[ "$changed" == true ]]; then
        success "Tools setup complete"
    fi
}

download_tools_if_needed

info '1/7 Back up and decrypt the firmware boot component'
cp -p -- "$SOURCE" "$OUT/$(basename "$SOURCE").stock"
"$TWT" -c decrypt -s "$SOURCE" -d "$OUT/boot.img"
python3 "$AVB" info_image --image "$OUT/boot.img" > "$OUT/stock-avb-info.txt"
cat "$OUT/stock-avb-info.txt"

# Read AVB values from *this* boot image, never assume the TS10 sample values apply.
python3 - "$OUT/stock-avb-info.txt" "$OUT/metadata.txt" <<'PY'
import re,sys
text=open(sys.argv[1],encoding='utf-8').read()
patterns={
 'PARTITION_SIZE':r'^Image size:\s*(\d+) bytes\s*$',
 'ALGORITHM':r'^Algorithm:\s*(\S+)\s*$',
 'KEY_SHA1':r'^Public key \(sha1\):\s*([a-fA-F0-9]{40})\s*$',
 'SALT':r'^\s*Salt:\s*([a-fA-F0-9]+)\s*$',
 'PARTITION':r'^\s*Partition Name:\s*([A-Za-z0-9_]+)\s*$',
 'OS_VERSION':r"^\s*Prop: com\.android\.build\.boot\.os_version -> '([^']+)'\s*$",
}
with open(sys.argv[2],'w',encoding='utf-8') as f:
 for name,pat in patterns.items():
  match=re.search(pat,text,re.M)
  if not match: sys.exit(f'Could not parse {name} from original AVB image; stopping safely')
  value=match.group(1)
  if not re.fullmatch(r'[a-zA-Z0-9_.-]+', value): sys.exit(f'Invalid {name}')
  f.write(name+'='+value+'\n')
PY
# Values were validated to be shell-safe characters above.
# shellcheck disable=SC1090
source "$OUT/metadata.txt"
[[ "$PARTITION" == boot ]] || fail "Expected boot partition but found '$PARTITION'"

info '2/7 Check candidate signing key matches the stock AVB embedded public key'
python3 "$AVB" extract_public_key --key "$KEY" --output "$OUT/candidate.avbpubkey"
ACTUAL_SHA1="$(sha1sum "$OUT/candidate.avbpubkey" | awk '{print $1}')"
[[ "${ACTUAL_SHA1,,}" == "${KEY_SHA1,,}" ]] || fail "Key fingerprint mismatch! stock=$KEY_SHA1 candidate=$ACTUAL_SHA1"
printf 'Matching public-key SHA1: %s\n' "$ACTUAL_SHA1"

info '3/7 Patch boot.img on your Android PHONE'
printf '\n%sThis step requires manual action on your Android phone%s\n' "$YELLOW" "$NC"
printf '\nSteps:\n'
printf '  1. Copy this file to your Android phone:\n'
printf '     %s%s%s\n' "$GREEN" "$OUT/boot.img" "$NC"
printf '  2. Open Magisk on the phone (v30.6 recommended, v31.1 also tested)\n'
printf '  3. Select: Install → Select and Patch a File\n'
printf '  4. Choose boot.img\n'
printf '  5. Copy the patched image back to: %s\n' "$OUT"
printf '\n%sNOTE:%s The patched file will be named like: magisk_patched-30600_XXXXX (v30.6) or magisk_patched-31100_XXXXX (v31.1)\n' "$BLUE" "$NC"
printf '       The script will auto-detect and rename it for you.\n'
printf '\n%sIMPORTANT:%s\n' "$RED" "$NC"
printf '  • Do not overwrite the original boot.img\n'
printf '  • Do not use Direct Install on the TS10\n'
printf '  • Do not reuse an old patch from a different device\n'
printf '\n'

# Auto-detect and rename Magisk patched image
detect_and_rename_patched_image() {
    local found_files=()
    local detected_version=""
    local selected_file=""

    # Look for magisk_patched-* files in $OUT
    while IFS= read -r -d '' file; do
        found_files+=("$file")
    done < <(find "$OUT" -maxdepth 1 -name 'magisk_patched-*' -type f -print0 2>/dev/null)

    if [[ ${#found_files[@]} -eq 0 ]]; then
        printf '\n%sNo magisk_patched-* files found in %s%s\n' "$YELLOW" "$OUT" "$NC"
        read -r -p 'Press Enter after copying the patched file here (or Ctrl+C to stop): ' _

        # Check again after user presses Enter
        while IFS= read -r -d '' file; do
            found_files+=("$file")
        done < <(find "$OUT" -maxdepth 1 -name 'magisk_patched-*' -type f -print0 2>/dev/null)

        if [[ ${#found_files[@]} -eq 0 ]]; then
            fail 'No magisk_patched-* file found. Please copy the Magisk-patched image to the output directory.'
        fi
    fi

    # If multiple files found, let user choose
    if [[ ${#found_files[@]} -gt 1 ]]; then
        printf '\n%sMultiple Magisk patched files found:%s\n' "$YELLOW" "$NC"
        local i=1
        for file in "${found_files[@]}"; do
            local basename_file
            basename_file=$(basename "$file")
            # Extract version from filename
            if [[ "$basename_file" =~ magisk_patched-([0-9]+)_[a-zA-Z0-9]+ ]]; then
                local ver_num="${BASH_REMATCH[1]}"
                local major=$((ver_num / 1000))
                local minor=$((ver_num % 1000))
                local ver_display="${major}.${minor}"
                printf '  [%d] %s (v%s)\n' "$i" "$basename_file" "$ver_display"
            else
                printf '  [%d] %s\n' "$i" "$basename_file"
            fi
            ((i++))
        done
        printf '\n'
        read -r -p 'Select which file to use (1-'$((i-1))'): ' selection
        if [[ "$selection" =~ ^[0-9]+$ ]] && [[ "$selection" -ge 1 ]] && [[ "$selection" -le $((i-1)) ]]; then
            selected_file="${found_files[$((selection-1))]}"
        else
            fail 'Invalid selection'
        fi
    else
        selected_file="${found_files[0]}"
    fi

    # Extract version info
    local basename_file
    basename_file=$(basename "$selected_file")
    if [[ "$basename_file" =~ magisk_patched-([0-9]+)_[a-zA-Z0-9]+ ]]; then
        local ver_num="${BASH_REMATCH[1]}"
        local major=$((ver_num / 1000))
        local minor=$((ver_num % 1000))
        detected_version="${major}.${minor}"
        printf '%sDetected Magisk version: v%s%s\n' "$GREEN" "$detected_version" "$NC"
    fi

    # Copy and rename to magisk_patched.img
    cp -- "$selected_file" "$OUT/magisk_patched.img"
    printf '%sRenamed to: %s%s\n' "$GREEN" "$OUT/magisk_patched.img" "$NC"

    # Keep original as backup with version info
    local version_backup
    if [[ -n "$detected_version" ]]; then
        version_backup="$OUT/magisk_patched-v${detected_version}_original.img"
    else
        version_backup="$OUT/magisk_patched_original.img"
    fi
    cp -- "$selected_file" "$version_backup"
    printf '%sOriginal backup: %s%s\n' "$BLUE" "$version_backup" "$NC"
}

detect_and_rename_patched_image
if cmp -s "$OUT/boot.img" "$OUT/magisk_patched.img"; then
 fail 'Patched image is identical to stock; Magisk may not have patched it'
fi
python3 "$AVB" info_image --image "$OUT/magisk_patched.img" > "$OUT/patched-avb-info.txt" || fail 'Patched image has no readable embedded AVB footer'

info '4/7 Verify BEFORE fixing AVB (may fail due to stale hash/signature)'
cp -- "$OUT/magisk_patched.img" "$OUT/verify_source/boot.img"
if python3 "$AVB" verify_image --image "$OUT/verify_source/boot.img" --key "$KEY" > "$OUT/pre-fix-verification.txt" 2>&1; then
 printf 'Pre-fix AVB already verifies; continuing to sign the new payload explicitly.\n'
else
 printf 'Pre-fix AVB did not verify (see %s). This is expected for many patched images.\n' "$OUT/pre-fix-verification.txt"
fi

info '5/7 Rebuild AVB footer on a SEPARATE copy'
cp -- "$OUT/magisk_patched.img" "$OUT/boot_resigned.img"
python3 "$AVB" erase_footer --image "$OUT/boot_resigned.img"
python3 "$AVB" add_hash_footer \
 --image "$OUT/boot_resigned.img" \
 --partition_name "$PARTITION" \
 --partition_size "$PARTITION_SIZE" \
 --salt "$SALT" \
 --algorithm "$ALGORITHM" \
 --key "$KEY" \
 --prop "com.android.build.boot.os_version:$OS_VERSION"
cp -- "$OUT/boot_resigned.img" "$OUT/verify_signed/boot.img"
python3 "$AVB" verify_image --image "$OUT/verify_signed/boot.img" --key "$KEY" | tee "$OUT/post-fix-verification.txt"

info '6/7 TopWay encrypt and test reversible round-trip'
"$TWT" -c encrypt -s "$OUT/boot_resigned.img" -d "$OUT/boot_rooted_encrypted"
"$TWT" -c decrypt -s "$OUT/boot_rooted_encrypted" -d "$OUT/boot_roundtrip.img"
cmp "$OUT/boot_resigned.img" "$OUT/boot_roundtrip.img" || fail 'Encryption round-trip mismatch'
sha256sum "$OUT/boot_resigned.img" "$OUT/boot_roundtrip.img" | tee "$OUT/sha256-roundtrip.txt"

info '7/7 Prepare encrypted component for manual USB packaging (NO FLASHING)'
cp -- "$OUT/boot_rooted_encrypted" "$OUT/usb_root/$(basename "$SOURCE")"
success 'AVB verification and round-trip passed'

# Print detailed summary
printf '\n%s========================================%s\n' "$BLUE" "$NC"
printf '%s           SUMMARY%s\n' "$BLUE" "$NC"
printf '%s========================================%s\n' "$BLUE" "$NC"
printf '\n%sOutput directory:%s\n' "$GREEN" "$OUT"
printf '\n%sFiles created:%s\n' "$BLUE" "$NC"
printf '  %-35s %s\n' "Original encrypted:" "$OUT/$(basename "$SOURCE").stock"
printf '  %-35s %s\n' "Decrypted boot:" "$OUT/boot.img"
printf '  %-35s %s\n' "Magisk patched:" "$OUT/magisk_patched.img"
printf '  %-35s %s\n' "Magisk original backup:" "$OUT/magisk_patched*_original.img"
printf '  %-35s %s\n' "Re-signed:" "$OUT/boot_resigned.img"
printf '  %-35s %s\n' "Re-encrypted:" "$OUT/boot_rooted_encrypted"
printf '  %-35s %s\n' "USB update:" "$OUT/usb_root/$(basename "$SOURCE")"
printf '\n%sVerification logs:%s\n' "$BLUE" "$NC"
printf '  %-35s %s\n' "Stock AVB info:" "$OUT/stock-avb-info.txt"
printf '  %-35s %s\n' "Patched AVB info:" "$OUT/patched-avb-info.txt"
printf '  %-35s %s\n' "Metadata extracted:" "$OUT/metadata.txt"
printf '  %-35s %s\n' "Pre-fix verification:" "$OUT/pre-fix-verification.txt"
printf '  %-35s %s\n' "Post-fix verification:" "$OUT/post-fix-verification.txt"
printf '  %-35s %s\n' "Round-trip SHA256:" "$OUT/sha256-roundtrip.txt"

printf '\n%sIMPORTANT WARNINGS:%s\n' "$YELLOW" "$NC"
printf '  • Image preparation is complete but NOT yet flashed\n'
printf '  • Flashing and root status on the head unit are UNVERIFIED\n'
printf '  • Keep the original firmware and recovery method available\n'
printf '  • Do not flash on a different device or firmware version\n'

printf '\n%sNext steps (UNTESTED):%s\n' "$BLUE" "$NC"
printf '  1. Copy %s to a USB drive\n' "$OUT/usb_root/"
printf '  2. Follow your TS10 recovery procedure to flash\n'
printf '  3. If it boots, install Magisk app on the head unit\n'

if [[ -n "$VERSION_SUFFIX" ]]; then
    printf '\n%sVersion-specific output:%s\n' "$BLUE" "$NC"
    printf '  This run created: %s\n' "$OUT"
    printf '  To test another Magisk version, run:\n'
    printf '    %s %s %s <other_version>\n' "$(basename "$0")" "$ROOT" "$(basename "$SOURCE")"
fi

printf '\n%s========================================%s\n' "$BLUE" "$NC"
printf '%sThis script DOES NOT flash, prove TS10 firmware compatibility, or validate USB update procedures.%s\n' "$YELLOW" "$NC"
printf '%s========================================%s\n\n' "$BLUE" "$NC"
