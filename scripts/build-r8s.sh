#!/usr/bin/env bash
set -euo pipefail
umask 077

KERNEL_COMMIT=ec99bf94d74cc877d7d8897574cbb0f9661ccab2
KSU_COMMIT=e5f5ec998de88b9fc43c62cff8f7ae12d3f4800a
KERNEL_REPO=https://github.com/edugrepo1-jpg/android_kernel_samsung_exynos990.git
WORK=$(mktemp -d "${RUNNER_TEMP:?}/r8s-susfs.XXXXXX")
SOURCE="$WORK/kernel"
INPUT="$WORK/input"
EXPORT="$WORK/personal-result"
mkdir "$INPUT" "$EXPORT"

if [[ -z "${OVERLAY_1:-}" || -z "${OVERLAY_2:-}" || -z "${ARTIFACT_KEY:-}" || ! "${OVERLAY_SHA256:-}" =~ ^[0-9a-f]{64}$ ]]; then
    echo 'Build requires the owner source overlay, its SHA-256, and a key for the result.'
    exit 1
fi
printf '%s%s' "$OVERLAY_1" "$OVERLAY_2" | base64 --decode > "$WORK/overlay.tar.xz"
unset OVERLAY_1 OVERLAY_2
printf '%s  %s\n' "$OVERLAY_SHA256" "$WORK/overlay.tar.xz" | sha256sum --check --status

finish() {
    local status=$?
    trap - EXIT
    printf '%s\n' "$status" > "$EXPORT/build-exit-code.txt"
    tar -C "$WORK" -czf - personal-result |
        gpg --batch --yes --pinentry-mode loopback --passphrase-fd 3 \
            --cipher-algo AES256 --symmetric \
            --output "$RUNNER_TEMP/r8s-susfs-result.tar.gz.gpg" \
            3<<< "$ARTIFACT_KEY"
    if (( status == 0 )); then
        echo 'r8s Image, device trees, SuSFS configuration, and compiled handlers verified.'
    else
        echo 'Build failed. The encrypted artifact contains its diagnostic log.'
    fi
    exit "$status"
}
trap finish EXIT

{
    tar -xJf "$WORK/overlay.tar.xz" -C "$INPUT" -- kernel.patch ksu.patch SUSFS-LICENSE

    git init -q "$SOURCE"
    git -C "$SOURCE" remote add origin "$KERNEL_REPO"
    git -C "$SOURCE" fetch --no-tags --depth=1 origin "$KERNEL_COMMIT"
    git -C "$SOURCE" checkout --detach FETCH_HEAD
    git -C "$SOURCE" submodule update --init --depth=1 KernelSU-Next
    test "$(git -C "$SOURCE" rev-parse HEAD)" = "$KERNEL_COMMIT"
    test "$(git -C "$SOURCE/KernelSU-Next" rev-parse HEAD)" = "$KSU_COMMIT"

    git -C "$SOURCE" apply --check "$INPUT/kernel.patch"
    git -C "$SOURCE/KernelSU-Next" apply --check "$INPUT/ksu.patch"
    git -C "$SOURCE" apply "$INPUT/kernel.patch"
    git -C "$SOURCE/KernelSU-Next" apply "$INPUT/ksu.patch"
    grep -Eq '^#define SUSFS_VERSION "v2\.3\.0"$' "$SOURCE/include/linux/susfs.h"

    cd "$SOURCE"
    required_susfs=(KSU_SUSFS KSU_SUSFS_SUS_PATH KSU_SUSFS_SUS_MOUNT
        KSU_SUSFS_SUS_KSTAT KSU_SUSFS_SPOOF_UNAME KSU_SUSFS_ENABLE_LOG
        KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
        KSU_SUSFS_OPEN_REDIRECT KSU_SUSFS_SUS_MAP)
    printf 'CONFIG_%s=y\r\n' "${required_susfs[@]}" >> arch/arm64/configs/r8s.config
    MAKEFLAGS=-k bash cos17/build.sh
    cp out/.config out/System.map "$EXPORT/"
    mv "$EXPORT/.config" "$EXPORT/kernel.config"
    for option in "${required_susfs[@]}" CRYPTO_LZ4 WQ_POWER_EFFICIENT_DEFAULT \
        VIRTUALIZATION VHOST VHOST_VSOCK VSOCKETS VSOCKETS_DIAG VIRTIO_VSOCKETS_COMMON; do
        grep -Fxq "CONFIG_${option}=y" out/.config || { echo "Missing CONFIG_${option}=y"; exit 1; }
    done
    grep -Fxq -- '-- KernelSU-Next version: 33327' out/cos17-kernel-build.log
    for symbol in ksu_handle_susfs_cmd susfs_init susfs_show_version susfs_show_variant susfs_get_enabled_features; do
        grep -Eq " [tT] ${symbol}$" out/System.map || { echo "Missing symbol $symbol"; exit 1; }
    done

    cp out/cos17-artifacts/{Image,dtb.img,dtbo.img,manifest.json,kernel-source.patch,ksu-source.patch} "$EXPORT/"
    cp "$INPUT/"{kernel.patch,ksu.patch,SUSFS-LICENSE} "$EXPORT/"
    jq --arg overlay_sha256 "$OVERLAY_SHA256" '. + {susfs_version: "v2.3.0", overlay_sha256: $overlay_sha256}' \
        "$EXPORT/manifest.json" > "$EXPORT/manifest.updated.json"
    mv "$EXPORT/manifest.updated.json" "$EXPORT/manifest.json"
    cd "$EXPORT"
    sha256sum Image System.map kernel.config dtb.img dtbo.img manifest.json \
        kernel-source.patch ksu-source.patch kernel.patch ksu.patch SUSFS-LICENSE > SHA256SUMS
} > "$EXPORT/build.log" 2>&1
