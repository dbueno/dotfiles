# Apple's `container` tool, which runs each Linux container in a VM of its
# own, from Apple's signed installer package, unpacked as is. Building from
# source, as nixpkgs does, would mean signing its programs again, with
# entitlements of our own, in place of Apple's.
#
# To move to another release: change version and hash, the digests in
# etc/container/config.toml below to those of the images and kernel that
# release's defaults name, and outputHash; then vr-harness's
# nix/container.nix to match.
{
  lib,
  stdenvNoCC,
  fetchurl,
  xar,
  cpio,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "container";
  version = "1.8.0";

  src = fetchurl {
    url = "https://github.com/apple/container/releases/download/${finalAttrs.version}/container-${finalAttrs.version}-installer-signed.pkg";
    hash = "sha256-v6BUEIrQnpPTONWhw+eOs2t1IIk+OGUKrUf/76mE/kU=";
  };

  # Fixed by content, so the store path is the same whatever nixpkgs builds
  # it. One service runs per user, and vr-harness, which pins this same package,
  # restarts one that runs from another path.
  outputHashMode = "recursive";
  outputHash = "sha256-fWyN1JFuophVLqQMebfdRU9GpWZYoo98Vv+HY6u9Lgg=";

  nativeBuildInputs = [
    xar
    cpio
  ];

  unpackPhase = ''
    runHook preUnpack
    xar -xf "$src" Payload
    mkdir root
    (cd root && gzip -dc ../Payload | cpio -idm --quiet)
    runHook postUnpack
  '';

  # The layout the package installs under /usr/local, but its scripts that
  # install, update and uninstall it there. `container` takes its install
  # root, where it finds its plugins and the server it registers with
  # launchd, from where its own program is, so no wrapper is needed.
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin"
    cp root/bin/container root/bin/container-apiserver "$out/bin/"
    cp -R root/libexec "$out/"
    # What it downloads at run time, by digest: the images and kernel this
    # release's defaults name, which name the images by tag only (builder
    # 0.13.3, vminit 0.60.1). Not name:tag@digest, which `builder start`
    # fails to find. It reads this file under its install root, below
    # ~/.config/container/config.toml, when its services start.
    mkdir -p "$out/etc/container"
    cat > "$out/etc/container/config.toml" <<'EOF'
    [build]
    image = "ghcr.io/apple/container-builder-shim/builder@sha256:ce2b82ea93134c193ee61dfe2b1b630fef23b517ce788c81d065b8843daaade7"

    [vminit]
    image = "ghcr.io/apple/containerization/vminit@sha256:30b01c0bc96b66d49db90bbd47e9e50b7f095cbf9a9c4bff0a6a84717ee998b9"

    [kernel]
    url = "https://github.com/kata-containers/kata-containers/releases/download/4.3.1/kata-static-4.3.1-arm64.tar.zst"
    digest = "sha256:2c5bf7cde334ad5307d482f45cceda496f91c9b6b96f5278c47f4f4eac1bbae6"
    binaryPath = "opt/kata/share/kata-containers/vmlinux-6.18.56-208-debug"
    EOF
    runHook postInstall
  '';

  # Stripping or patching Apple's programs would break their signatures, and
  # the guest's scripts in the plugins' resources need their own /bin/sh.
  dontFixup = true;

  meta = {
    description = "Create and run Linux containers using lightweight virtual machines on a Mac";
    homepage = "https://github.com/apple/container";
    license = lib.licenses.asl20;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "aarch64-darwin" ];
    mainProgram = "container";
  };
})
