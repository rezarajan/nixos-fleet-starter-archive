# Format 0, before JSON: the settings as a Nix file (as the template had it until a437c8c).
{
  timeZone = "UTC";
  locale = "en_US.UTF-8";
  keyboardLayout = "us";
  deployUser = "admin";
  secrets.admins = [ "age1qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq" ];
  secrets.agePlugins = [ ];
  access = {
    tailscale.enable = true;
    ssh = {
      enable = false;
      lan = false;
    };
    tailcat = {
      region = 1;
      provisioning = true;
      fallback = false;
      allowedClients = [ ];
    };
  };
  wifi = {
    office = { ssid = "Office Wi-Fi"; };
  };
  users = {
    admin = {
      description = "Remote administrator";
      admin = true;
      sshKeys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPlaceholderPlaceholderPlaceholderPlace example" ];
    };
    user = {
      description = "Workstation user";
    };
  };
}
