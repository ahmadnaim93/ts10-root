# Rooting a TopWay TS10 with Magisk (boot image + AVB)

> **Status:** Image preparation and offline verification **completed** on one TS10 firmware package. **Flashing and successful root on the head unit have not yet been confirmed.** This is a record of the commands and results, not a guarantee for other models or firmware.
>
> **Risk:** A bad boot image or incompatible firmware can cause a bootloop or require recovery. Keep the exact stock firmware and an independently tested recovery method available. Do **not** flash an image made for another device or firmware. Do not alter MCU firmware.

This combines the TopWay image-encryption method with the AVB footer repair discussed in the XDA TS10 rooting thread. The example originated from a TS10 boot component taken from **the same firmware ZIP already flashed on the head unit**. It is not a universal image.

## Requirements

- Linux environment (this example used WSL/Ubuntu), `python3`, `make`, C compiler, OpenSSL development headers, `curl`, `sha1sum`, `sha256sum`, `cmp`, `file`.
- On Ubuntu/WSL, install basic dependencies with `sudo apt update && sudo apt install -y build-essential libssl-dev make file curl wget git python3`. The history also contains an optional `android-sdk-libsparse-utils` installation, which the verified AVB/TopWay commands below did not require.
- [topwaytool](https://github.com/mkotyk/topwaytool), compiled as `topwaytool/twt`.
- [Android Verified Boot `avbtool.py`](https://android.googlesource.com/platform/external/avb/) available locally at `avb/avbtool.py`.
- The **exact** TS10 firmware ZIP already installed on your head unit, with its encrypted boot entry extracted.
- An Android phone with the **Magisk v30.6 APK** installed for the image-patching step. v30.6 is the version reported working in the referenced XDA discussion. **The shell history also shows an earlier v31.1 experiment; it does not independently establish which APK generated the final `magisk_patched.img`.** Download from [official Magisk releases](https://github.com/topjohnwu/Magisk/releases).
- Potential signing key: [`rsa4096_boot.pem`](https://github.com/TheGammaSqueeze/UnisocBypass/blob/main/keys/rsa4096_boot.pem). **Check its fingerprint against your stock boot image before using it.**

## Example inputs and metadata (ONLY for the tested image)

| Item | Value |
| --- | --- |
| Encrypted boot filename | `a2191928-8a14-11ec-abc8-13ee0a7bad29` |
| Encrypted source size | approximately 36 MiB |
| Boot partition size | `36700160` bytes |
| Stock boot payload size | `18657280` bytes |
| Magisk-patched payload size | `18788352` bytes |
| AVB algorithm | `SHA256_RSA4096` |
| Partition name | `boot` |
| Salt | `d2edeb90db926ecd02a03acb6af95d9c3305147c70df62f8c786b14f0e59f26f` |
| AVB property | `com.android.build.boot.os_version:10` |
| Embedded public key SHA1 | `ea410c1b46cdb2e40e526880ff383f083bd615d5` |

**Do not reuse these values on a different image** without first inspecting that image with `avbtool info_image`. In the output, **`Image size` at the top** is the full boot partition size; **`Original image size`** is the payload length without footer. Confusing the two breaks the footer command.

## 1. Set up source files

The following commands assume this example layout:

```text
~/ts10/
├── a2191928-8a14-11ec-abc8-13ee0a7bad29
├── avb/avbtool.py
└── topwaytool/
```

Clone the tools and build TopWay Tool if you have not already done so:

```bash
mkdir -p ~/ts10
cd ~/ts10
git clone https://github.com/mkotyk/topwaytool.git
git clone https://android.googlesource.com/platform/external/avb

cd topwaytool
make
ls -lh twt
file twt
```

The original shell history shows an initial build attempt followed by installations of `make` and `build-essential libssl-dev`, then a successful `twt` build. You only need one clone and one successful build.

Back up the original **encrypted** file:

```bash
cd ~/ts10
cp a2191928-8a14-11ec-abc8-13ee0a7bad29 \
   a2191928-8a14-11ec-abc8-13ee0a7bad29.stock
```

## 2. Decrypt the stock boot image

```bash
cd ~/ts10
./topwaytool/twt -c decrypt \
  -s a2191928-8a14-11ec-abc8-13ee0a7bad29 \
  -d boot.img

file boot.img
ls -lh boot.img
```

In this run `file` identified `boot.img` as an Android boot image (page size 2048), about 35 MiB.

## 3. Record original AVB details

```bash
python3 avb/avbtool.py info_image --image boot.img
```

Save its **partition-size**, **salt**, **algorithm**, **property**, and **embedded public-key fingerprint**. For this example, they are in the table above. Your values might differ.

## 4. Patch with Magisk on Android

1. Copy the decrypted `boot.img` to an Android phone.
2. Open **Magisk v30.6** (recommended from the XDA report), select **Install → Select and Patch a File**, and choose `boot.img` (the wording may differ by APK version). Record the actual version used, since the terminal history alone does not prove which Magisk APK created the final patch.
3. Copy the output Magisk-patched image back into `~/ts10/` and name it `magisk_patched.img`.
4. Do not overwrite `boot.img`.

```bash
cd ~/ts10
ls -lh boot.img magisk_patched.img
python3 avb/avbtool.py info_image --image magisk_patched.img
```

**Note:** Official Magisk documentation recommends patching on the target device, whereas this community TS10 method patches via another Android phone because of the head-unit workflow. The latter was used for image preparation here, but actual boot success remains unconfirmed.

## 5. Confirm the AVB mismatch correctly

Do not run `verify_image` beside your unpatched `boot.img` with an arbitrary input filename: AVB verification may resolve the `boot` hash descriptor against the neighboring file named `boot.img` instead.

```bash
cd ~/ts10
mkdir -p verify_patched
cp magisk_patched.img verify_patched/boot.img
python3 avb/avbtool.py verify_image --image verify_patched/boot.img
```

**Observed on this run:**

```text
vbmeta: Successfully verified footer and SHA256_RSA4096 vbmeta struct in verify_patched/boot.img
sha256 digest of boot.img does not match digest in descriptor
... Error verifying descriptor.
```

This is expected before re-signing, because the patched boot payload changed while the embedded digest still described the stock payload.

## 6. Obtain and check the AVB signing key

```bash
cd ~/ts10
curl -fL -o rsa4096_boot.pem \
  https://raw.githubusercontent.com/TheGammaSqueeze/UnisocBypass/main/keys/rsa4096_boot.pem

python3 avb/avbtool.py extract_public_key \
  --key rsa4096_boot.pem \
  --output candidate_boot.avbpubkey

sha1sum candidate_boot.avbpubkey
```

**Observed match for this image:**

```text
ea410c1b46cdb2e40e526880ff383f083bd615d5  candidate_boot.avbpubkey
```

**STOP if your stock image's `Public key (sha1)` differs.** The matching fingerprint establishes that this candidate key produces the same AVB public key bytes as the one embedded in this example's stock boot image. It does not prove any broader compatibility or ensure boot success.

## 7. Remove and recreate the AVB footer on a COPY

```bash
cd ~/ts10
cp magisk_patched.img boot_resigned.img
python3 avb/avbtool.py erase_footer --image boot_resigned.img
ls -l boot_resigned.img
```

For this image the truncated payload was **18,788,352 bytes**. Now rebuild the footer (these parameters are **specific to this example**):

```bash
python3 avb/avbtool.py add_hash_footer \
  --image boot_resigned.img \
  --partition_name boot \
  --partition_size 36700160 \
  --salt d2edeb90db926ecd02a03acb6af95d9c3305147c70df62f8c786b14f0e59f26f \
  --algorithm SHA256_RSA4096 \
  --key rsa4096_boot.pem \
  --prop com.android.build.boot.os_version:10

ls -l boot_resigned.img
```

**Observed size:** `36700160` bytes.

## 8. Verify the new signature and digest

Use a directory containing the re-signed file under the partition basename `boot.img`:

```bash
cd ~/ts10
mkdir -p verify_resigned
cp boot_resigned.img verify_resigned/boot.img
python3 avb/avbtool.py verify_image \
  --image verify_resigned/boot.img \
  --key rsa4096_boot.pem
```

**Observed:**

```text
Verifying image verify_resigned/boot.img using key at rsa4096_boot.pem
vbmeta: Successfully verified footer and SHA256_RSA4096 vbmeta struct in verify_resigned/boot.img
boot: Successfully verified sha256 hash of verify_resigned/boot.img for image of 18788352 bytes
```

This confirms the new AVB data is internally consistent with this image and key. It does **not** validate compatibility with the head unit's flashing workflow or boot chain.

## 9. Re-encrypt for TopWay firmware packaging

```bash
cd ~/ts10
./topwaytool/twt -c encrypt \
  -s boot_resigned.img \
  -d boot_rooted_encrypted

ls -l boot_rooted_encrypted
```

**Observed:** encrypted file size `36700192` bytes; TopWay Tool reported an encryption key and calculated MD5 hash.

## 10. Test the encryption round-trip

```bash
cd ~/ts10
./topwaytool/twt -c decrypt \
  -s boot_rooted_encrypted \
  -d boot_roundtrip.img

cmp boot_resigned.img boot_roundtrip.img
echo $?
sha256sum boot_resigned.img boot_roundtrip.img
```

**Observed:** `cmp` exit status `0`, and both SHA256 values were:

```text
bfd2bab3a79d761170f21ea3fdba828b04ca3a9a87a9eaae535d00bf333965e8
```

So the encryption/decryption cycle preserved this re-signed boot image byte-for-byte.

## 11. Prepare the boot-only update file (NOT FLASHED YET)

```bash
cd ~/ts10
mkdir -p usb_root
cp boot_rooted_encrypted \
  usb_root/a2191928-8a14-11ec-abc8-13ee0a7bad29
ls -lh usb_root/
```

The **community XDA guide** describes flashing the encrypted boot component by itself, without re-flashing the whole firmware ZIP. Its original filename must match the entry name expected by your firmware. However, **the appropriate flashing trigger, package format, and normal local-update compatibility for this particular head unit have not been verified in this run**. Do not treat a single file on USB as guaranteed to be recognized or safe to flash.

Before any flash:

- Preserve the original `.stock` file and full matching firmware ZIP somewhere outside the USB being used.
- Identify and validate the specific recovery procedure for your TS10 wiring and hardware revision. The XDA guide describes a **KEY1-to-ground + reset** recovery sequence, but this has **not been tested here**; do not short unknown wires or pins.
- Confirm the image came from the exact installed firmware. In this example, the user confirmed it did.
- Avoid using a patched image from a different TS10/TS18 unit, even if it has the same size or filename.

### After flashing, if it boots (pending verification)

Install/open the corresponding Magisk app on the TS10 and follow any compatible additional-setup prompts. Check root status and normal head-unit functions. Do not mark this guide as **tested end-to-end** without a successful boot/root report.

## Notes from the original Bash history (exploratory attempts)

The shared history contains earlier experiments **before** the final validated `~/ts10` sequence:

- Downloading `Magisk.apk` from the **latest** release URL, then working with a `Magisk-v31.1.apk` archive. **Do not assume the latest release is v30.6**, and do not assume this v31.1 attempt produced the final verified image. For a specific release, select that version explicitly from the release page.
- Copying the v31.1 APK to `.zip`, extracting it, extracting `libmagiskboot.so` as `magiskboot`, and trying `magiskboot unpack`. Those inspections are **not needed** for the verified workflow documented here.
- An early re-encryption of `magisk_patched-31100_F8Orw.img` was attempted **without** the later demonstrated successful AVB footer rebuild. Do **not** use this early output as the candidate boot component.
- A subsequent clean directory `~/ts10` was created, both repositories were cloned again, and the source encrypted component was backed up. The final verified command sequence is represented in Steps 1–11.
- The history includes typos or incomplete commands (`cc --versioncc --version`, `find ... -n`, an incomplete `cp`, and `chmod +x magisk` when `magiskboot` was intended). They are intentionally omitted from the actionable instructions.

**Audit note:** The Magisk application patch itself happened on the phone, so its exact APK version and device-side steps are not visible in the Bash history. The final image's AVB and encryption verification *are* supported by the terminal outputs captured during troubleshooting.

## Troubleshooting

- `twt` command not found: run `./topwaytool/twt` from `~/ts10`, not just `twt` unless it is on `PATH`.
- `verify_image` unexpectedly passes before re-signing: isolate the patched image and name it `boot.img`, so the verifier does not read the original file by mistake.
- AVB public-key SHA1 differs: **stop**; do not use the example signing key.
- AVB digest mismatch after re-signing: inspect `info_image`, signing parameters, and whether `verify_image` is checking the right file.
- Bootloop after flash: avoid further experiments until an actual recovery path is established; use the original image and model-specific recovery documentation.

## Files worth keeping

| File | Purpose |
| --- | --- |
| `a2191928-8a14-11ec-abc8-13ee0a7bad29.stock` | Original encrypted boot component |
| `boot.img` | Original decrypted boot image |
| `magisk_patched.img` | Magisk output before AVB repair |
| `boot_resigned.img` | Magisk image with rebuilt, verified AVB footer |
| `boot_rooted_encrypted` | Re-encrypted candidate for firmware update |
| `usb_root/a2191928-8a14-11ec-abc8-13ee0a7bad29` | Candidate boot-only update component |

## References / credits

- [XDA: TS10 firmware image rooting discussion](https://xdaforums.com/t/ts10-firmware-image-was-impossible-to-root.4276405/), including CarelMinnaar's TopWay boot component method and the later AVB-repair findings shared in this conversation.
- [TopWay Tool, mkotyk](https://github.com/mkotyk/topwaytool).
- [Android Verified Boot / avbtool](https://android.googlesource.com/platform/external/avb/).
- [UnisocBypass candidate `rsa4096_boot.pem` key](https://github.com/TheGammaSqueeze/UnisocBypass/blob/main/keys/rsa4096_boot.pem).
- [Magisk installation documentation](https://topjohnwu.github.io/Magisk/install.html) and [official releases](https://github.com/topjohnwu/Magisk/releases).

**Scope:** Everything through the re-encryption round-trip was verified via terminal output. The USB update and Magisk root status on the head unit remain **unverified**.
