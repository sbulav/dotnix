{
  config,
  lib,

  ...
}:
let
  cfg = config.custom.services.avahi;

  inherit (lib) mkEnableOption mkIf;
in
{
  options.custom.services.avahi = {
    enable = mkEnableOption "Avahi";
  };

  config = mkIf cfg.enable {
    services.avahi = {
      enable = true;

      extraServiceFiles = {
        smb = # xml
          ''
            <?xml version="1.0" standalone='no'?><!--*-nxml-*-->
            <!DOCTYPE service-group SYSTEM "avahi-service.dtd">
            <service-group>
              <name replace-wildcards="yes">%h</name>
              <service>
                <type>_smb._tcp</type>
                <port>445</port>
              </service>
            </service-group>
          '';
      };

      # resolve .local domains
      nssmdns4 = true;
      nssmdns6 = true;

      # pass avahi port(s) to the firewall
      openFirewall = true;

      settings = {
        server.host-name = config.system.name;
        publish = {
          disable-publishing = false;
          disable-user-service-publishing = false;
          publish-addresses = true;
          publish-domain = true;
          publish-hinfo = true;
          publish-workstation = true;
        };
      };
    };
  };
}
