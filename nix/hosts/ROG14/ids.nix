let
  #? Asus GA401IV
  subsystemVendorId = "1043";
  subsystemDeviceId = "1F11";
in
{
  gpu = {
    internal = {
      pci = "04:00";
    };
    discrete = rec {
      pci = "01:00";
      #? Nvidia TU106M
      vendorId = "10DE";
      deviceId = "1F12";
      lactId = "${vendorId}:${deviceId}-${subsystemVendorId}:${subsystemDeviceId}-0000:${pci}.0";
    };
  };
}
