{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkDefault mkIf versionOlder;
  inherit (lib.${namespace}) mkBoolOpt;
  cfg = config.hardware.gpu.nvidia;

  # use the latest possible nvidia package
  nvStable = config.boot.kernelPackages.nvidiaPackages.stable.version;
  nvBeta = config.boot.kernelPackages.nvidiaPackages.beta.version;

  nvidiaPackage =
    if (versionOlder nvBeta nvStable) then
      config.boot.kernelPackages.nvidiaPackages.stable
    else
      config.boot.kernelPackages.nvidiaPackages.beta;
in
{
  options.hardware.gpu.nvidia = {
    enable = mkBoolOpt false "Whether or not to enable support for nvidia.";
    enableCudaSupport = mkBoolOpt false "Whether or not to enable support for cuda.";
  };

  config = mkIf cfg.enable {
    boot.blacklistedKernelModules = [ "nouveau" ];

    # Critical: Configure video drivers to load NVIDIA kernel modules
    services.xserver.videoDrivers = [ "nvidia" ];

    # NVIDIA-specific environment variables for Wayland/Hyprland
    environment.sessionVariables = {
      LIBVA_DRIVER_NAME = "nvidia";
      GBM_BACKEND = "nvidia-drm";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      NVD_BACKEND = "direct";
      # GTK 4.16+ defaults to the Vulkan renderer, which crashes or renders
      # blank GTK4 windows on NVIDIA; the GL renderer avoids it (Omarchy 4.6).
      GSK_RENDERER = "gl";
      # Raise the NVIDIA shader disk cache from 1 GiB to 4 GiB.
      __GL_SHADER_DISK_CACHE_SIZE = "4294967296";
    };

    environment.systemPackages = with pkgs; [
      nvfancontrol

      nvtopPackages.nvidia

      # mesa
      mesa

      # vulkan
      vulkan-tools
      vulkan-loader
      vulkan-validation-layers
      vulkan-extension-layer
      egl-wayland
    ];

    hardware = {
      nvidia = {
        package = mkDefault nvidiaPackage;
        modesetting.enable = mkDefault true;

        powerManagement = {
          enable = mkDefault true;
          finegrained = mkDefault false;
        };

        open = mkDefault true;
        nvidiaSettings = false;
        nvidiaPersistenced = true;
        # Note: forceFullCompositionPipeline can cause issues with Wayland
        # Disable it for Wayland compositors like Hyprland
        forceFullCompositionPipeline = false;
      };

      graphics = {
        # nvidia-vaapi-driver has no 32-bit support upstream, so it is only
        # useful for the 64-bit VAAPI path (browser HW video decode via NVDEC).
        extraPackages = with pkgs; [ nvidia-vaapi-driver ];
      };
    };

    nixpkgs.config.cudaSupport = cfg.enableCudaSupport;
  };
}
