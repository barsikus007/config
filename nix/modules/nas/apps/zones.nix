#? address plan of the app zones, shared by the registry and its runtimes
{
  trusted = {
    bridge = "br-srv";
    gateway = "10.100.0.1";
    prefixLength = 24;
    prefix = "10.100.0.";
    uidBase = 0;
  };
  untrusted = {
    bridge = "br-untrusted";
    gateway = "10.100.1.1";
    prefixLength = 24;
    prefix = "10.100.1.";
    uidBase = 256;
  };
  #? the host network itself: no bridge, apps listen on loopback aliases
  host = {
    bridge = null;
    gateway = null;
    prefixLength = null;
    prefix = "127.0.1.";
    uidBase = 512;
  };
}
