# TS10 Magisk Workbench

Automated script for rooting a TopWay TS10 Android head unit using Magisk with AVB footer repair and TopWay encryption.

> **Status:** Tested and working on TopWay TS10. Image preparation, AVB repair, and re-encryption verified.

> **Risk:** A bad boot image or incompatible firmware can cause a bootloop or require recovery. Keep the exact stock firmware and an independently tested recovery method available.

## Features

- **Automated AVB metadata extraction** - No manual entry of partition sizes, salts, or algorithms
- **Auto-detect Magisk version** - Automatically detects v30.6, v31.1, etc. from patched filenames
- **Multi-version support** - Test multiple Magisk versions with separate output directories
- **Auto-download tools** - Optionally clones and builds topwaytool, avbtool, and downloads signing key
- **Color-coded output** - Clear visual feedback during execution
- **Comprehensive verification** - AVB signature checks, encryption round-trip testing
- **Safety checks** - Prevents overwriting, validates signing key matches stock image

## Requirements

- Linux environment (WSL/Ubuntu recommended)
- Bash 4+
- Python 3
- `sha1sum`, `sha256sum`, `cmp`, `curl`, `git`
- Android phone with Magisk APK (v30.6 recommended, v31.1 also tested)

## Installation

```bash
# Clone or download this script to your TS10 working directory
cd ~/ts10
# Place ts10-magisk-workbench.sh here
chmod +x ts10-magisk-workbench.sh
```

## Usage

### Basic Usage

```bash
./ts10-magisk-workbench.sh [work_dir] [source_file] [version_suffix]
```

### Arguments

| Argument | Required | Default | Description |
|----------|----------|---------|-------------|
| `work_dir` | No | `~/ts10` | Directory containing tools and source files |
| `source_file` | No | `work_dir/a2191928-8a14-11ec-abc8-13ee0a7bad29` | Encrypted boot component from your firmware |
| `version_suffix` | No | (none) | Optional suffix for output directory (e.g., `v30.6`) |

### Examples

```bash
# Basic run (auto-detects Magisk version from patched file)
./ts10-magisk-workbench.sh ~/ts10 ~/ts10/a2191928-8a14-11ec-abc8-13ee0a7bad29

# With version-specific output directory
./ts10-magisk-workbench.sh ~/ts10 ~/ts10/a2191928-8a14-11ec-abc8-13ee0a7bad29 v30.6

# Test multiple Magisk versions side-by-side
./ts10-magisk-workbench.sh ~/ts10 ~/ts10/a2191928-8a14-11ec-abc8-13ee0a7bad29 v30.6
./ts10-magisk-workbench.sh ~/ts10 ~/ts10/a2191928-8a14-11ec-abc8-13ee0a7bad29 v31.1
```

## Workflow

The script performs the following steps automatically:

1. **Setup** - Validates dependencies, optionally downloads missing tools
2. **Decrypt** - Decrypts the encrypted boot component using TopWay Tool
3. **Extract AVB metadata** - Automatically parses partition size, salt, algorithm, etc.
4. **Verify signing key** - Confirms the signing key matches your stock image
5. **Magisk patching** - Pauses for manual patching on your Android phone
   - Copy `boot.img` to your phone
   - Patch with Magisk (v30.6 recommended)
   - Copy the patched file back (named like `magisk_patched-30600_XXXXX`)
   - Script auto-detects and renames it
6. **Verify pre-fix AVB** - Confirms expected digest mismatch
7. **Rebuild AVB footer** - Removes and recreates AVB footer with correct parameters
8. **Verify re-signed** - Confirms new signature is valid
9. **Re-encrypt** - Encrypts for TopWay firmware packaging
10. **Round-trip test** - Verifies encryption/decryption preserves bytes
11. **Package for USB** - Creates final encrypted component for flashing

## Magisk Patching Details

When the script pauses for Magisk patching:

1. Copy `ts10-root-output/boot.img` to your Android phone
2. Open Magisk on the phone
3. Select: **Install → Select and Patch a File**
4. Choose `boot.img`
5. Copy the output file back to `ts10-root-output/`

The patched file will be named like:
- `magisk_patched-30600_XXXXX` (Magisk v30.6)
- `magisk_patched-31100_XXXXX` (Magisk v31.1)

The script will **auto-detect** the version and rename it to `magisk_patched.img` automatically.

### Multiple Patched Files

If you have multiple patched versions in the output directory, the script will show a selection menu:

```
Multiple Magisk patched files found:
  [1] magisk_patched-30600_4Ac3J (v30.6)
  [2] magisk_patched-31100_B2xK9 (v31.1)

Select which file to use (1-2): 
```

## Output Structure

```
~/ts10/
├── ts10-root-output/              # Main output directory
│   ├── boot.img                    # Decrypted stock boot
│   ├── magisk_patched.img          # Patched and renamed
│   ├── magisk_patched-v30.6_original.img  # Original backup
│   ├── boot_resigned.img           # With rebuilt AVB footer
│   ├── boot_rooted_encrypted       # Final encrypted for flashing
│   ├── a2191928-8a14-11ec-abc8-13ee0a7bad29.stock  # Original backup
│   ├── stock-avb-info.txt          # AVB metadata from stock
│   ├── patched-avb-info.txt        # AVB metadata from patched
│   ├── metadata.txt                # Extracted parameters
│   ├── pre-fix-verification.txt    # AVB check before repair
│   ├── post-fix-verification.txt   # AVB check after repair
│   ├── sha256-roundtrip.txt        # Encryption round-trip hashes
│   └── usb_root/
│       └── a2191928-8a14-11ec-abc8-13ee0a7bad29  # Final USB file
└── ts10-root-output-v30.6/         # Version-specific output (if suffix used)
```

## Tools

The script uses the following tools:

- **[topwaytool](https://github.com/mkotyk/topwaytool)** - TopWay encryption/decryption
- **[avbtool](https://android.googlesource.com/platform/external/avb/)** - Android Verified Boot
- **[rsa4096_boot.pem](https://github.com/TheGammaSqueeze/UnisocBypass/blob/main/keys/rsa4096_boot.pem)** - Signing key (verify fingerprint before use)

### Auto-download

If tools are missing, the script will offer to download them:

```bash
TopWay Tool not found.
Clone topwaytool from GitHub? (y/N): y
```

## Recovery

If you experience a bootloop after flashing the rooted image, you can restore the stock bootloader by reflashing the original encrypted boot component:

![Recovery screenshot](IMG_20221119_120859_749.png)

```bash
# Keep your original encrypted boot component safe
# It's backed up as: ts10-root-output/a2191928-8a14-11ec-abc8-13ee0a7bad29.stock

# To recover, simply reflash the original file:
# Copy the .stock file (without the .stock extension) to your USB drive
# Use your TS10's update method to flash it
```

**Important:** Always keep the original encrypted boot component backed up before flashing any modified image. The script automatically creates a `.stock` backup for you.

## Safety Checks

The script includes multiple safety checks:

- ✅ Verifies signing key SHA1 matches stock image before proceeding
- ✅ Checks patched image is not identical to stock
- ✅ Validates AVB footer before and after repair
- ✅ Tests encryption round-trip for byte-for-byte preservation
- ✅ Prevents overwriting existing output directories
- ✅ Keeps original encrypted file as `.stock` backup

## Troubleshooting

### `twt command not found`
The script will offer to clone and build topwaytool if missing.

### `verify_image unexpectedly passes`
This is normal if the patched image already has a valid signature. The script continues to explicitly sign the new payload.

### `Key fingerprint mismatch`
**STOP** - The signing key does not match your stock image. Do not proceed with this key.

### `Bootloop after flash`
Reflash the original encrypted boot component (your `.stock` backup) to restore the stock bootloader. See the [Recovery](#recovery) section above.

## Important Notes

- This is **not a universal image** - must be derived from the exact firmware installed on your target device
- Do not flash an image made for another device or firmware
- Do not alter MCU firmware
- Tested on TopWay TS10 - recovery method confirmed working (reflash original boot component)

## Credits

This script is based on research and methods shared by the XDA community:

- **[CarelMinnaar](https://xdaforums.com/t/ts10-firmware-image-was-impossible-to-root.4276405/#post-89943467)** - Original TopWay boot component decryption method and firmware image rooting approach
- **[XDA Community](https://xdaforums.com/t/ts10-firmware-image-was-impossible-to-root.4276405/page-2#post-90814485)** - AVB footer repair findings and additional troubleshooting insights

Special thanks to the XDA community for making TS10 rooting possible through collaborative reverse engineering.

## References

- [XDA: TS10 firmware image rooting discussion](https://xdaforums.com/t/ts10-firmware-image-was-impossible-to-root.4276405/)
- [TopWay Tool](https://github.com/mkotyk/topwaytool)
- [Android Verified Boot / avbtool](https://android.googlesource.com/platform/external/avb/)
- [UnisocBypass signing key](https://github.com/TheGammaSqueeze/UnisocBypass/blob/main/keys/rsa4096_boot.pem)
- [Magisk documentation](https://topjohnwu.github.io/Magisk/install.html)

## License

This script is provided as-is for educational purposes. The original tools and Magisk have their own licenses.

## Disclaimer

**This script DOES NOT flash devices, prove TS10 firmware compatibility, or validate USB update procedures.** Use at your own risk. The authors are not responsible for bricked devices or data loss.
